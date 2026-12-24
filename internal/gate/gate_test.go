package gate

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"networkguard/contract"
	"networkguard/internal/core"
)

func open(t *testing.T, dir string, now func() time.Time) (*core.Engine, *Gate) {
	t.Helper()
	var e *core.Engine
	e, err := core.Open(core.Options{Dir: dir, Version: "0.0.0", Platform: "test", Now: now,
		RulesChanged: func() { e.SetHealth(core.Health{Active: true}) }})
	if err != nil {
		t.Fatal(err)
	}
	e.SetHealth(core.Health{Active: true})
	g, err := Open(e, Options{Dir: dir, Name: "Bu cihaz", Now: now, Iterations: 10})
	if err != nil {
		t.Fatal(err)
	}
	return e, g
}

// match: want'taki "*" her değere uyar.
func match(want, got any) bool {
	if want == "*" {
		return true
	}
	w, ok := want.(map[string]any)
	if !ok {
		ws, ok := want.([]any)
		gs, gok := got.([]any)
		if !ok || !gok || len(ws) != len(gs) {
			return reflect.DeepEqual(want, got)
		}
		for i := range ws {
			if !match(ws[i], gs[i]) {
				return false
			}
		}
		return true
	}
	g, ok := got.(map[string]any)
	if !ok || len(w) != len(g) {
		return false
	}
	for k, v := range w {
		if x, ok := g[k]; !ok || !match(v, x) {
			return false
		}
	}
	return true
}

// TestVectors Android'deki kapıyla ortak örnekleri dener.
func TestVectors(t *testing.T) {
	b, err := contract.Vectors.ReadFile("vectors/app.json")
	if err != nil {
		t.Fatal(err)
	}
	var v struct {
		Steps []struct {
			Name, Via string
			Wait      int
			Request   contract.Message
			Result    any
			Error     map[string]any
		}
	}
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatal(err)
	}
	at := time.Date(2026, 1, 5, 9, 0, 0, 0, time.UTC)
	dir := t.TempDir()
	e, g := open(t, dir, func() time.Time { return at })
	s := g.Session()
	for _, x := range v.Steps {
		at = at.Add(time.Duration(x.Wait) * time.Second)
		handle := s.Handle
		if x.Via == "bridge" {
			handle = e.Handle
		}
		raw, _ := json.Marshal(handle(x.Request))
		var got map[string]any
		_ = json.Unmarshal(raw, &got)
		if x.Error != nil {
			ge, _ := got["error"].(map[string]any)
			if ge == nil || ge["code"] != x.Error["code"] || !reflect.DeepEqual(ge["data"], x.Error["data"]) {
				t.Errorf("%s: %s", x.Name, raw)
			}
		} else if !match(x.Result, got["result"]) {
			t.Errorf("%s: %s", x.Name, raw)
		}
	}
	// Günlük site adını ve parolayı taşımaz.
	a, err := os.ReadFile(filepath.Join(dir, fileAudit))
	if err != nil || strings.Contains(string(a), "example.com") || strings.Contains(string(a), "1234") {
		t.Errorf("günlük: %s, %v", a, err)
	}
	if !strings.Contains(string(a), `"denied"`) || !strings.Contains(string(a), "1. liste, yasaklılar kapalı, 1 site") {
		t.Errorf("günlük eksik: %s", a)
	}
}

func ask(t *testing.T, s *Session, method, params string) contract.Message {
	t.Helper()
	return s.Handle(contract.Message{V: 1, ID: 1, Method: method, Params: json.RawMessage(params)})
}

// TestReopen: parola, bekleme süresi ve görev yeniden başlatınca kalır; kilit her bağlantıda ayrıdır.
func TestReopen(t *testing.T) {
	dir, at := t.TempDir(), time.Date(2026, 1, 5, 9, 0, 0, 0, time.UTC)
	now := func() time.Time { return at }
	_, g := open(t, dir, now)
	s := g.Session()
	if r := ask(t, s, "netguard.password", `{"password":"1234"}`); r.Error != nil {
		t.Fatal(r.Error)
	}
	if r := ask(t, g.Session(), "netguard.rules.get", `{}`); r.Error == nil || r.Error.Code != contract.CodeProof {
		t.Fatalf("ikinci pencere açık: %+v", r)
	}
	for range attempts {
		ask(t, s, "netguard.unlock", `{"password":"0000"}`)
	}
	at = at.Add(-time.Hour) // saat geri alındı: bekleme uzamaz
	_, g = open(t, dir, now)
	r := ask(t, g.Session(), "netguard.unlock", `{"password":"1234"}`)
	if r.Error == nil || r.Error.Code != CodeLockedOut || r.Error.Data["retryAfter"] != 300 {
		t.Fatalf("bekleme: %+v", r.Error)
	}
	if err := os.WriteFile(filepath.Join(dir, fileData), []byte("{"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := Open(nil, Options{Dir: dir}); err == nil {
		t.Fatal("bozuk parola kaydıyla kapı açıldı")
	}
}
