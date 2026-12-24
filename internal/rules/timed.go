package rules

import (
	"slices"
	"strconv"
	"time"
)

// Schedule, haftanın belirli saatlerinde geçerli kuraldır.
type Schedule struct {
	ID   string `json:"id"`
	Name string `json:"name,omitempty"`
	// Days 1 pazartesi – 7 pazar. To, From'dan küçükse ertesi gün biter; eşitse tam gündür.
	Days []int  `json:"days"`
	From string `json:"from"`
	To   string `json:"to"`
	// Action: closed (bütün siteler), block ya da allow (yalnız Sites).
	Action string   `json:"action"`
	Sites  []string `json:"sites,omitempty"`
	// Profile boşsa herkes için.
	Profile string `json:"profile,omitempty"`
}

// Pass, süreli izin ya da yasaktır. Yönetici süreyi dakikayla verir (Minutes); başlangıç ve bitişi
// motor kendi saatiyle yazar, çünkü iki cihazın saati farklı olabilir.
type Pass struct {
	ID     string `json:"id"`
	Action string `json:"action"`
	// Sites boşsa bütün siteler.
	Sites   []string   `json:"sites,omitempty"`
	Profile string     `json:"profile,omitempty"`
	Minutes int        `json:"minutes,omitempty"`
	From    *time.Time `json:"from,omitempty"`
	Until   *time.Time `json:"until,omitempty"`
}

// Profile, bir kişinin kurallarıdır.
type Profile struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	// Link, cihazdaki kişidir ("account:…" ya da "kid:…"); boşsa profil hiçbir zaman seçilmez.
	Link string `json:"link,omitempty"`
	// Mode boşsa cihazın kipi.
	Mode  string `json:"mode,omitempty"`
	Sites []Site `json:"sites,omitempty"`
}

// Equal iki kural aynı mı.
func (s Schedule) Equal(o Schedule) bool {
	return s.ID == o.ID && s.Name == o.Name && slices.Equal(s.Days, o.Days) && s.From == o.From && s.To == o.To &&
		s.Action == o.Action && slices.Equal(s.Sites, o.Sites) && s.Profile == o.Profile
}

func validID(s string) bool { return s != "" && len(s) <= 64 && text(s) }

func (l *List) normalizeTimed() error {
	if len(l.Schedules) > MaxSchedules || len(l.Passes) > MaxPasses || len(l.Profiles) > MaxProfiles {
		return invalid("çok fazla kural")
	}
	profiles, links := map[string]bool{"": true}, map[string]bool{}
	for i := range l.Profiles {
		p := &l.Profiles[i]
		if !validID(p.ID) || profiles[p.ID] || p.Name == "" || !text(p.Name) || !text(p.Link) {
			return invalid("profil")
		}
		profiles[p.ID] = true
		if p.Link != "" && links[p.Link] {
			return invalid("bir kişi iki profilde")
		}
		links[p.Link] = true
		if !slices.Contains([]string{"", ModeFree, ModeList, ModeAllowlist, ModeClosed}, p.Mode) {
			return invalid("mode")
		}
		var err error
		if p.Sites, err = normalizeSites(p.Sites); err != nil {
			return err
		}
	}
	seen := map[string]bool{}
	for i := range l.Schedules {
		s := &l.Schedules[i]
		if !validID(s.ID) || seen[s.ID] || !text(s.Name) || !profiles[s.Profile] {
			return invalid("saat kuralı")
		}
		seen[s.ID] = true
		if minutes(s.From) < 0 || minutes(s.To) < 0 {
			return invalid("saat")
		}
		if len(s.Days) == 0 || slices.ContainsFunc(s.Days, func(d int) bool { return d < 1 || d > 7 }) {
			return invalid("days")
		}
		slices.Sort(s.Days)
		s.Days = slices.Compact(s.Days)
		if s.Action != ActionClosed && s.Action != ActionBlock && s.Action != ActionAllow {
			return invalid("action")
		}
		if err := timedSites(&s.Sites, s.Action != ActionClosed); err != nil {
			return err
		}
	}
	seen = map[string]bool{}
	for i := range l.Passes {
		p := &l.Passes[i]
		if !validID(p.ID) || seen[p.ID] || !profiles[p.Profile] || p.Action != ActionBlock && p.Action != ActionAllow {
			return invalid("süreli kural")
		}
		seen[p.ID] = true
		stamped := p.From != nil && p.Until != nil
		if p.Minutes < 0 || p.Minutes > int(MaxPass/time.Minute) || (p.Minutes > 0) == stamped || (p.From == nil) != (p.Until == nil) {
			return invalid("süre")
		}
		if stamped && (!p.Until.After(*p.From) || p.Until.Sub(*p.From) > MaxPass) {
			return invalid("süre")
		}
		if len(p.Sites) > 0 {
			if err := timedSites(&p.Sites, true); err != nil {
				return err
			}
		}
	}
	return nil
}

