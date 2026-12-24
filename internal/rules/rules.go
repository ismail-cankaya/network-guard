// Package rules, bir site adının açık mı kapalı mı olduğuna karar verir. Saf koddur: saat ve
// liste dışarıdan verilir. Kotlin motoru aynı örneklerle (contract/vectors) sınanır.
package rules

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"

	"networkguard/contract"
)

// Kipler.
const (
	ModeFree   = "free"   // hiçbir site kapalı değil
	ModeList   = "list"   // yasaklılar kapalı
	ModeClosed = "closed" // siteler kapalı
)

// ActionBlock, sitenin kapalı olduğudur.
const ActionBlock = "block"

// Sınırlar.
const (
	MaxSites = 2000
	MaxWith  = 50
	maxText  = 100
)

// Site, bir site kuralıdır; alt adları da kapsar.
type Site struct {
	Site   string `json:"site"`
	Action string `json:"action"`
	// Name arayüzde görünen addır ("YouTube"); boş olabilir.
	Name string `json:"name,omitempty"`
	// With, sitenin birlikte kapanan öteki adresleridir (youtu.be, ytimg.com).
	With []string `json:"with,omitempty"`
}

// List, bir cihazın kural listesidir. Seq her değişiklikte artar.
type List struct {
	Seq   int64  `json:"seq"`
	Mode  string `json:"mode"`
	Sites []Site `json:"sites"`
}

// Default, yönetici henüz liste göndermemişken geçerli olandır: her şey açık.
func Default() List { return List{Mode: ModeList, Sites: []Site{}} }

// ErrInvalid: liste kurallara uymuyor.
var ErrInvalid = errors.New("rules: geçersiz liste")

func invalid(format string, a ...any) error {
	return fmt.Errorf("%w: %s", ErrInvalid, fmt.Sprintf(format, a...))
}

// ErrNewer: listede bu motorun bilmediği bir alan var; motor güncellenmeli.
var ErrNewer = errors.New("rules: liste daha yeni bir sürüm için")

// Parse listeyi çözer, adları sadeleştirir ve denetler. Bilinmeyen alan sessizce atılmaz:
// yönetici koyduğunu sandığı bir kuralın çalışmadığını bilmeli.
func Parse(raw []byte) (List, error) {
	var l List
	d := json.NewDecoder(bytes.NewReader(raw))
	d.DisallowUnknownFields()
	if err := d.Decode(&l); err != nil {
		if strings.Contains(err.Error(), "unknown field") {
			return List{}, ErrNewer
		}
		return List{}, invalid("çözülemedi")
	}
	if err := l.normalize(); err != nil {
		return List{}, err
	}
	return l, nil
}

func text(s string) bool { return utf8.ValidString(s) && utf8.RuneCountInString(s) <= maxText }

func (l *List) normalize() error {
	if l.Seq < 0 {
		return invalid("seq")
	}
	switch l.Mode {
	case ModeFree, ModeList, ModeClosed:
	default:
		return invalid("mode")
	}
	var err error
	l.Sites, err = normalizeSites(l.Sites)
	return err
}

func normalizeSites(in []Site) ([]Site, error) {
	if len(in) > MaxSites {
		return nil, invalid("çok fazla site")
	}
	out := make([]Site, 0, len(in))
	seen := map[string]bool{}
	for _, s := range in {
		n, err := Normalize(s.Site)
		if err != nil {
			return nil, invalid("site %.60q", s.Site)
		}
		if seen[n] {
			return nil, invalid("site iki kez: %s", n)
		}
		seen[n] = true
		if s.Action != ActionBlock {
			return nil, invalid("action")
		}
		if !text(s.Name) || len(s.With) > MaxWith {
			return nil, invalid("name ya da with")
		}
		s.Site = n
		if s.With, err = normalizeAll(s.With); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, nil
}

func normalizeAll(in []string) ([]string, error) {
	var out []string
	for _, x := range in {
		n, err := Normalize(x)
		if err != nil {
			return nil, invalid("site %.60q", x)
		}
		out = append(out, n)
	}
	return out, nil
}

// Nedenler.
const (
	ReasonOpen   = ""       // açık
	ReasonSystem = "system" // sistemin zorunlu adresi: açık
	ReasonSite   = "site"   // site kuralı
	ReasonClosed = "closed" // siteler kapalı kipi
)

// Decision, bir sorgunun sonucudur. Rule kararı veren kuralın sitesidir.
type Decision struct {
	Block  bool
	Reason string
	Rule   string
}

// Decide name'in (Normalize edilmiş ya da DNS'ten küçük harfle gelen) kararını verir.
func (l *List) Decide(now time.Time, name string) Decision {
	name = strings.TrimSuffix(lower(name), ".")
	if system(name) {
		return Decision{Reason: ReasonSystem}
	}
	switch l.Mode {
	case ModeFree:
		return Decision{}
	case ModeClosed:
		return Decision{Block: true, Reason: ReasonClosed}
	}
	for _, s := range l.Sites {
		if covers(s.Site, name) || coversAny(s.With, name) {
			return Decision{Block: true, Reason: ReasonSite, Rule: s.Site}
		}
	}
	return Decision{}
}

var essential = mustNames("essential.json")

func mustNames(file string) []string {
	b, err := contract.Data.ReadFile("data/" + file)
	var v struct {
		Names []string `json:"names"`
	}
	if err == nil {
		err = json.Unmarshal(b, &v)
	}
	if err != nil {
		panic(err)
	}
	return v.Names
}

// localSuffixes, yalnız yerel ağda anlamı olan adlardır; internete çıkmazlar.
var localSuffixes = []string{"local", "localhost", "lan", "home.arpa", "internal", "in-addr.arpa", "ip6.arpa"}

// system: hiçbir kipte kapanmayan ad: yerel ağ, saat ve bağlantı denetimi.
func system(name string) bool {
	return !strings.Contains(name, ".") || coversAny(localSuffixes, name) || coversAny(essential, name)
}
