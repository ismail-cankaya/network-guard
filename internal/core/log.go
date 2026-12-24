package core

import (
	"slices"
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
		*l = slices.Delete(*l, 0, len(*l)-logMax)
	}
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
