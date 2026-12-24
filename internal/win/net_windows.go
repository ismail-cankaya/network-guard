package win

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"slices"
	"strconv"
	"sync"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const (
	settle   = 2 * time.Second  // ağ değişirken gelen bildirimler birleştirilir
	netCache = 30 * time.Second // kart listesinin ömrü

	ifaces4 = `SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\`
)

var (
	dnsapi    = windows.NewLazySystemDLL("dnsapi.dll")
	procFlush = dnsapi.NewProc("DnsFlushResolverCache")
)

// Flush Windows'un DNS önbelleğini boşaltır.
func Flush() {
	if procFlush.Find() == nil {
		_, _, _ = procFlush.Call()
	}
}

// Lookup adı Windows'un çözücüsüyle sorar.
func Lookup(ctx context.Context, name string) {
	_, _ = net.DefaultResolver.LookupHost(ctx, name+".")
}

type adapter struct {
	guid   windows.GUID
	metric uint32
	dns    []netip.Addr
}

// adapters açık olan kartlardır (geri döngü hariç), öncelik sırasıyla.
func adapters() ([]adapter, error) {
	const flags = windows.GAA_FLAG_SKIP_UNICAST | windows.GAA_FLAG_SKIP_ANYCAST |
		windows.GAA_FLAG_SKIP_MULTICAST | windows.GAA_FLAG_SKIP_FRIENDLY_NAME
	size := uint32(16 << 10)
	for range 4 {
		buf := make([]uint64, size/8+1)
		first := (*windows.IpAdapterAddresses)(unsafe.Pointer(&buf[0]))
		err := windows.GetAdaptersAddresses(windows.AF_UNSPEC, flags, 0, first, &size)
		if errors.Is(err, windows.ERROR_BUFFER_OVERFLOW) {
			continue
		}
		if errors.Is(err, windows.ERROR_NO_DATA) {
			return nil, nil
		}
		if err != nil {
			return nil, err
		}
		var out []adapter
		for p := first; p != nil; p = p.Next {
			if p.OperStatus != windows.IfOperStatusUp || p.IfType == windows.IF_TYPE_SOFTWARE_LOOPBACK {
				continue
			}
			guid, err := windows.GUIDFromString(windows.BytePtrToString(p.AdapterName))
			if err != nil {
				continue
			}
			a := adapter{guid: guid, metric: p.Ipv4Metric}
			for d := p.FirstDnsServerAddress; d != nil; d = d.Next {
				if ip, ok := sockAddr(d.Address, p.Ipv6IfIndex); ok {
					a.dns = append(a.dns, ip)
				}
			}
			out = append(out, a)
		}
		slices.SortStableFunc(out, func(a, b adapter) int { return int(a.metric) - int(b.metric) })
		return out, nil
	}
	return nil, windows.ERROR_BUFFER_OVERFLOW
}

func sockAddr(s windows.SocketAddress, zone uint32) (netip.Addr, bool) {
	a, ok := netip.AddrFromSlice(s.IP())
	if !ok {
		return a, false
	}
	a = a.Unmap()
	if a.Is6() && a.IsLinkLocalUnicast() {
		a = a.WithZone(strconv.Itoa(int(zone)))
	}
	return a, true
}

// Net, bilgisayarın olağan DNS sunucularını izler.
type Net struct {
	saved   func(windows.GUID) string // yedek yolun sakladığı eski ayar
	changes chan struct{}
	raw     chan struct{}

	mu   sync.Mutex
	at   time.Time
	list []netip.AddrPort
}

// NewNet ağ bildirimlerini ctx bitene kadar dinler.
func NewNet(ctx context.Context, saved func(windows.GUID) string) *Net {
	n := &Net{saved: saved, changes: make(chan struct{}, 1), raw: make(chan struct{}, 1)}
	cb := windows.NewCallback(func(_, _, _ uintptr) uintptr {
		select {
		case n.raw <- struct{}{}:
		default:
		}
		return 0
	})
	var h1, h2 windows.Handle
	// Kurulamazsa dakikalık denetim yeter.
	_ = windows.NotifyIpInterfaceChange(windows.AF_UNSPEC, cb, nil, false, &h1)
	_ = windows.NotifyUnicastIpAddressChange(windows.AF_UNSPEC, cb, nil, false, &h2)
	go func() {
		defer func() {
			for _, h := range []windows.Handle{h1, h2} {
				if h != 0 {
					_ = windows.CancelMibChangeNotify2(h)
				}
			}
		}()
		for {
			select {
			case <-ctx.Done():
				return
			case <-n.raw:
			}
			n.forget() // sorgular yeni ağın sunucusuna hemen gitsin
			select {
			case <-ctx.Done():
				return
			case <-time.After(settle):
			}
			select {
			case <-n.raw:
			default:
			}
			n.forget()
			select {
			case n.changes <- struct{}{}:
			default:
			}
		}
	}()
	return n
}

// Changes ağ değişip durulunca haber verir.
func (n *Net) Changes() <-chan struct{} { return n.changes }

func (n *Net) forget() { n.mu.Lock(); n.at = time.Time{}; n.mu.Unlock() }

// Online: sorulabilecek bir DNS sunucusu var.
func (n *Net) Online() bool { return len(n.Upstream()) > 0 }

// Upstream olağan DNS sunucularıdır, öncelik sırasıyla.
func (n *Net) Upstream() []netip.AddrPort {
	n.mu.Lock()
	defer n.mu.Unlock()
	if time.Since(n.at) < netCache {
		return n.list
	}
	as, err := adapters()
	if err != nil {
		return n.list
	}
	var list []netip.AddrPort
	for _, a := range as {
		for _, ip := range adapterDNS(a.dns, n.saved(a.guid), regString(ifaces4+a.guid.String(), "DhcpNameServer")) {
			if ap := netip.AddrPortFrom(ip, 53); !slices.Contains(list, ap) {
				list = append(list, ap)
			}
		}
	}
	n.list, n.at = list, time.Now()
	return list
}

func regString(path, name string) string {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, path, registry.QUERY_VALUE)
	if err != nil {
		return ""
	}
	defer k.Close()
	s, _, _ := k.GetStringValue(name)
	return s
}