// timedSites siteleri sadeleştirir; need değilse liste boş olmalıdır.
func timedSites(sites *[]string, need bool) error {
	if need == (len(*sites) == 0) || len(*sites) > MaxSites {
		return invalid("sites")
	}
	var err error
	*sites, err = normalizeAll(*sites)
	return err
}

// minutes "HH:MM"'nin günün kaçıncı dakikası olduğudur; geçersizse -1.
func minutes(s string) int {
	if len(s) != 5 || s[2] != ':' {
		return -1
	}
	h, err1 := strconv.ParseUint(s[:2], 10, 8)
	m, err2 := strconv.ParseUint(s[3:], 10, 8)
	if err1 != nil || err2 != nil || h > 23 || m > 59 {
		return -1
	}
	return int(h*60 + m)
}

// on: now (cihazın yerel saati) kuralın içinde. Günler başlangıcın günüdür.
func (s *Schedule) on(now time.Time) bool {
	from, to, at := minutes(s.From), minutes(s.To), now.Hour()*60+now.Minute()
	today := int(now.Weekday()+6)%7 + 1
	yesterday := (today+5)%7 + 1
	if from < to {
		return at >= from && at < to && slices.Contains(s.Days, today)
	}
	return at >= from && slices.Contains(s.Days, today) || at < to && slices.Contains(s.Days, yesterday)
}

// again: p, old'un yeniden gelmişidir (yanıt yolda kaybolmuş).
func (p *Pass) again(old Pass) bool {
	return p.ID == old.ID && p.Action == old.Action && p.Profile == old.Profile && slices.Equal(p.Sites, old.Sites) &&
		old.Until != nil && old.Until.Sub(*old.From) == time.Duration(p.Minutes)*time.Minute
}

// Stamp dakikayla gelen süreli kurallara başlangıç ve bitiş yazar, süresi dolanları atar. old'da
// zaten başlamış olan yeniden başlamaz.
func (l *List) Stamp(now time.Time, old []Pass) {
	now = now.UTC().Truncate(time.Second)
	for i := range l.Passes {
		if p := &l.Passes[i]; p.Minutes > 0 {
			if i := slices.IndexFunc(old, p.again); i >= 0 {
				p.From, p.Until, p.Minutes = old[i].From, old[i].Until, 0
				continue
			}
			until := now.Add(time.Duration(p.Minutes) * time.Minute)
			p.From, p.Until, p.Minutes = &now, &until, 0
		}
	}
	l.Passes = slices.DeleteFunc(l.Passes, func(p Pass) bool { return !now.Before(*p.Until) })
}

// on: süreli kural geçerli. Saat başlangıçtan önceye alınmışsa izin biter, yasak sürer: saati geri
// almak süre kazandırmasın.
func (p *Pass) on(now time.Time) bool {
	if p.From == nil || !now.Before(*p.Until) {
		return false
	}
	return p.Action == ActionBlock || !now.Before(p.From.Add(-time.Minute))
}

func (l *List) pass(now time.Time, profile, name string) (Decision, bool) {
	for _, action := range []string{ActionBlock, ActionAllow} {
		for i := range l.Passes {
			p := &l.Passes[i]
			if p.Action == action && (p.Profile == "" || p.Profile == profile) && (len(p.Sites) == 0 || coversAny(p.Sites, name)) && p.on(now) {
				return Decision{Block: action == ActionBlock, Reason: ReasonPass, Rule: p.ID}, true
			}
		}
	}
	return Decision{}, false
}

// Active, people'dan birine bağlı profildir; yoksa nil. Önce gelen kişi önce bakılır.
func (l *List) Active(people []string) *Profile {
	for _, id := range people {
		if i := slices.IndexFunc(l.Profiles, func(p Profile) bool { return p.Link == id && id != "" }); i >= 0 {
			return &l.Profiles[i]
		}
	}
	return nil
}
