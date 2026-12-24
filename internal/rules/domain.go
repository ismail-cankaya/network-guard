package rules

import (
	"errors"
	"strings"

	"golang.org/x/net/idna"
)

// ErrDomain: yazılan metin bir site adı değil.
var ErrDomain = errors.New("rules: geçersiz site adı")

// Normalize yazılan adresi sade alan adına çevirir: "https://www.Örnek.com/a" → "xn--rnek-4qa.com".
// Baştaki "www." atılır, çünkü kural alt adları da kapsar. Tek parçalı ad ve IP adresi kabul edilmez.
func Normalize(s string) (string, error) {
	s = strings.TrimSpace(s)
	if i := strings.Index(s, "://"); i >= 0 {
		s = s[i+3:]
	}
	if i := strings.IndexAny(s, "/?#"); i >= 0 {
		s = s[:i]
	}
	if i := strings.LastIndexByte(s, '@'); i >= 0 {
		s = s[i+1:]
	}
	if i := strings.IndexByte(s, ':'); i >= 0 {
		s = s[:i]
	}
	s = strings.TrimPrefix(s, "*.")
	s = strings.TrimSuffix(s, ".")
	if !isASCII(s) {
		s = dotted.Replace(s)
		a, err := idna.Lookup.ToASCII(s)
		if err != nil {
			return "", ErrDomain
		}
		s = a
	}
	s = lower(s)
	for { // bitene kadar: sonuç yeniden sadeleştirilince değişmemeli
		t, ok := strings.CutPrefix(s, "www.")
		if !ok || !strings.Contains(t, ".") {
			break
		}
		s = t
	}
	if !validName(s) {
		return "", ErrDomain
	}
	return s, nil
}

// dotted "İ"yi (tek ya da ayrık yazılmış) "i" yapar; yoksa "i" ve ayrı bir nokta olur: başka bir ad.
var dotted = strings.NewReplacer("İ", "i", "I\u0307", "i")

func isASCII(s string) bool {
	for i := 0; i < len(s); i++ {
		if s[i] >= 0x80 {
			return false
		}
	}
	return true
}

// lower yalnız A–Z'yi çevirir; dilin büyük/küçük harf kuralları (I/ı) karışmaz.
func lower(s string) string {
	b := []byte(s)
	for i, c := range b {
		if c >= 'A' && c <= 'Z' {
			b[i] = c + 'a' - 'A'
		}
	}
	return string(b)
}

func validName(s string) bool {
	if len(s) > 253 {
		return false
	}
	labels := strings.Split(s, ".")
	if len(labels) < 2 {
		return false
	}
	for _, l := range labels {
		if l == "" || len(l) > 63 || l[0] == '-' || l[len(l)-1] == '-' {
			return false
		}
		for i := 0; i < len(l); i++ {
			c := l[i]
			if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
				return false
			}
		}
	}
	last := labels[len(labels)-1]
	return strings.Trim(last, "0123456789") != "" // son parça sayıysa IP adresidir
}

// covers: kural rule, sorulan name'i (kendisi ya da alt adı) kapsar.
func covers(rule, name string) bool {
	return name == rule || len(name) > len(rule) && name[len(name)-len(rule)-1] == '.' && strings.HasSuffix(name, rule)
}

func coversAny(rules []string, name string) bool {
	for _, r := range rules {
		if covers(r, name) {
			return true
		}
	}
	return false
}
