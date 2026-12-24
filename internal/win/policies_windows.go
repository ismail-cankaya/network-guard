package win

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"golang.org/x/sys/windows/registry"
)

const (
	filePolicies = "policies.json"
	policyRoot   = `SOFTWARE\Policies\`
)

type browserPolicy struct {
	key, name string
	typ       uint32
	text      string // REG_SZ
	num       uint32 // REG_DWORD
}

// browserPolicies tarayıcıların kendi DNS'ini kapatır: hepsi sistemin DNS'ini kullansın.
var browserPolicies = func() (out []browserPolicy) {
	for _, k := range []string{`Google\Chrome`, `Microsoft\Edge`, `BraveSoftware\Brave`} {
		out = append(out, browserPolicy{key: k, name: "DnsOverHttpsMode", typ: registry.SZ, text: "off"},
			browserPolicy{key: k, name: "BuiltInDnsClientEnabled", typ: registry.DWORD})
	}
	const ff = `Mozilla\Firefox\DNSOverHTTPS`
	return append(out, browserPolicy{key: ff, name: "Enabled", typ: registry.DWORD},
		browserPolicy{key: ff, name: "Locked", typ: registry.DWORD, num: 1})
}()

// oldValue ilkenin bizden önceki değeridir; Type 0: yoktu.
type oldValue struct {
	Type uint32 `json:"type"`
	Text string `json:"text,omitempty"`
	Num  uint64 `json:"num,omitempty"`
}

// Policies tarayıcı ilkelerini yazar ve geri alır. Eski değer, değiştirilmeden önce dosyaya yazılır.
type Policies struct {
	path string
	root string
	old  map[string]oldValue
}

// NewPolicies dir'deki yedeği okur.
func NewPolicies(dir string) *Policies {
	p := &Policies{path: filepath.Join(dir, filePolicies), root: policyRoot, old: map[string]oldValue{}}
	if b, err := os.ReadFile(p.path); err == nil {
		_ = json.Unmarshal(b, &p.old)
	}
	if p.old == nil {
		p.old = map[string]oldValue{}
	}
	return p
}

// Name yolun adıdır.
func (*Policies) Name() string { return "browsers" }

func (b browserPolicy) id() string { return b.key + `\` + b.name }
func (b browserPolicy) ours(v oldValue) bool {
	return v.Type == b.typ && v.Text == b.text && v.Num == uint64(b.num)
}

func (p *Policies) read(b browserPolicy) (oldValue, error) {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, p.root+b.key, registry.QUERY_VALUE)
	if errors.Is(err, registry.ErrNotExist) {
		return oldValue{}, nil
	} else if err != nil {
		return oldValue{}, err
	}
	defer k.Close()
	_, typ, err := k.GetValue(b.name, nil)
	if errors.Is(err, registry.ErrNotExist) {
		return oldValue{}, nil
	} else if err != nil {
		return oldValue{}, err
	}
	v := oldValue{Type: typ}
	switch typ {
	case registry.SZ:
		v.Text, _, err = k.GetStringValue(b.name)
	case registry.DWORD:
		v.Num, _, err = k.GetIntegerValue(b.name)
	default:
		return v, fmt.Errorf("%s: beklenmeyen tür %d", b.id(), typ) // geri konamayacak değere dokunulmaz
	}
	return v, err
}

func (p *Policies) write(b browserPolicy, v oldValue) error {
	k, _, err := registry.CreateKey(registry.LOCAL_MACHINE, p.root+b.key, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	switch v.Type {
	case registry.SZ:
		return k.SetStringValue(b.name, v.Text)
	case registry.DWORD:
		return k.SetDWordValue(b.name, uint32(v.Num))
	}
	if err := k.DeleteValue(b.name); !errors.Is(err, registry.ErrNotExist) {
		return err
	}
	return nil
}

// Apply ilkeleri yazar; her dakika yeniden çağrılabilir. Zaten istenen değerdeyse başkasınındır:
// kaydedilmez, kaldırırken de silinmez.
func (p *Policies) Apply() error {
	var errs error
	var todo []browserPolicy
	add := false
	for _, b := range browserPolicies {
		v, err := p.read(b)
		if err != nil {
			errs = errors.Join(errs, err)
			continue
		}
		if b.ours(v) {
			continue
		}
		if _, ok := p.old[b.id()]; !ok {
			p.old[b.id()], add = v, true
		}
		todo = append(todo, b)
	}
	if add {
		if err := p.save(); err != nil {
			return err // yedek yazılamıyorsa ilkelere dokunulmaz
		}
	}
	for _, b := range todo {
		errs = errors.Join(errs, p.write(b, oldValue{b.typ, b.text, uint64(b.num)}))
	}
	return errs
}

// Clear bizim yazdıklarımızı eski değerine döndürür; sonradan başkasının değiştirdiğine dokunmaz.
func (p *Policies) Clear() error {
	if len(p.old) == 0 {
		return nil
	}
	var errs error
	for _, b := range browserPolicies {
		old, ok := p.old[b.id()]
		if !ok {
			continue
		}
		v, err := p.read(b)
		if err == nil && b.ours(v) {
			err = p.write(b, old)
		}
		if err != nil {
			errs = errors.Join(errs, err)
			continue
		}
		delete(p.old, b.id())
		p.removeEmpty(b.key)
	}
	return errors.Join(errs, p.save())
}

// removeEmpty boş kalan ilke anahtarını siler: tarayıcı "yönetiliyor" demesin.
func (p *Policies) removeEmpty(key string) {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, p.root+key, registry.QUERY_VALUE)
	if err != nil {
		return
	}
	st, err := k.Stat()
	k.Close()
	if err == nil && st.ValueCount == 0 && st.SubKeyCount == 0 {
		_ = registry.DeleteKey(registry.LOCAL_MACHINE, p.root+key)
	}
}

func (p *Policies) save() error {
	if len(p.old) == 0 {
		if err := os.Remove(p.path); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
		return nil
	}
	return saveJSON(p.path, p.old)
}
