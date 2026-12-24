package core

import (
	"bufio"
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"networkguard/contract"
)

type clock struct{ t time.Time }

func (c *clock) now() time.Time { return c.t }

func open(t *testing.T, dir string, c *clock) *Engine {
	t.Helper()
	var e *Engine
	var err error
	e, err = Open(Options{Dir: dir, Version: "0.0.0", Platform: "test", Now: c.now,
		RulesChanged: func() { e.SetHealth(Health{Active: true}) }})
	if err != nil {
		t.Fatal(err)
	}
	e.SetHealth(Health{Active: true})
	return e
}

func newClock() *clock { return &clock{time.Date(2026, 1, 5, 9, 0, 0, 0, time.UTC)} }

// match: want'taki "*" her değere uyar.
func match(want, got any) bool {
	if want == "*" {
		return true
	}
	w, ok := want.(map[string]any)
	if !ok {
		if ws, ok := want.([]any); ok {
			gs, ok := got.([]any)
			if !ok || len(ws) != len(gs) {
				return false
			}
			for i := range ws {
				if !match(ws[i], gs[i]) {
					return false
				}
			}
			return true
		}
		return reflect.DeepEqual(want, got)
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

// TestMessages sözleşmenin örneklerini gerçek bağlantı biçimiyle (satır satır JSON) dener.
func TestMessages(t *testing.T) {
	b, err := contract.Vectors.ReadFile("vectors/messages.json")
	if err != nil {
		t.Fatal(err)
	}
	var v struct {
		Steps []struct {
			Name    string
			Request json.RawMessage
			Result  any
			Error   map[string]any
		}
	}
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatal(err)
	}
	e := open(t, t.TempDir(), newClock())
	here, there := net.Pipe()
	go e.Serve(t.Context(), there)
	defer here.Close()
	in := bufio.NewScanner(here)
	for _, s := range v.Steps {
		var line strings.Builder
		_ = json.NewEncoder(&line).Encode(s.Request)
		if _, err := here.Write([]byte(line.String())); err != nil {
			t.Fatal(err)
		}
		var got map[string]any
		for got == nil || got["event"] != nil { // araya giren olaylar
			if !in.Scan() {
				t.Fatal("bağlantı kapandı")
			}
			got = nil
			_ = json.Unmarshal(in.Bytes(), &got)
		}
		if s.Error != nil {
			ge, _ := got["error"].(map[string]any)
			if ge == nil || ge["code"] != s.Error["code"] || !reflect.DeepEqual(ge["data"], s.Error["data"]) {
				t.Errorf("%s: %s", s.Name, in.Text())
			}
		} else if !match(s.Result, got["result"]) {
			t.Errorf("%s: %s", s.Name, in.Text())
		}
	}
}

func call(t *testing.T, e *Engine, from contract.From, method, params string) contract.Message {
	t.Helper()
	return e.Handle(contract.Message{V: 1, ID: 1, Method: method, From: &from, Params: json.RawMessage(params)})
}

var (
	local = contract.From{Local: true, Proof: true}
	phone = contract.From{ID: "tel-1", Proof: true}
)

func must(t *testing.T, m contract.Message) contract.Message {
	t.Helper()
	if m.Error != nil {
		t.Fatal(m.Error)
	}
	return m
}

func setup(t *testing.T, e *Engine) {
	t.Helper()
	must(t, call(t, e, local, contract.MethodManagersSet, `{"id":"tel-1","name":"Telefon"}`))
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":3,"mode":"list","sites":[{"site":"kapali.com","action":"block"}]}}`))
}

func TestSurvivesRestart(t *testing.T) {
	dir, c := t.TempDir(), newClock()
	e := open(t, dir, c)
	setup(t, e)
	if !e.Blocked("a.kapali.com") || e.Blocked("acik.com") {
		t.Fatal("kural uygulanmadı")
	}
	e.tick()
	e = open(t, dir, c)
	if !e.Blocked("kapali.com") {
		t.Error("kural yeniden başlayınca kayboldu")
	}
	if r := call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":3,"mode":"free","sites":[]}}`); r.Error == nil || r.Error.Code != contract.CodeStale {
		t.Errorf("eski liste yeniden başlayınca kabul edildi: %+v", r)
	}
	if s := string(must(t, call(t, e, phone, contract.MethodLogGet, `{}`)).Result); !strings.Contains(s, "a.kapali.com") || strings.Contains(s, "acik.com") {
		t.Error("kayıt:", s)
	}
}

