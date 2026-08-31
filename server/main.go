package main

import (
	"context"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"sort"
	"strings"
	"sync"
	"syscall"
	"time"
)

var usernamePattern = regexp.MustCompile(`^[a-z0-9][a-z0-9_.-]{2,63}$`)
var idPattern = regexp.MustCompile(`^[a-zA-Z0-9_-]{16,80}$`)

type API struct {
	store             *Store
	rateMu            sync.Mutex
	rates             map[string][]time.Time
	allowRegistration bool
	lanOnly           bool
}

type apiError struct {
	status  int
	message string
}

func (e apiError) Error() string { return e.message }
func bad(message string) error   { return apiError{http.StatusBadRequest, message} }

func newAPI(s *Store) *API {
	return &API{store: s, rates: map[string][]time.Time{}, allowRegistration: true}
}

func (a *API) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		respond(w, 200, map[string]any{"ok": true, "version": 1})
	})
	mux.HandleFunc("POST /v1/register", a.auth)
	mux.HandleFunc("POST /v1/login", a.auth)
	mux.HandleFunc("GET /v1/snapshot", a.snapshot)
	mux.HandleFunc("GET /v1/events", a.events)
	mux.HandleFunc("POST /v1/entries", a.upload)
	mux.HandleFunc("DELETE /v1/entries/{id}", a.deleteEntry)
	mux.HandleFunc("DELETE /v1/devices/{id}", a.deleteDevice)
	mux.HandleFunc("POST /v1/logout", a.logout)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		if a.lanOnly {
			host, _, err := net.SplitHostPort(r.RemoteAddr)
			ip := net.ParseIP(host)
			if err != nil || ip == nil || (!ip.IsPrivate() && !ip.IsLoopback()) ||
				r.Header.Get("Forwarded") != "" || r.Header.Get("X-Forwarded-For") != "" ||
				r.Header.Get("CF-Connecting-IP") != "" {
				fail(w, apiError{403, "LAN mode accepts only direct private-network connections"})
				return
			}
		}
		// No browser-origin access; native clients use an Authorization header.
		if r.Header.Get("Origin") != "" {
			fail(w, apiError{403, "browser origins are not supported"})
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func respond(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func fail(w http.ResponseWriter, err error) {
	var ae apiError
	if errors.As(err, &ae) {
		respond(w, ae.status, map[string]string{"error": ae.message})
		return
	}
	log.Printf("request failed: %v", err)
	respond(w, 500, map[string]string{"error": "server could not save the change"})
}

func decode(w http.ResponseWriter, r *http.Request, v any) error {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 100*1024))
	d.DisallowUnknownFields()
	if err := d.Decode(v); err != nil {
		return bad("invalid or oversized JSON body")
	}
	if err := d.Decode(new(any)); err != io.EOF {
		return bad("expected one JSON object")
	}
	return nil
}

func (a *API) limited(key string, limit int) bool {
	a.rateMu.Lock()
	defer a.rateMu.Unlock()
	now := time.Now()
	cutoff := now.Add(-time.Minute)
	if len(a.rates) > 10000 {
		for k, v := range a.rates {
			if len(v) == 0 || v[len(v)-1].Before(cutoff) {
				delete(a.rates, k)
			}
		}
		if len(a.rates) > 10000 {
			return true
		}
	}
	old := a.rates[key]
	i := 0
	for i < len(old) && old[i].Before(cutoff) {
		i++
	}
	old = old[i:]
	if len(old) >= limit {
		a.rates[key] = old
		return true
	}
	a.rates[key] = append(old, now)
	return false
}

type authRequest struct {
	Username     string `json:"username"`
	AuthKey      string `json:"authKey"`
	DeviceID     string `json:"deviceId"`
	DeviceSecret string `json:"deviceSecret"`
	DeviceName   string `json:"deviceName"`
	Platform     string `json:"platform"`
}

