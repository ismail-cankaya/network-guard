package win

import (
	"io"
	"net/netip"
	"os"
	"slices"

	"github.com/tailscale/wf"
	"golang.org/x/sys/windows"

	"networkguard/internal/rules"
)

// OpenFilter, bilgisayardaki programların dışarıya doğrudan DNS sormasını kapatır (53 ve şifreli
// 853) ve bilinen şifreli DNS sunucularına 443'ten bağlanmasını. Kuralların tamamı oturuma bağlıdır: Close'da ya da süreç ölünce Windows kendisi kaldırır.
func OpenFilter() (io.Closer, error) {
	exe, err := os.Executable()
	if err != nil {
		return nil, err
	}
	app, err := wf.AppID(exe)
	if err != nil {
		return nil, err
	}
	s, err := wf.New(&wf.Options{Name: "Network Guard", Description: "Güvenlik ağı", Dynamic: true})
	if err != nil {
		return nil, err
	}
	if err := addRules(s, app); err != nil {
		s.Close()
		return nil, err
	}
	return s, nil
}

func addRules(s *wf.Session, app string) error {
	id := func() windows.GUID { g, _ := windows.GenerateGUID(); return g }
	provider, sub := wf.ProviderID(id()), wf.SublayerID(id())
	if err := s.AddProvider(&wf.Provider{ID: provider, Name: "Network Guard"}); err != nil {
		return err
	}
	if err := s.AddSublayer(&wf.Sublayer{ID: sub, Name: "Network Guard DNS", Provider: provider, Weight: 0xffff}); err != nil {
		return err
	}
	add := func(layer wf.LayerID, name string, weight uint64, act wf.Action, m ...*wf.Match) error {
		return s.AddRule(&wf.Rule{ID: wf.RuleID(id()), Name: "Network Guard: " + name, Layer: layer, Sublayer: sub,
			Provider: provider, Weight: weight, Action: act, Conditions: m})
	}
	eq := func(f wf.FieldID, v any) *wf.Match { return &wf.Match{Field: f, Op: wf.MatchTypeEqual, Value: v} }
	foreign := foreignServers()
	for _, l := range []struct {
		id wf.LayerID
		v4 bool
	}{{wf.LayerALEAuthConnectV4, true}, {wf.LayerALEAuthConnectV6, false}} {
		if err := add(l.id, "motor", 10, wf.ActionPermit, eq(wf.FieldALEAppID, app)); err != nil {
			return err
		}
		if err := add(l.id, "bilgisayarın içi", 10, wf.ActionPermit,
			&wf.Match{Field: wf.FieldFlags, Op: wf.MatchTypeFlagsAllSet, Value: wf.ConditionFlagIsLoopback}); err != nil {
			return err
		}
		for _, a := range foreign {
			if a = a.WithZone(""); a.Is4() == l.v4 {
				if err := add(l.id, "başka programın DNS'i", 10, wf.ActionPermit, eq(wf.FieldIPRemoteAddress, netip.Addr(a))); err != nil {
					return err
				}
			}
		}
		for _, a := range rules.SecureDNS() {
			if a.Is4() == l.v4 && !slices.Contains(foreign, a) {
				if err := add(l.id, "şifreli DNS", 1, wf.ActionBlock,
					eq(wf.FieldIPRemoteAddress, a), eq(wf.FieldIPRemotePort, uint16(443))); err != nil {
					return err
				}
			}
		}
		for _, port := range []uint16{53, 853} {
			for _, proto := range []wf.IPProto{wf.IPProtoUDP, wf.IPProtoTCP} {
				if err := add(l.id, "doğrudan DNS", 1, wf.ActionBlock,
					eq(wf.FieldIPProtocol, proto), eq(wf.FieldIPRemotePort, port)); err != nil {
					return err
				}
			}
		}
	}
	return nil
}
