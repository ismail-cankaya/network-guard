// Package gate, Güvenlik ağının kendi uygulamasının motora açılan kapısıdır (ADR-0023). Uzaktan
// kontrol köprüsünün yaptığını motorun içinde yapar: parolayı doğrular, denemeleri sayar, kural
// değişikliklerini günlüğe yazar. Android karşılığı: networkguard/Gate.kt.
package gate

import (
	"bytes"
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"time"
	"unicode/utf8"

	"networkguard/contract"
	"networkguard/internal/core"
)

const (
	fileData  = "app.json"
	fileAudit = "app-audit.jsonl"

	attempts    = 5
	lockout     = 5 * time.Minute
	idle        = 10 * time.Minute
	minPassword = 4
	maxPassword = 128
	maxAudit    = 256 << 10
	keepAudit   = 500
	sendAudit   = 200

	methodUnlock   = "netguard.unlock"
	methodLock     = "netguard.lock"
	methodPassword = "netguard.password"
	methodAudit    = "netguard.audit"
)

// Hata kodları; uygulama metni bunlardan seçer.
const (
	CodeBadPassword = "bad_password" // Data.remainingAttempts
	CodeLockedOut   = "locked_out"   // Data.retryAfter (saniye)
	CodeNoPassword  = "no_password"
)

// Options, kapının ayarlarıdır.
type Options struct {
	Dir  string
	Name string // yönetici listesinde görünen ad
	Now  func() time.Time
	// Iterations parola özetinin tur sayısı; 0: varsayılan.
	Iterations int
}

type data struct {
	Salt       []byte `json:"salt,omitempty"`
	Hash       []byte `json:"hash,omitempty"`
	Iterations int    `json:"iterations,omitempty"`
	Fails      int    `json:"fails,omitempty"`
	Until      int64  `json:"until,omitempty"` // yeniden denenebileceği an (ms)
}

type entry struct {
	At     time.Time `json:"at"`
	Name   string    `json:"name"`
	Action string    `json:"action"`
	Result string    `json:"result"`
	Detail string    `json:"detail"`
}

// Gate, bütün bağlantıların ortak durumudur.
type Gate struct {
	e *core.Engine
	o Options

	mu sync.Mutex
	d  data
}

// Open parola kaydını okur. Kayıt bozuksa hata döner: parola sorulmadan yenisi konamasın.
func Open(e *core.Engine, o Options) (*Gate, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.Iterations == 0 {
		o.Iterations = 210_000
	}
	g := &Gate{e: e, o: o}
	b, err := os.ReadFile(g.path(fileData))
	if errors.Is(err, fs.ErrNotExist) {
		return g, nil
	} else if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(b, &g.d); err != nil {
		return nil, fmt.Errorf("%s: %w", fileData, err)
	}
	return g, nil
}

func (g *Gate) path(name string) string { return filepath.Join(g.o.Dir, name) }

// Serve bir uygulama bağlantısını yanıtlar; kilit bağlantıyla birlikte kapanır.
func (g *Gate) Serve(ctx context.Context, c io.ReadWriteCloser) {
	g.e.ServeWith(ctx, c, g.Session().Handle)
}

// Session bir uygulama penceresidir.
type Session struct {
	g    *Gate
	mu   sync.Mutex
	open bool
	used time.Time
}

// Session kilitli başlar.
func (g *Gate) Session() *Session { return &Session{g: g} }

// proof kilit açıksa süresini uzatır.
func (s *Session) proof(extend bool) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.g.o.Now()
	if d := now.Sub(s.used); d < 0 || d >= idle {
		s.open = false
	}
	if s.open && extend {
		s.used = now
	}
	return s.open
}

func (s *Session) set(open bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.open, s.used = open, s.g.o.Now()
}

func fail(code, msg string) *contract.Error { return &contract.Error{Code: code, Message: msg} }