func (a *API) auth(w http.ResponseWriter, r *http.Request) {
	ip, _, _ := net.SplitHostPort(r.RemoteAddr)
	if a.limited("auth:"+ip, 20) {
		fail(w, apiError{429, "too many attempts; retry in one minute"})
		return
	}
	var req authRequest
	if err := decode(w, r, &req); err != nil {
		fail(w, err)
		return
	}
	req.Username = strings.ToLower(strings.TrimSpace(req.Username))
	req.DeviceName = strings.TrimSpace(req.DeviceName)
	key, err := hex.DecodeString(req.AuthKey)
	if !usernamePattern.MatchString(req.Username) || err != nil || len(key) != 32 || len(req.DeviceName) == 0 || len(req.DeviceName) > 120 || !idPattern.MatchString(req.DeviceID) || !idPattern.MatchString(req.DeviceSecret) {
		fail(w, bad("invalid account or device details"))
		return
	}
	if req.Platform != "linux" && req.Platform != "windows" && req.Platform != "android" {
		fail(w, bad("unsupported platform"))
		return
	}
	s := a.store
	s.mu.Lock()
	defer s.mu.Unlock()
	register := r.URL.Path == "/v1/register"
	account := s.state.Accounts[req.Username]
	if register {
		if !a.allowRegistration {
			fail(w, apiError{403, "registration is disabled"})
			return
		}
		if account != nil {
			fail(w, apiError{409, "username already exists"})
			return
		}
		if len(s.state.Accounts) >= 1000 {
			fail(w, apiError{503, "account capacity reached"})
			return
		}
	} else if account == nil || subtle.ConstantTimeCompare([]byte(account.AuthHash), []byte(digest(req.AuthKey))) != 1 {
		fail(w, apiError{401, "incorrect username or password"})
		return
	}
	token := randomID()
	expires := time.Now().UTC().Add(30 * 24 * time.Hour)
	err = s.mutate(func() error {
		if register {
			s.state.Accounts[req.Username] = &Account{Username: req.Username, AuthHash: digest(req.AuthKey), Devices: map[string]*Device{}}
		}
		account = s.state.Accounts[req.Username]
		device := account.Devices[req.DeviceID]
		if device == nil {
			if len(account.Devices) >= deviceLimit {
				return apiError{409, "maximum 20 devices; remove an old device first"}
			}
			device = &Device{ID: req.DeviceID, SecretHash: digest(req.DeviceSecret), Entries: []Entry{}}
			account.Devices[req.DeviceID] = device
		} else if subtle.ConstantTimeCompare([]byte(device.SecretHash), []byte(digest(req.DeviceSecret))) != 1 {
			return apiError{403, "device identity mismatch"}
		}
		device.Name = req.DeviceName
		device.Platform = req.Platform
		for k, v := range s.state.Sessions {
			if time.Now().After(v.ExpiresAt) || (v.Username == req.Username && v.DeviceID == req.DeviceID) {
				delete(s.state.Sessions, k)
			}
		}
		s.state.Sessions[digest(token)] = Session{Username: req.Username, DeviceID: req.DeviceID, ExpiresAt: expires}
		account.Revision++
		return nil
	})
	if err != nil {
		fail(w, err)
		return
	}
	s.changed(req.Username)
	respond(w, 200, map[string]any{"token": token, "deviceId": req.DeviceID, "username": req.Username, "expiresAt": expires})
}

// Caller holds the store mutex; all identities are taken from the session.
func (a *API) session(r *http.Request) (Session, error) {
	auth := r.Header.Get("Authorization")
	if !strings.HasPrefix(auth, "Bearer ") {
		return Session{}, apiError{401, "sign in required"}
	}
	token := strings.TrimPrefix(auth, "Bearer ")
	sess, ok := a.store.state.Sessions[digest(token)]
	if !ok || time.Now().After(sess.ExpiresAt) {
		return Session{}, apiError{401, "session expired or revoked"}
	}
	account := a.store.state.Accounts[sess.Username]
	if account == nil || account.Devices[sess.DeviceID] == nil {
		return Session{}, apiError{401, "device revoked"}
	}
	return sess, nil
}

func (a *API) snapshot(w http.ResponseWriter, r *http.Request) {
	s := a.store
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, err := a.session(r)
	if err != nil {
		fail(w, err)
		return
	}
	account := s.state.Accounts[sess.Username]
	devices := make([]Device, 0, len(account.Devices))
	for _, v := range account.Devices {
		copy := *v
		copy.SecretHash = ""
		devices = append(devices, copy)
	}
	sort.Slice(devices, func(i, j int) bool { return devices[i].ID < devices[j].ID })
	respond(w, 200, map[string]any{"revision": account.Revision, "devices": devices, "historyLimit": historyLimit})
}

func (a *API) upload(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ID         string `json:"id"`
		Nonce      string `json:"nonce"`
		Ciphertext string `json:"ciphertext"`
	}
	if err := decode(w, r, &req); err != nil {
		fail(w, err)
		return
	}
	nonce, ne := base64.StdEncoding.DecodeString(req.Nonce)
	cipher, ce := base64.StdEncoding.DecodeString(req.Ciphertext)
	if !idPattern.MatchString(req.ID) || ne != nil || len(nonce) != 12 || ce != nil || len(cipher) < 17 || len(cipher) > 64*1024+16 {
		fail(w, bad("invalid encrypted entry; maximum text size is 64 KiB"))
		return
	}
	s := a.store
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, err := a.session(r)
	if err != nil {
		fail(w, err)
		return
	}
	if a.limited("upload:"+sess.Username+":"+sess.DeviceID, 240) {
		fail(w, apiError{429, "upload rate limit; retry later"})
		return
	}
	account := s.state.Accounts[sess.Username]
	device := account.Devices[sess.DeviceID]
	for _, d := range account.Devices {
		for _, e := range d.Entries {
			if e.ID == req.ID {
				if e.DeviceID != sess.DeviceID || e.Ciphertext != req.Ciphertext || e.Nonce != req.Nonce {
					fail(w, apiError{409, "entry ID collision"})
					return
				}
				respond(w, 200, e)
				return
			}
		}
	}
	e := Entry{ID: req.ID, DeviceID: sess.DeviceID, Nonce: req.Nonce, Ciphertext: req.Ciphertext, CreatedAt: time.Now().UTC()}
	err = s.mutate(func() error {
		device.Entries = append([]Entry{e}, device.Entries...)
		if len(device.Entries) > historyLimit {
			device.Entries = device.Entries[:historyLimit]
		}
		account.Revision++
		return nil
	})
	if err != nil {
		fail(w, err)
		return
	}
	s.changed(sess.Username)
	respond(w, 201, e)
}

