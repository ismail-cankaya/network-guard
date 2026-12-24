package core

import (
	"slices"
	"strings"
	"time"
)

const (
	logKeep = 24 * time.Hour
	logMax  = 500
)

// Entry, kapatılan bir sitedir. Yalnız kapatılanlar yazılır; açılan siteler hiçbir yerde tutulmaz.
type Entry struct {
	Site   string    `json:"site"`
	Reason string    `json:"reason"`
	Count  int       `json:"count"`
	At     time.Time `json:"at"` // son deneme
}

// blockLog son 24 saatin kapatılan siteleridir, eskiden yeniye.
type blockLog []Entry

func (l *blockLog) add(site, reason string, now time.Time) {
	e := Entry{Site: site, Reason: reason}
	if i := slices.IndexFunc(*l, func(x Entry) bool { return x.Site == site }); i >= 0 {
		e.Count = (*l)[i].Count
		*l = slices.Delete(*l, i, i+1)
	}
	e.Count++
	e.At = now.UTC().Truncate(time.Second)
	*l = append(*l, e)
	if len(*l) > logMax {
		l.evict()
	}
}

// evict en çok adı olan sitenin en eski kaydını atar: bir sitenin çok sayıda alt adı ötekilerin
// kaydını silmesin.
func (l *blockLog) evict() {
	n, most := map[string]int{}, 0
	for _, e := range *l {
		g := group(e.Site)
		n[g]++
		most = max(most, n[g])
	}
	i := slices.IndexFunc(*l, func(e Entry) bool { return n[group(e.Site)] == most })
	*l = slices.Delete(*l, i, i+1)
}

// wide, altında ayrı sitelerin durduğu ikinci parçalardır (ornek.com.tr).
var wide = []string{"com", "co", "org", "net", "edu", "gov", "gen", "web", "bel", "k12", "ac"}

// group adın ait olduğu sitedir: son iki parça, "com.tr" gibi uzantılarda üç.
func group(name string) string {
	p := strings.Split(name, ".")
	keep := 2
	if len(p) > 2 && len(p[len(p)-1]) == 2 && slices.Contains(wide, p[len(p)-2]) {
		keep = 3
	}
	return strings.Join(p[max(0, len(p)-keep):], ".")
}

// prune süresi dolanları atar; değiştiyse true. Saat geri alındıysa gelecekte kalan da atılır.
func (l *blockLog) prune(now time.Time) bool {
	n := len(*l)
	*l = slices.DeleteFunc(*l, func(e Entry) bool {
		age := now.Sub(e.At)
		return age >= logKeep || age < -logKeep
	})
	return len(*l) != n
}
