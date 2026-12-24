// Package dns, bilgisayarın içindeki küçük DNS yanıtlayıcıdır: kapalı siteye "yok" der, ötekini
// olağan DNS sunucusuna iletir. İletinin yalnız soru bölümünü okur, yanıtı olduğu gibi geçirir.
package dns

import (
	"encoding/binary"
	"errors"
	"strings"
)

// Yanıt kodları.
const (
	RcodeFormat   = 1
	RcodeFailure  = 2
	RcodeNXDomain = 3
	RcodeNotImpl  = 4
)

const headerLen = 12

// Question, iletideki tek sorudur.
type Question struct {
	Name string // küçük harf, sonda nokta yok; kök için ""
	Type uint16
	end  int // sorunun bittiği yer
}

var errMessage = errors.New("dns: ileti çözülemedi")

// ParseQuestion sorguyu çözer.
func ParseQuestion(m []byte) (Question, error) {
	var q Question
	if len(m) < headerLen || binary.BigEndian.Uint16(m[4:]) != 1 {
		return q, errMessage
	}
	var sb strings.Builder
	i := headerLen
	for {
		if i >= len(m) {
			return q, errMessage
		}
		n := int(m[i])
		i++
		if n == 0 {
			break
		}
		if n > 63 || i+n > len(m) || sb.Len()+n+1 > 254 { // soruda sıkıştırma olmaz
			return q, errMessage
		}
		if sb.Len() > 0 {
			sb.WriteByte('.')
		}
		for _, c := range m[i : i+n] {
			if c >= 'A' && c <= 'Z' {
				c += 'a' - 'A'
			}
			if c == '.' { // etiketin içindeki nokta, adı başka bir ada benzetirdi
				return q, errMessage
			}
			sb.WriteByte(c)
		}
		i += n
	}
	if i+4 > len(m) {
		return q, errMessage
	}
	q.Name, q.Type, q.end = sb.String(), binary.BigEndian.Uint16(m[i:]), i+4
	return q, nil
}

func isQuery(m []byte) bool { return len(m) >= headerLen && m[2]&0x80 == 0 }
func opcode(m []byte) byte  { return m[2] >> 3 & 0xf }

// Reply sorguya kayıtsız, rcode'lu yanıttır; soru çözülemezse yalnız başlık döner.
func Reply(query []byte, rcode byte) []byte {
	if len(query) < headerLen {
		return nil
	}
	end := headerLen
	q, err := ParseQuestion(query)
	if err == nil {
		end = q.end
	}
	r := append([]byte(nil), query[:end]...)
	r[2] = 0x80 | query[2]&0x79 // QR, sorunun opcode'u ve RD'si
	r[3] = 0x80 | rcode         // RA
	clear(r[4:headerLen])
	if err == nil {
		r[5] = 1
	}
	return r
}

// Answers: r, q sorgusunun yanıtıdır (kimlik ve soru aynı).
func answers(r, q []byte) bool {
	if len(r) < headerLen || r[2]&0x80 == 0 || r[0] != q[0] || r[1] != q[1] {
		return false
	}
	a, err := ParseQuestion(r)
	if err != nil {
		// Bazı sunucular hata yanıtında soruyu boş bırakır.
		return binary.BigEndian.Uint16(r[4:]) == 0 && r[3]&0xf != 0
	}
	b, err := ParseQuestion(q)
	return err == nil && a.Name == b.Name && a.Type == b.Type
}