// Handle tek isteği yanıtlar. İstekteki `from` kullanılmaz.
func (s *Session) Handle(m contract.Message) contract.Message {
	res, err := s.dispatch(m)
	out := contract.Message{V: contract.Version, ID: m.ID, Result: res}
	if err != nil {
		var ce *contract.Error
		if !errors.As(err, &ce) {
			s.g.e.Log().Error("uygulama isteği yapılamadı", "method", m.Method, "err", err)
			ce = fail(contract.CodeInternal, "istek yapılamadı")
		}
		out.Result, out.Error = nil, ce
	}
	return out
}

func (s *Session) dispatch(m contract.Message) (json.RawMessage, error) {
	if m.Method == contract.MethodHello {
		return s.engine(m.V, m.Method, nil, false)
	}
	if m.V < contract.MinVersion || m.V > contract.Version {
		return nil, fail(contract.CodeUpdate, "sözleşme sürümü uyuşmuyor")
	}
	var p struct {
		Password string          `json:"password"`
		List     json.RawMessage `json:"list"`
		ID       string          `json:"id"`
		Role     string          `json:"role"`
	}
	if len(m.Params) > 0 && json.Unmarshal(m.Params, &p) != nil {
		return nil, fail(contract.CodeInvalid, "istek çözülemedi")
	}
	switch m.Method {
	case contract.MethodStatus:
		return s.status()
	case methodLock:
		s.set(false)
		return json.RawMessage("{}"), nil
	}
	if err := s.mine(); err != nil {
		return nil, err
	}
	switch m.Method {
	case methodUnlock:
		if err := s.g.check(p.Password); err != nil {
			var ce *contract.Error
			if errors.As(err, &ce) && ce.Code == CodeBadPassword {
				err = errors.Join(s.g.record(m.Method, "denied", ""), err)
			}
			return nil, err
		}
		if err := s.g.record(m.Method, "allowed", ""); err != nil {
			return nil, err
		}
		return s.unlocked()
	case methodPassword: // ilki kanıtsız konur
		if s.g.hasPassword() && !s.proof(true) {
			return nil, fail(contract.CodeProof, "parola gerekli")
		}
		if n := utf8.RuneCountInString(p.Password); n < minPassword || n > maxPassword {
			return nil, fail(contract.CodeInvalid, "parola 4-128 karakter olmalı")
		}
		if err := s.g.record(m.Method, "allowed", ""); err != nil {
			return nil, err
		}
		if err := s.g.setPassword(p.Password); err != nil {
			return nil, err
		}
		return s.unlocked()
	}
	if !s.proof(true) {
		return nil, fail(contract.CodeProof, "parola gerekli")
	}
	detail, logged := "", true
	switch m.Method {
	case methodAudit:
		return s.g.audit()
	case contract.MethodRulesPut:
		detail = listDetail(p.List)
	case contract.MethodManagersSet, contract.MethodManagersRemove:
		name, err := s.deviceName(p.ID, m.Method == contract.MethodManagersSet)
		if err != nil {
			return nil, err
		}
		if m.Params, err = json.Marshal(map[string]string{"id": p.ID, "name": name, "role": p.Role}); err != nil {
			return nil, err
		}
		if detail = name; p.Role != "" {
			detail += " (" + p.Role + ")"
		}
	case contract.MethodLogClear:
	case contract.MethodRulesGet, contract.MethodCheck, contract.MethodLogGet, contract.MethodManagersGet:
		logged = false
	default:
		return nil, fail(contract.CodeUnknown, "bilinmeyen metot")
	}
	if logged {
		if err := s.g.record(m.Method, "allowed", detail); err != nil { // günlüksüz işlem yapılmaz
			return nil, err
		}
	}
	res, err := s.engine(m.V, m.Method, m.Params, true)
	if err != nil && logged {
		err = errors.Join(err, s.g.record(m.Method, "failed", detail))
	}
	return res, err
}

