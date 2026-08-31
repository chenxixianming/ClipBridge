package main

import (
	"bufio"
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"
)

func fixture(t *testing.T) (*API, *httptest.Server) {
	t.Helper()
	s, err := openStore(filepath.Join(t.TempDir(), "db.json"))
	if err != nil {
		t.Fatal(err)
	}
	a := newAPI(s)
	ts := httptest.NewServer(a.handler())
	t.Cleanup(ts.Close)
	return a, ts
}

func TestLANBoundary(t *testing.T) {
	a, _ := fixture(t)
	a.lanOnly = true
	for _, tc := range []struct {
		remote, header string
		status         int
	}{
		{"192.168.1.2:1234", "", 200}, {"10.0.0.2:1234", "", 200},
		{"172.16.1.2:1234", "", 200}, {"127.0.0.1:1234", "", 200},
		{"8.8.8.8:1234", "", 403}, {"172.32.0.1:1234", "", 403},
		{"invalid", "", 403}, {"169.254.1.2:1234", "", 403},
		{"127.0.0.1:1234", "Forwarded", 403},
		{"127.0.0.1:1234", "X-Forwarded-For", 403},
		{"127.0.0.1:1234", "CF-Connecting-IP", 403},
	} {
		r := httptest.NewRequest("GET", "/healthz", nil)
		r.RemoteAddr = tc.remote
		if tc.header != "" {
			r.Header.Set(tc.header, "192.168.1.2")
		}
		w := httptest.NewRecorder()
		a.handler().ServeHTTP(w, r)
		if w.Code != tc.status {
			t.Errorf("%s %s: got %d, want %d", tc.remote, tc.header, w.Code, tc.status)
		}
	}
}

func request(t *testing.T, ts *httptest.Server, method, path, token string, body any, status int) map[string]any {
	t.Helper()
	b, _ := json.Marshal(body)
	req, err := http.NewRequest(method, ts.URL+path, bytes.NewReader(b))
	if err != nil {
		t.Fatal(err)
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := ts.Client().Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var result map[string]any
	if err = json.NewDecoder(resp.Body).Decode(&result); err != nil {
		t.Fatal(err)
	}
	if resp.StatusCode != status {
		t.Fatalf("%s %s: got %d want %d: %v", method, path, resp.StatusCode, status, result)
	}
	return result
}

func credentials(username, device string) map[string]any {
	return map[string]any{"username": username, "authKey": digest("password:" + username), "deviceId": digest(device), "deviceSecret": digest("secret:" + device), "deviceName": device, "platform": "linux"}
}
func login(t *testing.T, ts *httptest.Server, user, device string, register bool) string {
	t.Helper()
	path := "/v1/login"
	if register {
		path = "/v1/register"
	}
	return request(t, ts, "POST", path, "", credentials(user, device), 200)["token"].(string)
}
func encrypted(id string) map[string]any {
	return map[string]any{"id": digest(id), "nonce": base64.StdEncoding.EncodeToString(make([]byte, 12)), "ciphertext": base64.StdEncoding.EncodeToString([]byte("opaque-encrypted-payload-with-tag"))}
}

func TestHistoryIsTenPerDeviceAndIdempotent(t *testing.T) {
	_, ts := fixture(t)
	one := login(t, ts, "alice", "laptop", true)
	two := login(t, ts, "alice", "phone", false)
	for i := 0; i < 13; i++ {
		request(t, ts, "POST", "/v1/entries", one, encrypted(fmt.Sprint(i)), 201)
	}
	request(t, ts, "POST", "/v1/entries", one, encrypted("12"), 200)
	request(t, ts, "POST", "/v1/entries", two, encrypted("phone-copy"), 201)
	snap := request(t, ts, "GET", "/v1/snapshot", two, nil, 200)
	devices := snap["devices"].([]any)
	if len(devices) != 2 {
		t.Fatal(snap)
	}
	for _, raw := range devices {
		d := raw.(map[string]any)
		if _, ok := d["secretHash"]; ok {
			t.Fatal("device secret leaked")
		}
		entries := d["entries"].([]any)
		if d["name"] == "laptop" {
			if len(entries) != 10 {
				t.Fatal(len(entries))
			}
			if entries[0].(map[string]any)["id"] != digest("12") || entries[9].(map[string]any)["id"] != digest("3") {
				t.Fatal(entries)
			}
		} else if len(entries) != 1 {
			t.Fatal(entries)
		}
	}
}

func TestAccountIsolationAndRevocation(t *testing.T) {
	_, ts := fixture(t)
	alice := login(t, ts, "alice", "alice-linux", true)
	phone := login(t, ts, "alice", "alice-phone", false)
	bob := login(t, ts, "bobby", "bob-linux", true)
	request(t, ts, "POST", "/v1/entries", alice, encrypted("alice-copy"), 201)
	request(t, ts, "DELETE", "/v1/entries/"+digest("alice-copy"), bob, nil, 404)
	request(t, ts, "DELETE", "/v1/devices/"+digest("alice-linux"), bob, nil, 404)
	b := request(t, ts, "GET", "/v1/snapshot", bob, nil, 200)
	if len(b["devices"].([]any)) != 1 {
		t.Fatal(b)
	}
	request(t, ts, "DELETE", "/v1/devices/"+digest("alice-phone"), alice, nil, 200)
	request(t, ts, "POST", "/v1/entries", phone, encrypted("revoked"), 401)
	request(t, ts, "POST", "/v1/logout", alice, nil, 200)
	request(t, ts, "GET", "/v1/snapshot", alice, nil, 401)
}

func TestValidationAndDeviceImpersonation(t *testing.T) {
	_, ts := fixture(t)
	token := login(t, ts, "alice", "laptop", true)
	creds := credentials("alice", "laptop")
	creds["deviceSecret"] = digest("wrong")
	request(t, ts, "POST", "/v1/login", "", creds, 403)
	creds = credentials("alice", "new-device")
	creds["authKey"] = digest("bad-password")
	request(t, ts, "POST", "/v1/login", "", creds, 401)
	request(t, ts, "GET", "/v1/snapshot", "", nil, 401)
	badEntry := encrypted("malformed")
	badEntry["nonce"] = "invalid"
	request(t, ts, "POST", "/v1/entries", token, badEntry, 400)
	badEntry = encrypted("oversized")
	badEntry["ciphertext"] = base64.StdEncoding.EncodeToString(make([]byte, 65553))
	request(t, ts, "POST", "/v1/entries", token, badEntry, 400)
	badEntry = encrypted("forged-source")
	badEntry["deviceId"] = digest("other")
	request(t, ts, "POST", "/v1/entries", token, badEntry, 400)
}

func TestPersistenceAndWriteRollback(t *testing.T) {
	a, ts := fixture(t)
	token := login(t, ts, "alice", "laptop", true)
	request(t, ts, "POST", "/v1/entries", token, encrypted("saved"), 201)
	reopened, err := openStore(a.store.path)
	if err != nil {
		t.Fatal(err)
	}
	if len(reopened.state.Accounts["alice"].Devices[digest("laptop")].Entries) != 1 {
		t.Fatal("entry not persisted")
	}
	info, err := os.Stat(a.store.path)
	if err != nil {
		t.Fatal(err)
	}
	// Windows reports Unix mode bits as writable/readable for everyone; access
	// there is governed by NTFS ACLs on the user data directory, not chmod.
	if runtime.GOOS != "windows" && info.Mode().Perm() != 0600 {
		t.Fatal(info.Mode())
	}
	a.store.mu.Lock()
	a.store.path = filepath.Join(a.store.path, "cannot-write.json")
	a.store.mu.Unlock()
	request(t, ts, "POST", "/v1/entries", token, encrypted("failed-write"), 500)
	snap := request(t, ts, "GET", "/v1/snapshot", token, nil, 200)
	entries := snap["devices"].([]any)[0].(map[string]any)["entries"].([]any)
	if len(entries) != 1 {
		t.Fatal("failed write changed memory")
	}
}

func TestConcurrentCopiesRetainTen(t *testing.T) {
	_, ts := fixture(t)
	token := login(t, ts, "alice", "laptop", true)
	var wg sync.WaitGroup
	for i := 0; i < 30; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			request(t, ts, "POST", "/v1/entries", token, encrypted(fmt.Sprint(i)), 201)
		}(i)
	}
	wg.Wait()
	snap := request(t, ts, "GET", "/v1/snapshot", token, nil, 200)
	entries := snap["devices"].([]any)[0].(map[string]any)["entries"].([]any)
	if len(entries) != 10 {
		t.Fatal(len(entries))
	}
}