func TestLogKeepsOneDay(t *testing.T) {
	dir, c := t.TempDir(), newClock()
	e := open(t, dir, c)
	setup(t, e)
	e.Blocked("kapali.com")
	c.t = c.t.Add(23 * time.Hour)
	e.Blocked("b.kapali.com")
	c.t = c.t.Add(time.Hour)
	e.tick()
	b, err := os.ReadFile(filepath.Join(dir, fileLog))
	if err != nil {
		t.Fatal(err)
	}
	if s := string(b); strings.Contains(s, `"kapali.com"`) || !strings.Contains(s, "b.kapali.com") {
		t.Error("dosyada:", s)
	}
}

func TestBrokenRulesFile(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, fileRules), []byte("{yarım"), 0o600); err != nil {
		t.Fatal(err)
	}
	e := open(t, dir, newClock())
	must(t, call(t, e, local, contract.MethodManagersSet, `{"id":"tel-1","name":"Telefon"}`))
	if s := string(must(t, call(t, e, phone, contract.MethodStatus, `{}`)).Result); !strings.Contains(s, `"rulesLost":true`) {
		t.Error("yönetici öğrenmedi:", s)
	}
	if e.Blocked("example.com") {
		t.Error("bozuk dosya interneti kapattı")
	}
}

func TestNotAppliedWhileInactive(t *testing.T) {
	e := open(t, t.TempDir(), newClock())
	setup(t, e)
	var events int
	defer e.Subscribe(func(m contract.Message) {
		if m.Event == contract.EventChanged {
			events++
		}
	})()
	e.SetHealth(Health{Problem: "redirect"})
	e.SetHealth(Health{Problem: "redirect"})
	if events != 1 {
		t.Errorf("%d olay", events)
	}
	if s := string(must(t, call(t, e, phone, contract.MethodStatus, `{}`)).Result); !strings.Contains(s, `"applied":false`) {
		t.Error(s)
	}
}

// Serbest kipte ve hiç liste gelmemişken sisteme dokunulmaz; liste uygulanmadan "uygulandı" denmez.
func TestEngaged(t *testing.T) {
	calls := 0
	e, err := Open(Options{Dir: t.TempDir(), RulesChanged: func() { calls++ }})
	if err != nil {
		t.Fatal(err)
	}
	e.SetHealth(Health{Active: true})
	put := func(list string) {
		t.Helper()
		if _, err := e.put(json.RawMessage(`{"list":` + list + `}`)); err != nil {
			t.Fatal(err)
		}
	}
	if e.Engaged() {
		t.Error("liste gelmeden devrede")
	}
	put(`{"seq":1,"mode":"free","sites":[]}`)
	if e.Engaged() || !e.health.Active {
		t.Error("serbest kipte devrede")
	}
	put(`{"seq":2,"mode":"closed","sites":[]}`)
	if !e.Engaged() || e.health.Active || calls != 2 {
		t.Errorf("devrede %v, sağlık %+v, çağrı %d", e.Engaged(), e.health, calls)
	}
}

// Süreli iznin saatini motor yazar; süresi dolunca kural döner ve sonraki listeden çıkar.
func TestPassExpires(t *testing.T) {
	c := newClock()
	e := open(t, t.TempDir(), c)
	setup(t, e)
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":4,"mode":"list","sites":[{"site":"kapali.com","action":"block"}],"passes":[{"id":"p","action":"allow","minutes":30}]}}`))
	if e.Blocked("kapali.com") {
		t.Error("izin uygulanmadı")
	}
	c.t = c.t.Add(-time.Hour)
	if !e.Blocked("kapali.com") {
		t.Error("saati geri almak izni sürdürdü")
	}
	c.t = c.t.Add(90 * time.Minute)
	if !e.Blocked("kapali.com") {
		t.Error("izin bitmedi")
	}
	if s := string(must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":5,"mode":"list","sites":[],"passes":[{"id":"p","action":"allow","from":"2026-01-05T09:00:00Z","until":"2026-01-05T09:30:00Z"}]}}`)).Result); strings.Contains(s, "passes") {
		t.Error("süresi dolan izin kaldı:", s)
	}
}

