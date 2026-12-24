// Package core, motorun işletim sistemine bağlı olmayan bölümüdür: kuralları ve yönetici
// listesini saklar, `netguard.*` isteklerini yanıtlar, her sorgunun kararını verir.
package core

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"networkguard/contract"
	"networkguard/internal/rules"
)

const (
	fileRules    = "rules.json"
	fileManagers = "managers.json"
	fileLog      = "blocked.json"
	filePeople   = "people.json"

	// RoleManager, kuralları gönderen cihazdır.
	RoleManager = "manager"
	// RoleBackup kuralları görür ve değiştirir; yöneticinin görevini devralabilir.
	RoleBackup = "backup"

	saveLogEvery = time.Minute
	maxPeople    = 200
)

// Features, motorun bildikleridir; ekran yalnız bunları gösterir.
var Features = []string{"sites", "log", "allowlist", "schedules", "passes", "profiles", "person", "check", "protect", "backup"}

// Manager, kuralları değiştirebilen eşli cihazdır.
type Manager struct {
	ID    string    `json:"id"`
	Name  string    `json:"name"`
	Role  string    `json:"role"`
	Since time.Time `json:"since"`
}

// Person, cihazı kullanabilen kişidir (Windows hesabı ya da çocuk profili).
type Person struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Kid  bool   `json:"kid,omitempty"`
}

// people, köprünün son bildirdikleridir. Dosyada da durur: motor köprüden önce açılınca son kişinin
// kuralları geçerli olsun.
type people struct {
	List    []Person `json:"people"`
	Current []string `json:"current"`
}

// Health, kuralların şu an gerçekten uygulanıp uygulanmadığıdır.
type Health struct {
	Active bool `json:"active"`
	// Problem uygulanamama nedenidir (sabit sözcük); boş: sorun yok.
	Problem string `json:"problem,omitempty"`
}

// Options, motorun ayarlarıdır.
type Options struct {
	Dir      string // motorun kendi klasörü
	Version  string
	Platform string // "windows" ya da "android"
	Now      func() time.Time
	Zones    Zones // nil: Now'ın dilimi
	// RulesChanged yeni liste kaydedilince çağrılır (nil olabilir).
	RulesChanged func()
	Log          *slog.Logger
}

// Engine, motorun durumudur.
type Engine struct {
	o Options
	f files

	mu       sync.Mutex
	list     rules.List
	managers []Manager
	paired   []managerParams // köprünün son bildirdiği eşli cihazlar
	people   people
	log      blockLog
	logDirty bool
	health   Health
	alerted  bool // yöneticiye uygulanamadığı bildirildi
	lost     bool // kural dosyası bozuktu
	zone     zonePin
	// zoneMoved: sistemin dilimi kurallarınkinden farklı.
	zoneMoved bool
	subs      map[int]func(contract.Message)
	subID     int
}

// Open kayıtlı durumu okur.
func Open(o Options) (*Engine, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.Log == nil {
		o.Log = slog.New(slog.DiscardHandler)
	}
	e := &Engine{o: o, f: files{o.Dir}, list: rules.Default(), subs: map[int]func(contract.Message){}}
	if o.RulesChanged == nil {
		e.o.RulesChanged = func() {}
	}
	var raw json.RawMessage
	bad, err := e.f.load(fileRules, &raw)
	if err != nil {
		return nil, err
	}
	if raw != nil {
		l, err := rules.Parse(raw)
		switch {
		case err == nil:
			e.list = l
		case errors.Is(err, rules.ErrNewer):
			return nil, err // yeni sürümün listesi: eski motor onu bozmasın
		default:
			bad = true
			if err := e.f.aside(fileRules); err != nil {
				return nil, err
			}
		}
	}
	if !bad && raw == nil { // önceki açılışta kenara alınmış, yerine yenisi gelmemiş
		_, err := os.Stat(filepath.Join(o.Dir, fileRules+".bad"))
		e.lost = err == nil
	}
	if bad {
		e.lost = true
		o.Log.Error("kural dosyası bozuktu, boş listeyle başlandı")
	}
	if bad, err = e.f.load(fileManagers, &e.managers); err != nil {
		return nil, err
	} else if bad {
		o.Log.Error("yönetici listesi bozuktu; yönetici yeniden seçilmeli")
	}
	if _, err = e.f.load(fileLog, &e.log); err != nil {
		return nil, err
	}
	if _, err = e.f.load(filePeople, &e.people); err != nil {
		return nil, err
	}
	if _, err = e.f.load(fileZone, &e.zone); err != nil {
		return nil, err
	}
	e.log.prune(o.Now())
	e.syncZone(false)
	return e, nil
}

