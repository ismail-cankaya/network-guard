package win

import (
	"net/netip"
	"slices"
	"testing"
)

func TestAdapterDNS(t *testing.T) {
	a := netip.MustParseAddr
	ours := Address.Addr()
	for _, c := range []struct {
		name        string
		cur         []netip.Addr
		saved, dhcp string
		want        []netip.Addr
	}{
		{"olağan", []netip.Addr{a("192.168.1.1"), a("8.8.8.8")}, "", "", []netip.Addr{a("192.168.1.1"), a("8.8.8.8")}},
		{"yer tutucu", []netip.Addr{a("fec0:0:0:ffff::1"), a("127.0.0.1")}, "", "", nil},
		{"bizim, dhcp", []netip.Addr{ours}, "", "192.168.1.1 1.1.1.1", []netip.Addr{a("192.168.1.1"), a("1.1.1.1")}},
		{"bizim, elle", []netip.Addr{ours, a("fd00::1")}, "9.9.9.9,1.1.1.1", "192.168.1.1", []netip.Addr{a("9.9.9.9"), a("1.1.1.1"), a("fd00::1")}},
	} {
		if got := adapterDNS(c.cur, c.saved, c.dhcp); !slices.Equal(got, c.want) {
			t.Errorf("%s: %v, beklenen %v", c.name, got, c.want)
		}
	}
}