// Motor köprüden önce açılırsa son bilinen kişinin kuralları geçerlidir.
func TestPersonSurvivesRestart(t *testing.T) {
	dir, c := t.TempDir(), newClock()
	e := open(t, dir, c)
	setup(t, e)
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":4,"mode":"list","sites":[],"profiles":[{"id":"c","name":"Çocuk","link":"kid:1","mode":"closed"}]}}`))
	person := func(cur string) {
		t.Helper()
		must(t, call(t, e, contract.From{Bridge: true}, contract.MethodPerson, `{"people":[{"id":"kid:1","name":"Ali","kid":true}],"current":[`+cur+`]}`))
	}
	if e.Blocked("example.com") {
		t.Error("kişi bilinmeden profil uygulandı")
	}
	person(`"kid:1"`)
	e = open(t, dir, c)
	if !e.Blocked("example.com") {
		t.Error("yeniden başlayınca kişi unutuldu")
	}
	person("")
	if e.Blocked("example.com") {
		t.Error("çocuk ekrandan ayrılınca kural kaldı")
	}
}

// Kurallar uygulanamıyorsa yönetici bir kez uyarılır; düzelip yeniden bozulursa yine.
func TestInactiveAlert(t *testing.T) {
	e := open(t, t.TempDir(), newClock())
	n := 0
	defer e.Subscribe(func(m contract.Message) {
		if m.Event == contract.EventAlert && string(m.Data) == `{"what":"inactive"}` {
			n++
		}
	})()
	bad := Health{Problem: "redirect"}
	for i, h := range []Health{{}, {Active: true, Problem: "direct_dns"}, bad, {Problem: "port"}, bad} {
		e.SetHealth(h)
		if want := min(max(i-1, 0), 1); n != want {
			t.Errorf("%d: %d uyarı", i, n)
		}
	}
	e.SetHealth(Health{Active: true})
	e.SetHealth(bad)
	if n != 2 {
		t.Errorf("yeniden bozulunca %d", n)
	}
}

// Şifreli DNS denemeleri kapalıdır ama kayda girmez.
func TestSecureDNSNotLogged(t *testing.T) {
	e := open(t, t.TempDir(), newClock())
	setup(t, e)
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":4,"mode":"list","sites":[],"protect":{"browsers":false,"vpn":true}}}`))
	if !e.Blocked("use-application-dns.net") || !e.Blocked("www.nordvpn.com") || e.ProtectBrowsers() {
		t.Error("önlem uygulanmadı")
	}
	if s := string(must(t, call(t, e, phone, contract.MethodLogGet, `{}`)).Result); strings.Contains(s, "use-app") || !strings.Contains(s, `"vpn"`) {
		t.Error(s)
	}
}

