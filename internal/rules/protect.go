package rules

import (
	"encoding/json"
	"net/netip"

	"networkguard/contract"
)

// Protect, kuralları aşmaya karşı seçilebilen önlemlerdir (ADR-0017).
type Protect struct {
	// Browsers: tarayıcıların şifreli DNS'i ilkeyle kapatılır (yalnız Windows).
	Browsers bool `json:"browsers"`
	// VPN: bilinen VPN sağlayıcıları ve vekil siteleri kapalıdır.
	VPN bool `json:"vpn"`
}

// Protection seçilmemişse varsayılandır.
func (l *List) Protection() Protect {
	if l.Protect == nil {
		return Protect{Browsers: true}
	}
	return *l.Protect
}

var protect = func() (v struct {
	DNS       []string     `json:"dns"`
	Addresses []netip.Addr `json:"addresses"`
	VPN       []string     `json:"vpn"`
}) {
	b, err := contract.Data.ReadFile("data/protect.json")
	if err == nil {
		err = json.Unmarshal(b, &v)
	}
	if err != nil {
		panic(err)
	}
	return v
}()

// SecureDNS, bilinen şifreli DNS sunucularının adresleridir.
func SecureDNS() []netip.Addr { return protect.Addresses }