// Run süresi dolan kayıtları siler ve günlüğü dosyaya yazar.
func (e *Engine) Run(ctx context.Context) {
	t := time.NewTicker(saveLogEvery)
	defer t.Stop()
	e.checkZone()
	for {
		select {
		case <-ctx.Done():
			e.tick()
			return
		case <-t.C:
			e.tick()
			e.checkZone()
		}
	}
}

func (e *Engine) tick() {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.log.prune(e.o.Now()) || e.logDirty {
		e.saveLog()
	}
}

// saveLog e.mu altında çağrılır.
func (e *Engine) saveLog() {
	if err := e.f.write(fileLog, append(blockLog{}, e.log...)); err != nil {
		e.o.Log.Warn("kapatılan siteler yazılamadı", "err", err)
		return
	}
	e.logDirty = false
}

// Blocked, sorulan adın kapalı olup olmadığıdır; kapalıysa kaydeder.
func (e *Engine) Blocked(name string) bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	now := e.o.Now()
	d := e.list.Decide(e.wall(), e.people.Current, name)
	if d.Block && d.Reason != rules.ReasonDNS { // tarayıcıların sürekli denemesi site ziyareti değil
		e.log.add(name, d.Reason, now)
		e.logDirty = true
	}
	return d.Block
}

// Log motorun günlüğüdür.
func (e *Engine) Log() *slog.Logger { return e.o.Log }

// Engaged: sorguların denetlenmesi gerekiyor. Hiç liste gelmediyse ve "Serbest"
// kipinde sisteme hiç dokunulmaz.
func (e *Engine) Engaged() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return engaged(e.list)
}

// ProtectBrowsers: tarayıcıların şifreli DNS'i kapatılsın.
func (e *Engine) ProtectBrowsers() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return engaged(e.list) && e.list.Protection().Browsers
}

func engaged(l rules.List) bool { return l.Seq > 0 && l.Mode != rules.ModeFree }

// SetHealth uygulanma durumunu yazar; değiştiyse köprüye bildirir.
func (e *Engine) SetHealth(h Health) {
	e.mu.Lock()
	changed := e.health != h
	e.health = h
	alert := !h.Active && h.Problem != "" && !e.alerted
	e.alerted = !h.Active && (alert || e.alerted)
	e.mu.Unlock()
	if alert { // düzelene kadar bir kez
		e.emit(contract.EventAlert, map[string]string{"what": contract.AlertInactive})
	}
	if changed {
		e.changed()
	}
}

// Subscribe olayları f'e verir; dönen işlev aboneliği bitirir.
func (e *Engine) Subscribe(f func(contract.Message)) (cancel func()) {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.subID++
	id := e.subID
	e.subs[id] = f
	return func() {
		e.mu.Lock()
		defer e.mu.Unlock()
		delete(e.subs, id)
	}
}

func (e *Engine) emit(event string, data any) {
	b, err := json.Marshal(data)
	if err != nil {
		return
	}
	e.mu.Lock()
	var fs []func(contract.Message)
	for _, f := range e.subs {
		fs = append(fs, f)
	}
	e.mu.Unlock()
	for _, f := range fs {
		f(contract.Message{V: contract.Version, Event: event, Data: b})
	}
}

func (e *Engine) changed() { e.emit(contract.EventChanged, struct{}{}) }

func fail(code, msg string) *contract.Error { return &contract.Error{Code: code, Message: msg} }

// Handle tek isteği yanıtlar.
func (e *Engine) Handle(m contract.Message) contract.Message {
	out := contract.Message{V: contract.Version, ID: m.ID}
	res, err := e.dispatch(m)
	if err == nil {
		b, merr := json.Marshal(res)
		if merr == nil {
			out.Result = b
			return out
		}
		err = fail(contract.CodeInternal, "yanıt kodlanamadı")
	}
	var ce *contract.Error
	if !errors.As(err, &ce) {
		e.o.Log.Error("istek yapılamadı", "method", m.Method, "err", err)
		ce = fail(contract.CodeInternal, "istek yapılamadı")
	}
	out.Error = ce
	return out
}