func TestBackupManager(t *testing.T) {
	e := open(t, t.TempDir(), newClock())
	setup(t, e)
	tablet := contract.From{ID: "tel-2", Name: "Tablet", Proof: true}
	who := func() string {
		e.mu.Lock()
		defer e.mu.Unlock()
		s := ""
		for _, m := range e.managers {
			s += m.ID + ":" + m.Role + " "
		}
		return s
	}
	set := func(from contract.From, p string) *contract.Error {
		return call(t, e, from, contract.MethodManagersSet, p).Error
	}
	if set(phone, `{"id":"tel-1","name":"T","role":"backup"}`) == nil {
		t.Error("tek yönetici kendini yedek yaptı")
	}
	if set(phone, `{"id":"tel-2","name":"T","role":"x"}`) == nil {
		t.Error("bilinmeyen görev")
	}
	must(t, call(t, e, phone, contract.MethodManagersSet, `{"id":"tel-2","name":"Tablet","role":"backup"}`))
	if s := who(); s != "tel-1:manager tel-2:backup " {
		t.Error(s)
	}
	must(t, call(t, e, tablet, contract.MethodRulesGet, `{}`))
	if c := call(t, e, tablet, contract.MethodManagersRemove, `{"id":"tel-1","name":"x"}`).Error; c == nil || c.Code != contract.CodeForbidden {
		t.Error("yedek yöneticiyi çıkardı")
	}
	if c := set(tablet, `{"id":"tel-3","name":"x"}`); c == nil || c.Code != contract.CodeForbidden {
		t.Error("yedek başkasını seçti")
	}
	must(t, call(t, e, phone, contract.MethodManagersSet, `{"id":"tel-3","name":"Üç","role":"backup"}`))
	if s := who(); s != "tel-1:manager tel-3:backup " {
		t.Error("yedek değişmedi:", s)
	}
	must(t, call(t, e, phone, contract.MethodManagersSet, `{"id":"tel-2","name":"Tablet"}`))
	if s := who(); s != "tel-2:manager tel-3:backup " {
		t.Error("devredince yedek kalmalı:", s)
	}
	must(t, call(t, e, contract.From{ID: "tel-3", Proof: true}, contract.MethodManagersSet, `{"id":"tel-3","name":"Üç"}`))
	if s := who(); s != "tel-3:manager " {
		t.Error("devralınmadı:", s)
	}
	// Yönetici eşleşmeden çıkarsa yedek kalır ve devralabilir.
	must(t, call(t, e, contract.From{ID: "tel-3", Proof: true}, contract.MethodManagersSet, `{"id":"tel-1","name":"Bir","role":"backup"}`))
	must(t, call(t, e, contract.From{Bridge: true}, contract.MethodDevices, `{"paired":[{"id":"tel-1","name":"Bir"}]}`))
	must(t, call(t, e, phone, contract.MethodManagersSet, `{"id":"tel-1","name":"Bir"}`))
	if s := who(); s != "tel-1:manager " {
		t.Error(s)
	}
}

type fakeZones struct{ cur string }

func (z *fakeZones) Current() string { return z.cur }
func (z *fakeZones) At(zone string, t time.Time) (time.Time, bool) {
	h, ok := map[string]int{"TR": 3, "US": -8}[zone]
	return t.In(time.FixedZone(zone, h*3600)), ok
}

const night = `{"id":"u","days":[1,2,3,4,5,6,7],"from":"22:00","to":"07:00","action":"closed"}`

// Cihazın dilimini değiştirmek saat kuralını kaydırmaz; yönetici bir kez uyarılır ve saati
// yeniden koyunca yeni dilim geçerli olur.
func TestZoneIsPinned(t *testing.T) {
	dir, c, z := t.TempDir(), newClock(), &fakeZones{"TR"}
	c.t = time.Date(2026, 1, 5, 19, 30, 0, 0, time.UTC) // TR 22:30
	start := func() (*Engine, *int) {
		t.Helper()
		e, err := Open(Options{Dir: dir, Now: c.now, Zones: z})
		if err != nil {
			t.Fatal(err)
		}
		n := new(int)
		t.Cleanup(e.Subscribe(func(m contract.Message) {
			if string(m.Data) == `{"what":"timezone"}` {
				*n++
			}
		}))
		return e, n
	}
	e, n := start()
	setup(t, e)
	z.cur = "US" // saat kuralı yokken cihazın dilimi izlenir
	e.checkZone()
	z.cur = "TR"
	e.checkZone()
	if *n != 0 || e.zone.Zone != "TR" {
		t.Fatalf("kural yokken: %d uyarı, %+v", *n, e.zone)
	}
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":4,"mode":"list","sites":[],"schedules":[`+night+`]}}`))
	for _, restart := range []bool{false, true} {
		z.cur = "US"
		if restart {
			e, n = start()
		}
		if !e.Blocked("example.com") {
			t.Error("dilim değişince saat kuralı kaydı; yeniden başlama:", restart)
		}
		e.checkZone()
		e.checkZone()
		if want := map[bool]int{false: 1, true: 0}[restart]; *n != want {
			t.Errorf("yeniden başlama %v: %d uyarı", restart, *n)
		}
	}
	status := func() string { return string(must(t, call(t, e, phone, contract.MethodStatus, `{}`)).Result) }
	if !strings.Contains(status(), `"zoneChanged":true`) {
		t.Error(status())
	}
	// Başka bir değişiklik dilimi kabul etmez, saatin değişmesi eder.
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":5,"mode":"list","sites":[{"site":"a.com","action":"block"}],"schedules":[`+night+`]}}`))
	if !e.Blocked("example.com") {
		t.Error("ilgisiz değişiklik yeni dilime geçirdi")
	}
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":6,"mode":"list","sites":[],"schedules":[`+strings.Replace(night, "22:00", "21:00", 1)+`]}}`))
	if e.Blocked("example.com") || strings.Contains(status(), "zoneChanged") {
		t.Error("yeni saat cihazın dilimine geçmedi:", status())
	}
}

