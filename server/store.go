package main

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

const historyLimit = 10
const deviceLimit = 20

type Entry struct {
	ID         string    `json:"id"`
	DeviceID   string    `json:"deviceId"`
	Nonce      string    `json:"nonce"`
	Ciphertext string    `json:"ciphertext"`
	CreatedAt  time.Time `json:"createdAt"`
}

type Device struct {
	ID         string  `json:"id"`
	Name       string  `json:"name"`
	Platform   string  `json:"platform"`
	SecretHash string  `json:"secretHash,omitempty"`
	Entries    []Entry `json:"entries"`
}

type Account struct {
	Username string             `json:"username"`
	AuthHash string             `json:"authHash"`
	Devices  map[string]*Device `json:"devices"`
	Revision uint64             `json:"revision"`
}

type Session struct {
	Username  string    `json:"username"`
	DeviceID  string    `json:"deviceId"`
	ExpiresAt time.Time `json:"expiresAt"`
}

type State struct {
	Version  int                 `json:"version"`
	Accounts map[string]*Account `json:"accounts"`
	Sessions map[string]Session  `json:"sessions"`
}

type Store struct {
	mu    sync.Mutex
	path  string
	state State
	wake  map[string]chan struct{}
}

func openStore(path string) (*Store, error) {
	s := &Store{path: path, state: State{Version: 1, Accounts: map[string]*Account{}, Sessions: map[string]Session{}}, wake: map[string]chan struct{}{}}
	if path == "" {
		return s, nil
	}
	b, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err = json.Unmarshal(b, &s.state); err != nil {
		return nil, fmt.Errorf("invalid database: %w", err)
	}
	if s.state.Version != 1 || s.state.Accounts == nil || s.state.Sessions == nil {
		return nil, errors.New("unsupported database format")
	}
	return s, nil
}

// mutate commits a new snapshot atomically. Failed writes restore the old state;
// callers must not retain pointers into state across this boundary.
func (s *Store) mutate(fn func() error) error {
	before, err := json.Marshal(s.state)
	if err != nil {
		return err
	}
	if err = fn(); err == nil {
		err = s.save()
	}
	if err != nil {
		var old State
		if decodeErr := json.Unmarshal(before, &old); decodeErr != nil {
			panic(decodeErr)
		}
		s.state = old
	}
	return err
}

func (s *Store) save() error {
	if s.path == "" {
		return nil
	}
	if err := os.MkdirAll(filepath.Dir(s.path), 0700); err != nil {
		return err
	}
	b, err := json.Marshal(s.state)
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(s.path), ".clipbridge-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if err = f.Chmod(0600); err == nil {
		_, err = f.Write(b)
	}
	if err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), s.path)
}

func (s *Store) changed(username string) {
	if ch, ok := s.wake[username]; ok {
		close(ch)
	}
	s.wake[username] = make(chan struct{})
}

func (s *Store) channel(username string) chan struct{} {
	if s.wake[username] == nil {
		s.wake[username] = make(chan struct{})
	}
	return s.wake[username]
}

func randomID() string {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}

func digest(value string) string {
	h := sha256.Sum256([]byte(value))
	return hex.EncodeToString(h[:])
}