// engine isteği motora uygulamanın kimliğiyle iletir.
func (s *Session) engine(v int, method string, params json.RawMessage, proof bool) (json.RawMessage, error) {
	r := s.g.e.Handle(contract.Message{V: v, Method: method, Params: params,
		From: &contract.From{ID: contract.AppID, Name: s.g.o.Name, App: true, Proof: proof}})
	if r.Error != nil {
		return nil, r.Error
	}
	return r.Result, nil
}

// deviceName adı köprünün bildirdiği eşli cihazlardan alır; görev yalnız onlardan birine verilir.
func (s *Session) deviceName(id string, paired bool) (string, error) {
	raw, err := s.engine(contract.Version, contract.MethodManagersGet, nil, true)
	if err != nil {
		return "", err
	}
	type device struct{ ID, Name string }
	var l struct{ Managers, Paired []device }
	if err := json.Unmarshal(raw, &l); err != nil {
		return "", err
	}
	if !paired {
		l.Paired = l.Managers
	}
	if i := slices.IndexFunc(l.Paired, func(d device) bool { return d.ID == id }); i >= 0 {
		return l.Paired[i].Name, nil
	}
	return "", fail(contract.CodeInvalid, "cihaz listede yok")
}

type engineStatus struct {
	HasManager bool   `json:"hasManager"`
	Role       string `json:"role"`
}

func (s *Session) read() (raw json.RawMessage, st engineStatus, err error) {
	if raw, err = s.engine(contract.Version, contract.MethodStatus, nil, false); err == nil {
		err = json.Unmarshal(raw, &st)
	}
	return raw, st, err
}

// mine: kuralları başka bir cihaz yönetiyorsa bu uygulamanın parolası bir şey açmaz. Yoksa cihazı
// kullanan çocuk buradan yeni bir parola koyup kuralları devralabilirdi.
func (s *Session) mine() error {
	_, st, err := s.read()
	if err != nil {
		return err
	}
	if st.HasManager && st.Role != core.RoleManager {
		return fail(contract.CodeForbidden, "kuralları başka bir cihaz yönetiyor")
	}
	return nil
}

// unlocked kilidi açar; yönetici yoksa görevi üstlenir.
func (s *Session) unlocked() (json.RawMessage, error) {
	_, st, err := s.read()
	if err != nil {
		return nil, err
	}
	if !st.HasManager {
		p, err := json.Marshal(map[string]string{"id": contract.AppID, "name": s.g.o.Name})
		if err != nil {
			return nil, err
		}
		if _, err := s.engine(contract.Version, contract.MethodManagersSet, p, true); err != nil {
			return nil, err
		}
	}
	s.set(true)
	return s.status()
}

// status köprünün `netguard.status` yanıtıyla aynı biçimdedir; ekran ikisini ayırmaz.
func (s *Session) status() (json.RawMessage, error) {
	raw, st, err := s.read()
	if err != nil {
		return nil, err
	}
	if !s.g.e.HasPeople() { // kişileri uzaktan kontrol bildirir
		var m map[string]any
		if err := json.Unmarshal(raw, &m); err != nil {
			return nil, err
		}
		if f, ok := m["features"].([]any); ok {
			m["features"] = slices.DeleteFunc(f, func(x any) bool { return x == "profiles" || x == "person" })
		}
		if raw, err = json.Marshal(m); err != nil {
			return nil, err
		}
	}
	other := st.HasManager && st.Role != core.RoleManager
	return json.Marshal(map[string]any{"state": "ready", "unlocked": s.proof(false) && st.Role == core.RoleManager, "status": raw,
		"auth": map[string]bool{"parentPassword": s.g.hasPassword(), "key": false, "setPassword": true, "audit": !other}})
}

func (g *Gate) hasPassword() bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	return len(g.d.Hash) > 0
}

