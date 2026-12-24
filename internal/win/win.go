// Package win, motorun Windows'a dokunan bölümüdür: DNS yönlendirme, filtre, yerel kanal, kurma.
package win

import (
	"fmt"
	"net/netip"
	"strings"
)

// Address, yanıtlayıcının adresidir. 127.0.0.1 değil: o adresin kapısını başka programlar kullanır.
var Address = netip.AddrPortFrom(netip.AddrFrom4([4]byte{127, 53, 53, 53}), 53)

// parseServers kayıt defterindeki sunucu listesidir: boşluk, virgül ya da noktalı virgülle ayrılır.
func parseServers(s string) (out []netip.Addr) {
	for f := range strings.FieldsFuncSeq(s, func(r rune) bool { return r == ' ' || r == ',' || r == ';' || r == 0 }) {
		if a, err := netip.ParseAddr(f); err == nil {
			out = append(out, a)
		}
	}
	return out
}

// usable, sorgu yollanabilecek bir sunucudur.
func usable(a netip.Addr) bool {
	a = a.Unmap()
	return a.IsValid() && !a.IsLoopback() && !a.IsUnspecified() && !a.IsMulticast() &&
		!siteLocal.Contains(a) // Windows'un DNS'siz IPv6 kartlarına yazdığı yer tutucular
}

var siteLocal = netip.MustParsePrefix("fec0::/10")

// adapterDNS, bir kartın sorgu yollanacak sunucularıdır. Yedek yolda kartta bizim adresimiz
// yazar; o zaman ayarın eskisi, o da yoksa DHCP'nin verdiği kullanılır.
func adapterDNS(current []netip.Addr, saved, dhcp string) (out []netip.Addr) {
	ours := false
	for _, a := range current {
		if a.Unmap() == Address.Addr() {
			ours = true
		} else if usable(a) {
			out = append(out, a)
		}
	}
	if !ours {
		return out
	}
	old := parseServers(saved)
	if len(old) == 0 {
		old = parseServers(dhcp)
	}
	var v4 []netip.Addr
	for _, a := range old {
		if usable(a) {
			v4 = append(v4, a)
		}
	}
	return append(v4, out...)
}

// ErrNotAdmin: komut yönetici olarak çalıştırılmadı.
var ErrNotAdmin = fmt.Errorf("bu komut yönetici olarak açılmış bir pencerede çalıştırılmalı")
