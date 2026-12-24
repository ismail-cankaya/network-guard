package win

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"sync"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const fileAdapters = "adapters.json"

var procSetIfDNS = windows.NewLazySystemDLL("iphlpapi.dll").NewProc("SetInterfaceDnsSettings")

// Adapters yedek yoldur: açık ağ kartlarının DNS ayarını yanıtlayıcıya çevirir. Eski ayar,
// değiştirilmeden önce dosyaya yazılır; hizmet kapalıyken de geri konabilir.
type Adapters struct {
	path string
	mu   sync.Mutex
	old  map[string]string // kart → elle yazılmış sunucular; boş: DHCP
}

// NewAdapters dir'deki yedeği okur.
func NewAdapters(dir string) *Adapters {
	a := &Adapters{path: filepath.Join(dir, fileAdapters)}
	if b, err := os.ReadFile(a.path); err == nil {
		_ = json.Unmarshal(b, &a.old)
	}
	if a.old == nil {
		a.old = map[string]string{}
	}
	return a
}

// Name yolun adıdır.
func (*Adapters) Name() string { return "adapter" }

// Saved kartın değiştirilmeden önceki ayarıdır.
func (a *Adapters) Saved(g windows.GUID) string {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.old[g.String()]
}

// Renew sonradan açılan kartları da çevirir.
func (a *Adapters) Renew() error { return a.Apply() }

// Apply açık kartları çevirir; çevrilmiş olana dokunmaz.
func (a *Adapters) Apply() error {
	list, err := adapters()
	if err != nil {
		return err
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	var todo []windows.GUID
	for _, x := range list {
		if len(x.dns) == 0 || slices.Contains(x.dns, Address.Addr()) {
			continue
		}
		a.old[x.guid.String()] = regString(ifaces4+x.guid.String(), "NameServer")
		todo = append(todo, x.guid)
	}
	if len(todo) == 0 {
		return nil
	}
	if err := a.save(); err != nil {
		return err // yedek yazılamıyorsa ayara dokunulmaz
	}
	for _, g := range todo {
		err = errors.Join(err, setAdapterDNS(g, Address.Addr().String()))
	}
	return err
}

// Clear eski ayarları geri koyar.
func (a *Adapters) Clear() error {
	a.mu.Lock()
	defer a.mu.Unlock()
	if len(a.old) == 0 {
		return nil
	}
	var err error
	for id, old := range a.old {
		g, e := windows.GUIDFromString(id)
		if e == nil && setAdapterDNS(g, old) != nil {
			e = setOffline(id, old) // kart takılı değil
		}
		if e != nil {
			err = errors.Join(err, e)
			continue
		}
		delete(a.old, id)
	}
	return errors.Join(err, a.save())
}

func (a *Adapters) save() error {
	if len(a.old) == 0 {
		if err := os.Remove(a.path); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
		return nil
	}
	return saveJSON(a.path, a.old)
}

func saveJSON(path string, v any) error {
	b, err := json.Marshal(v)
	if err != nil {
		return err
	}
	tmp := path + ".new"
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// setOffline takılı olmayan kartın ayarını kayıt defterinden düzeltir: geri takılınca bizim adresimizle
// gelmesin.
func setOffline(id, servers string) error {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, ifaces4+id, registry.SET_VALUE|registry.QUERY_VALUE)
	if errors.Is(err, registry.ErrNotExist) {
		return nil
	} else if err != nil {
		return err
	}
	defer k.Close()
	if cur, _, _ := k.GetStringValue("NameServer"); cur != Address.Addr().String() {
		return nil
	}
	return k.SetStringValue("NameServer", servers)
}

// dnsInterfaceSettings, DNS_INTERFACE_SETTINGS'tir (sürüm 1).
type dnsInterfaceSettings struct {
	version             uint32
	flags               uint64
	domain              *uint16
	nameServer          *uint16
	searchList          *uint16
	registrationEnabled uint32
	registerAdapterName uint32
	enableLLMNR         uint32
	queryAdapterName    uint32
	profileNameServer   *uint16
}

// setAdapterDNS kartın IPv4 DNS sunucularını yazar; boş: DHCP'den alınsın.
func setAdapterDNS(g windows.GUID, servers string) error {
	if err := procSetIfDNS.Find(); err != nil {
		return err // Windows 10 2004'ten eski
	}
	p, err := windows.UTF16PtrFromString(servers)
	if err != nil {
		return err
	}
	s := dnsInterfaceSettings{version: 1, flags: 2 /* NAMESERVER */, nameServer: p}
	var r uintptr
	if runtime.GOARCH == "arm64" { // GUID değer olarak: iki yazmaç
		w := (*[2]uintptr)(unsafe.Pointer(&g))
		r, _, _ = procSetIfDNS.Call(w[0], w[1], uintptr(unsafe.Pointer(&s)))
	} else { // x64 çağrı kuralı 16 baytlık değeri adresle geçirir
		r, _, _ = procSetIfDNS.Call(uintptr(unsafe.Pointer(&g)), uintptr(unsafe.Pointer(&s)))
	}
	if r != 0 {
		return windows.Errno(r)
	}
	return nil
}