func (g *Gate) setPassword(p string) error {
	salt := make([]byte, 16)
	_, _ = rand.Read(salt)
	h, err := pbkdf2.Key(sha256.New, p, salt, g.o.Iterations, 32)
	if err != nil {
		return err
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.save(data{Salt: salt, Hash: h, Iterations: g.o.Iterations})
}

// check: beş yanlıştan sonra beş dakika beklenir. Deneme doğrulamadan önce sayılır.
func (g *Gate) check(p string) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	d := g.d
	if len(d.Hash) == 0 {
		return fail(CodeNoPassword, "parola belirlenmemiş")
	}
	if utf8.RuneCountInString(p) > maxPassword {
		return fail(contract.CodeInvalid, "parola çok uzun")
	}
	now := g.o.Now()
	if d.Until > 0 {
		// Saat geri alınsa da bekleme uzamaz.
		if wait := min(time.UnixMilli(d.Until).Sub(now), lockout); wait > 0 {
			return &contract.Error{Code: CodeLockedOut, Message: "çok fazla yanlış deneme",
				Data: map[string]any{"retryAfter": int((wait + time.Second - 1) / time.Second)}}
		}
		d.Fails, d.Until = 0, 0
	}
	d.Fails++
	if d.Fails >= attempts {
		d.Until = now.Add(lockout).UnixMilli()
	}
	if err := g.save(d); err != nil {
		return err
	}
	h, err := pbkdf2.Key(sha256.New, p, d.Salt, d.Iterations, len(d.Hash))
	if err != nil {
		return err
	}
	if subtle.ConstantTimeCompare(h, d.Hash) != 1 {
		return &contract.Error{Code: CodeBadPassword, Message: "parola yanlış",
			Data: map[string]any{"remainingAttempts": attempts - d.Fails}}
	}
	d.Fails, d.Until = 0, 0
	return g.save(d)
}

// save g.mu altında çağrılır. Yazma yarıda kalırsa eski kayıt durur.
func (g *Gate) save(d data) error {
	b, err := json.Marshal(d)
	if err != nil {
		return err
	}
	if err := replace(g.path(fileData), b); err != nil {
		return err
	}
	g.d = d
	return nil
}

func replace(path string, b []byte) error {
	tmp := path + ".tmp"
	f, err := os.OpenFile(tmp, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = f.Write(b)
	if err = errors.Join(err, f.Sync(), f.Close()); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// record günlüğe bir satır ekler; site adı ve parola yazılmaz.
func (g *Gate) record(action, result, detail string) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	if r := []rune(detail); len(r) > 200 {
		detail = string(r[:200])
	}
	b, err := json.Marshal(entry{g.o.Now().UTC().Truncate(time.Second), g.o.Name, action, result, detail})
	if err != nil {
		return err
	}
	path := g.path(fileAudit)
	f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = f.Write(append(b, '\n'))
	st, serr := f.Stat()
	if err = errors.Join(err, serr, f.Close()); err != nil || st.Size() <= maxAudit {
		return err
	}
	old, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	lines := bytes.SplitAfter(old, []byte("\n"))
	return replace(path, bytes.Join(lines[max(0, len(lines)-keepAudit):], nil))
}

// audit en yenisi başta.
func (g *Gate) audit() (json.RawMessage, error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	b, err := os.ReadFile(g.path(fileAudit))
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	out := []entry{}
	lines := bytes.Split(b, []byte("\n"))
	for _, l := range slices.Backward(lines) {
		var e entry
		if len(out) < sendAudit && json.Unmarshal(l, &e) == nil {
			out = append(out, e)
		}
	}
	return json.Marshal(map[string]any{"entries": out})
}

func listDetail(raw json.RawMessage) string {
	var l struct {
		Seq   int64             `json:"seq"`
		Mode  string            `json:"mode"`
		Sites []json.RawMessage `json:"sites"`
	}
	_ = json.Unmarshal(raw, &l)
	mode, ok := map[string]string{"free": "serbest", "list": "yasaklılar kapalı", "allowlist": "yalnız izinliler", "closed": "siteler kapalı"}[l.Mode]
	if !ok {
		mode = "bilinmeyen kip"
	}
	return fmt.Sprintf("%d. liste, %s, %d site", l.Seq, mode, len(l.Sites))
}