func (a *API) deleteEntry(w http.ResponseWriter, r *http.Request) {
	s := a.store
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, err := a.session(r)
	if err != nil {
		fail(w, err)
		return
	}
	account := s.state.Accounts[sess.Username]
	err = s.mutate(func() error {
		for _, d := range account.Devices {
			for i, e := range d.Entries {
				if e.ID == r.PathValue("id") {
					d.Entries = append(d.Entries[:i], d.Entries[i+1:]...)
					account.Revision++
					return nil
				}
			}
		}
		return apiError{404, "entry not found"}
	})
	if err != nil {
		fail(w, err)
		return
	}
	s.changed(sess.Username)
	respond(w, 200, map[string]bool{"ok": true})
}

func (a *API) deleteDevice(w http.ResponseWriter, r *http.Request) {
	s := a.store
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, err := a.session(r)
	if err != nil {
		fail(w, err)
		return
	}
	account := s.state.Accounts[sess.Username]
	id := r.PathValue("id")
	if account.Devices[id] == nil {
		fail(w, apiError{404, "device not found"})
		return
	}
	err = s.mutate(func() error {
		delete(account.Devices, id)
		for k, v := range s.state.Sessions {
			if v.Username == sess.Username && v.DeviceID == id {
				delete(s.state.Sessions, k)
			}
		}
		account.Revision++
		return nil
	})
	if err != nil {
		fail(w, err)
		return
	}
	s.changed(sess.Username)
	respond(w, 200, map[string]bool{"ok": true})
}

func (a *API) logout(w http.ResponseWriter, r *http.Request) {
	s := a.store
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, err := a.session(r)
	if err != nil {
		fail(w, err)
		return
	}
	err = s.mutate(func() error {
		delete(s.state.Sessions, digest(strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")))
		return nil
	})
	if err != nil {
		fail(w, err)
		return
	}
	s.changed(sess.Username)
	respond(w, 200, map[string]bool{"ok": true})
}

func (a *API) events(w http.ResponseWriter, r *http.Request) {
	s := a.store
	s.mu.Lock()
	sess, err := a.session(r)
	s.mu.Unlock()
	if err != nil {
		fail(w, err)
		return
	}
	f, ok := w.(http.Flusher)
	if !ok {
		fail(w, errors.New("streaming unavailable"))
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("X-Accel-Buffering", "no")
	// Per-write deadlines keep stalled clients from occupying goroutines forever.
	controller := http.NewResponseController(w)
	tick := time.NewTicker(15 * time.Second)
	defer tick.Stop()
	for {
		s.mu.Lock()
		_, err = a.session(r)
		if err != nil {
			s.mu.Unlock()
			return
		}
		rev := s.state.Accounts[sess.Username].Revision
		ch := s.channel(sess.Username)
		s.mu.Unlock()
		_ = controller.SetWriteDeadline(time.Now().Add(10 * time.Second))
		if _, err = fmt.Fprintf(w, "event: changed\ndata: %d\n\n", rev); err != nil {
			return
		}
		f.Flush()
		select {
		case <-r.Context().Done():
			return
		case <-ch:
		case <-tick.C:
		}
	}
}

func main() {
	path := os.Getenv("CLIPBRIDGE_DB")
	if path == "" {
		path = "data/clipbridge.json"
	}
	addr := os.Getenv("CLIPBRIDGE_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8787"
	}
	s, err := openStore(path)
	if err != nil {
		log.Fatal(err)
	}
	a := newAPI(s)
	a.allowRegistration = os.Getenv("CLIPBRIDGE_REGISTRATION") != "closed"
	a.lanOnly = os.Getenv("CLIPBRIDGE_LAN_ONLY") == "true"
	server := &http.Server{Addr: addr, Handler: a.handler(), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 15 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 * 1024}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	server.BaseContext = func(net.Listener) context.Context { return ctx }
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdown)
	}()
	log.Printf("ClipBridge listening on %s; use an HTTPS reverse proxy outside localhost", addr)
	if err = server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}