func TestSSEChangesAndRevocation(t *testing.T) {
	_, ts := fixture(t)
	token := login(t, ts, "alice", "laptop", true)
	client := &http.Client{Timeout: 3 * time.Second}
	req, _ := http.NewRequest("GET", ts.URL+"/v1/events", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	reader := bufio.NewReader(resp.Body)
	readEvent := func() string {
		t.Helper()
		var lines strings.Builder
		for {
			line, e := reader.ReadString('\n')
			if e != nil {
				t.Fatal(e)
			}
			if line == "\n" {
				return lines.String()
			}
			lines.WriteString(line)
		}
	}
	if !strings.Contains(readEvent(), "data: 1") {
		t.Fatal("missing initial revision")
	}
	request(t, ts, "POST", "/v1/entries", token, encrypted("stream"), 201)
	if !strings.Contains(readEvent(), "data: 2") {
		t.Fatal("missing upload event")
	}
	request(t, ts, "POST", "/v1/logout", token, nil, 200)
	if _, err = reader.ReadByte(); err == nil {
		t.Fatal("revoked stream remained open")
	}
}

func TestExpiryAndRateLimit(t *testing.T) {
	a, ts := fixture(t)
	token := login(t, ts, "alice", "laptop", true)
	a.store.mu.Lock()
	sess := a.store.state.Sessions[digest(token)]
	sess.ExpiresAt = time.Now().Add(-time.Minute)
	a.store.state.Sessions[digest(token)] = sess
	a.store.mu.Unlock()
	request(t, ts, "GET", "/v1/snapshot", token, nil, 401)
	for i := 0; i < 19; i++ {
		request(t, ts, "POST", "/v1/login", "", credentials("nobody", "device"), 401)
	}
	request(t, ts, "POST", "/v1/login", "", credentials("nobody", "device"), 429)
}