func (e *Engine) dispatch(m contract.Message) (any, error) {
	if m.Method == contract.MethodHello { // sürümler burada karşılaştırılır; zarf sürümüne bakılmaz
		return e.hello(), nil
	}
	if m.V < contract.MinVersion || m.V > contract.Version {
		return nil, fail(contract.CodeUpdate, "sözleşme sürümü uyuşmuyor")
	}
	from := contract.From{}
	if m.From != nil {
		from = *m.From
	}
	if from.ID == contract.AppID && !from.App {
		return nil, fail(contract.CodeForbidden, "bu kimlik Güvenlik ağının kendi uygulamasınındır")
	}
	switch m.Method {
	case contract.MethodDevices:
		return e.devices(from, m.Params)
	case contract.MethodPerson:
		return e.person(from, m.Params)
	case contract.MethodStatus:
		return e.status(from), nil
	case contract.MethodRulesGet, contract.MethodLogGet, contract.MethodLogClear, contract.MethodRulesPut, contract.MethodCheck:
		if err := e.manager(from); err != nil {
			return nil, err
		}
		switch m.Method {
		case contract.MethodRulesGet:
			return e.rulesResult(), nil
		case contract.MethodCheck:
			return e.check(m.Params)
		case contract.MethodRulesPut:
			return e.put(m.Params)
		case contract.MethodLogClear:
			e.mu.Lock()
			defer e.mu.Unlock()
			e.log = nil
			e.saveLog()
			return struct{}{}, nil
		}
		return e.blocked(), nil
	case contract.MethodManagersGet, contract.MethodManagersSet, contract.MethodManagersRemove:
		return e.manage(from, m)
	}
	return nil, fail(contract.CodeUnknown, "bilinmeyen metot")
}

func (e *Engine) hello() any {
	return map[string]any{"contract": contract.Version, "minContract": contract.MinVersion,
		"engine": e.o.Version, "platform": e.o.Platform, "features": Features}
}

func (e *Engine) roleOf(id string) string {
	e.mu.Lock()
	defer e.mu.Unlock()
	if i := slices.IndexFunc(e.managers, func(m Manager) bool { return m.ID == id }); i >= 0 && id != "" {
		return e.managers[i].Role
	}
	return ""
}

func (e *Engine) managed() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return len(e.managers) > 0
}

// HasPeople: köprü cihazın kişilerini bildirmiş.
func (e *Engine) HasPeople() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return len(e.people.List) > 0
}

// manager isteği yapanın kanıtı olan bir yönetici olduğunu denetler.
func (e *Engine) manager(from contract.From) error {
	if from.Local || from.Bridge || e.roleOf(from.ID) == "" {
		return fail(contract.CodeForbidden, "bu cihaz yönetici değil")
	}
	if !from.Proof {
		return fail(contract.CodeProof, "parola ya da parmak izi gerekli")
	}
	return nil
}