// Okunan ama geçersiz dosya motoru durdurmaz; yeni sürümünki yerinde kalır.
func TestInvalidRulesFile(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, fileRules)
	if err := os.WriteFile(p, []byte(`{"seq":3,"mode":"list","sites":[{"site":"a.com","action":"block"},{"site":"a.com","action":"block"}]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	e := open(t, dir, newClock())
	if _, err := os.Stat(p + ".bad"); err != nil || !e.lost {
		t.Error("kenara alınmadı:", err, e.lost)
	}
	if !open(t, dir, newClock()).lost {
		t.Error("yeniden başlayınca kaybolduğu unutuldu")
	}
	setup(t, e)
	if err := os.WriteFile(p, []byte(`{"seq":9,"mode":"list","sites":[],"yeni":1}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := Open(Options{Dir: dir}); err == nil {
		t.Error("yeni sürümün listesi açıldı")
	}
	if b, _ := os.ReadFile(p); !strings.Contains(string(b), "yeni") {
		t.Error("yeni sürümün listesi bozuldu")
	}
}

// Yanıtı kaybolan izin yeniden gelince uzamaz; yeni kimlikli izin yeniden başlar.
func TestRepeatedPassKeepsEnd(t *testing.T) {
	c := newClock()
	e := open(t, t.TempDir(), c)
	setup(t, e)
	put := func(seq, id string) {
		t.Helper()
		must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":`+seq+`,"mode":"list","sites":[{"site":"kapali.com","action":"block"}],"passes":[{"id":"`+id+`","action":"allow","sites":["www.kapali.com"],"minutes":30}]}}`))
	}
	put("4", "p")
	c.t = c.t.Add(25 * time.Minute)
	put("5", "p")
	if e.Blocked("kapali.com") {
		t.Error("izin erken bitti")
	}
	c.t = c.t.Add(5 * time.Minute)
	if !e.Blocked("kapali.com") {
		t.Error("izin uzadı")
	}
	put("6", "p")
	if !e.Blocked("kapali.com") {
		t.Error("biten izin yeniden başladı")
	}
	put("7", "yeni")
	if e.Blocked("kapali.com") {
		t.Error("yeni izin başlamadı")
	}
}

// Bir sitenin çok sayıda alt adı öteki sitelerin kaydını silmez.
func TestLogKeepsOtherSites(t *testing.T) {
	e := open(t, t.TempDir(), newClock())
	setup(t, e)
	must(t, call(t, e, phone, contract.MethodRulesPut, `{"list":{"seq":4,"mode":"closed","sites":[]}}`))
	e.Blocked("a.kapali.com")
	e.Blocked("okul.com.tr")
	for i := range 2 * logMax {
		e.Blocked("x" + strconv.Itoa(i) + ".oteki.com.tr")
	}
	s := string(must(t, call(t, e, phone, contract.MethodLogGet, `{}`)).Result)
	if len(e.log) != logMax || !strings.Contains(s, `"a.kapali.com"`) || !strings.Contains(s, `"okul.com.tr"`) || !strings.Contains(s, `"x999.`) {
		t.Errorf("%d kayıt, ilki %+v", len(e.log), e.log[0])
	}
}