func (e *Engine) status(from contract.From) any {
	role := ""
	if !from.Local {
		role = e.roleOf(from.ID)
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	// Yönetici olmayan eşli cihaz kuralların içeriğini de sırasını da görmez.
	res := map[string]any{"engine": e.o.Version, "platform": e.o.Platform, "features": Features,
		"hasManager": len(e.managers) > 0, "health": e.health}
	if role != "" {
		res["role"] = role
		res["seq"] = e.list.Seq
		res["applied"] = e.health.Active
		if e.lost {
			res["rulesLost"] = true
		}
		if e.zoneMoved {
			res["zoneChanged"] = true
		}
	}
	return res
}

// rulesResult rules.get ve rules.put yanıtıdır. applied: liste kaydedildi ve uygulanıyor.
func (e *Engine) rulesResult() any {
	e.mu.Lock()
	defer e.mu.Unlock()
	res := map[string]any{"list": e.list, "applied": e.health.Active, "health": e.health,
		"people": append([]Person{}, e.people.List...)}
	if p := e.list.Active(e.people.Current); p != nil {
		res["profile"] = p.ID
	}
	return res
}

func (e *Engine) put(raw json.RawMessage) (any, error) {
	var p struct {
		List json.RawMessage `json:"list"`
	}
	if json.Unmarshal(raw, &p) != nil || len(p.List) == 0 {
		return nil, fail(contract.CodeInvalid, "list gerekli")
	}
	l, err := rules.Parse(p.List)
	if errors.Is(err, rules.ErrNewer) {
		return nil, fail(contract.CodeUpdate, "bu liste motorun yeni sürümünü istiyor")
	} else if err != nil {
		return nil, fail(contract.CodeInvalid, err.Error())
	}
	e.mu.Lock()
	l.Stamp(e.o.Now(), e.list.Passes)
	if l.Seq <= e.list.Seq {
		cur := e.list.Seq
		e.mu.Unlock()
		return nil, &contract.Error{Code: contract.CodeStale, Message: "daha yeni bir liste uygulanıyor", Data: map[string]any{"seq": cur}}
	}
	if err := e.f.write(fileRules, l); err != nil { // önce dosya: yeniden başlayınca aynı liste
		e.mu.Unlock()
		return nil, err
	}
	if !engaged(e.list) && engaged(l) {
		e.health = Health{} // yönlendirme daha kurulmadı; "uygulandı" denmesin
	}
	newHours := !slices.EqualFunc(l.Schedules, e.list.Schedules, rules.Schedule.Equal)
	e.list, e.lost = l, false
	e.syncZone(newHours) // saati değiştiren yönetici cihazın şimdiki dilimini de kabul eder
	e.mu.Unlock()
	e.o.RulesChanged()
	e.changed()
	return e.rulesResult(), nil
}

// check bir sitenin şu an neden açık ya da kapalı olduğudur. Kayda girmez.
func (e *Engine) check(raw json.RawMessage) (any, error) {
	var p struct {
		Site string `json:"site"`
	}
	if json.Unmarshal(raw, &p) != nil {
		return nil, fail(contract.CodeInvalid, "site gerekli")
	}
	name, err := rules.Normalize(p.Site)
	if err != nil {
		return nil, fail(contract.CodeInvalid, "site adresi geçersiz")
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	d := e.list.Decide(e.wall(), e.people.Current, name)
	return map[string]any{"site": name, "block": d.Block, "reason": d.Reason, "rule": d.Rule}, nil
}

// person, köprünün cihazdaki kişi listesi ve cihazı o an kullananlardır.
func (e *Engine) person(from contract.From, raw json.RawMessage) (any, error) {
	if !from.Bridge {
		return nil, fail(contract.CodeForbidden, "yalnız köprü")
	}
	var p people
	if json.Unmarshal(raw, &p) != nil || p.List == nil || p.Current == nil || len(p.List) > maxPeople {
		return nil, fail(contract.CodeInvalid, "people ve current gerekli")
	}
	e.mu.Lock()
	same := slices.Equal(p.List, e.people.List) && slices.Equal(p.Current, e.people.Current)
	var err error
	if !same {
		if err = e.f.write(filePeople, p); err == nil {
			e.people = p
		}
	}
	e.mu.Unlock()
	if err != nil {
		return nil, err
	}
	if !same {
		e.changed()
	}
	return struct{}{}, nil
}

func (e *Engine) blocked() any {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.log.prune(e.o.Now())
	out := append([]Entry{}, e.log...)
	slices.Reverse(out) // yeniden eskiye
	return map[string]any{"entries": out, "keepHours": int(logKeep / time.Hour)}
}

type managerParams struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

func (p managerParams) valid() bool {
	return p.ID != "" && len(p.ID) <= 64 && utf8.ValidString(p.Name) && len(p.Name) <= 200
}

// manage yönetici listesidir. Cihazın başındaki parolayla seçer ve çıkarır; yönetici görevini
// devreder. Kurallar değişmez.
func (e *Engine) manage(from contract.From, m contract.Message) (any, error) {
	claim := from.App && m.Method == contract.MethodManagersSet && !e.managed()
	if claim {
		if !from.Proof {
			return nil, fail(contract.CodeProof, "parola gerekli")
		}
	} else if !from.Local {
		if err := e.manager(from); err != nil {
			return nil, err
		}
	} else if !from.Proof {
		return nil, fail(contract.CodeProof, "parola gerekli")
	}
	var p struct {
		managerParams
		Role string `json:"role"`
	}
	if m.Method != contract.MethodManagersGet && (json.Unmarshal(m.Params, &p) != nil || !p.valid()) {
		return nil, fail(contract.CodeInvalid, "id ve name gerekli")
	}
	if p.Role == "" {
		p.Role = RoleManager
	}
	if p.Role != RoleManager && p.Role != RoleBackup {
		return nil, fail(contract.CodeInvalid, "role")
	}
	// Kendi uygulaması yönetirken görevi yalnız o bırakır: köprünün parolasını bilmek yetmez (ADR-0023).
	if from.Local && m.Method != contract.MethodManagersGet && e.roleOf(contract.AppID) == RoleManager {
		return nil, fail(contract.CodeForbidden, "kuralları Güvenlik ağı uygulaması yönetiyor; önce oradan bırakılmalı")
	}
	if p.ID == contract.AppID && !from.App {
		return nil, fail(contract.CodeForbidden, "kendi uygulaması buradan seçilemez")
	}
	// Yedek yalnız kendisi için karar verir: görevi devralır ya da yedeklikten çıkar.
	if !from.Local && m.Method != contract.MethodManagersGet && e.roleOf(from.ID) == RoleBackup && p.ID != from.ID {
		return nil, fail(contract.CodeForbidden, "yedek yönetici başkasını seçemez")
	}
	e.mu.Lock()
	next := slices.Clone(e.managers)
	switch m.Method {
	case contract.MethodManagersSet:
		i := slices.IndexFunc(next, func(x Manager) bool { return x.ID == p.ID })
		if i >= 0 && next[i].Role == p.Role {
			break
		}
		if p.Role == RoleBackup && !slices.ContainsFunc(next, func(x Manager) bool { return x.Role == RoleManager && x.ID != p.ID }) {
			e.mu.Unlock()
			return nil, fail(contract.CodeInvalid, "yedekten önce yönetici gerekir")
		}
		// Her görevde tek cihaz vardır; eskisi listeden çıkar.
		next = slices.DeleteFunc(next, func(x Manager) bool { return x.ID == p.ID || x.Role == p.Role })
		next = append(next, Manager{ID: p.ID, Name: p.Name, Role: p.Role, Since: e.o.Now().UTC().Truncate(time.Second)})
		slices.SortFunc(next, func(a, b Manager) int { return strings.Compare(b.Role, a.Role) }) // önce yönetici
	case contract.MethodManagersRemove:
		next = slices.DeleteFunc(next, func(x Manager) bool { return x.ID == p.ID })
	}
	err := e.setManagers(next)
	e.mu.Unlock()
	if err != nil {
		return nil, err
	}
	if m.Method != contract.MethodManagersGet {
		e.changed()
	}
	return e.managersResult(), nil
}

// managersResult yönetici seçilecek eşli cihazları da taşır.
func (e *Engine) managersResult() any {
	e.mu.Lock()
	defer e.mu.Unlock()
	return map[string]any{"managers": append([]Manager{}, e.managers...), "paired": append([]managerParams{}, e.paired...)}
}

// setManagers e.mu altında çağrılır.
func (e *Engine) setManagers(next []Manager) error {
	if slices.Equal(next, e.managers) {
		return nil
	}
	if err := e.f.write(fileManagers, next); err != nil {
		return err
	}
	e.managers = next
	return nil
}

// devices, köprünün eşli cihaz listesidir. Eşleşmesi kaldırılan yönetici listeden çıkar: aynı
// kimlikle sonradan eşleşen başka bir cihaz görevi devralmasın.
func (e *Engine) devices(from contract.From, raw json.RawMessage) (any, error) {
	if !from.Bridge {
		return nil, fail(contract.CodeForbidden, "yalnız köprü")
	}
	var p struct {
		Paired *[]managerParams `json:"paired"`
	}
	if json.Unmarshal(raw, &p) != nil || p.Paired == nil {
		return nil, fail(contract.CodeInvalid, "paired gerekli")
	}
	paired := slices.DeleteFunc(slices.Clone(*p.Paired), func(d managerParams) bool { return d.ID == contract.AppID })
	e.mu.Lock()
	next := slices.DeleteFunc(slices.Clone(e.managers), func(m Manager) bool {
		return m.ID != contract.AppID && !slices.ContainsFunc(paired, func(d managerParams) bool { return d.ID == m.ID })
	})
	for i := range next {
		for _, d := range paired {
			if d.ID == next[i].ID && d.Name != "" && d.valid() {
				next[i].Name = d.Name
			}
		}
	}
	e.paired = paired
	changed := !slices.Equal(next, e.managers)
	err := e.setManagers(next)
	ids := []string{}
	for _, m := range e.managers {
		ids = append(ids, m.ID)
	}
	e.mu.Unlock()
	if err != nil {
		return nil, err
	}
	if changed {
		e.changed()
	}
	// Köprü bildirimleri yalnız yöneticilere yollar.
	return map[string]any{"managers": ids}, nil
}
