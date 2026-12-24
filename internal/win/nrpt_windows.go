package win

import (
	"errors"
	"fmt"
	"net/netip"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
	"golang.org/x/sys/windows/svc"
	"golang.org/x/sys/windows/svc/mgr"
)

const (
	nrptLocal  = `SYSTEM\CurrentControlSet\Services\Dnscache\Parameters\DnsPolicyConfig`
	nrptPolicy = `SOFTWARE\Policies\Microsoft\Windows NT\DNSClient\DnsPolicyConfig`
	// nrptKey bizim kuralımızın değişmeyen kimliğidir: hizmet kapalıyken de bulunup silinir.
	nrptKey = `{6E1B3C52-0C7B-4A0E-9B0B-5B3F0F6D53D5}`

	regVolatile = 1 // REG_OPTION_VOLATILE
)

var procRegCreateKeyEx = windows.NewLazySystemDLL("advapi32.dll").NewProc("RegCreateKeyExW")

// NRPT, Windows'un ad çözme ilkesi tablosuna "bütün adlar bize" kuralını yazar. Anahtar geçicidir:
// bilgisayar yeniden başlayınca hizmet çalışmasa bile kalkmış olur.
type NRPT struct{}

// Name yolun adıdır.
func (NRPT) Name() string { return "nrpt" }

// Apply kuralı yazar.
func (NRPT) Apply() error {
	// Grup ilkesinde kural varsa Windows yereldekilere bakmaz.
	if len(subKeys(nrptPolicy)) > 0 {
		return errors.New("grup ilkesinde ad çözme kuralları var")
	}
	parent, _, err := registry.CreateKey(registry.LOCAL_MACHINE, nrptLocal, registry.CREATE_SUB_KEY)
	if err != nil {
		return err
	}
	defer parent.Close()
	k, err := createVolatile(parent, nrptKey)
	if err != nil {
		return err
	}
	defer k.Close()
	err = errors.Join(
		k.SetDWordValue("Version", 2),
		k.SetStringsValue("Name", []string{"."}),
		k.SetStringValue("GenericDNSServers", Address.Addr().String()),
		k.SetStringValue("IPSECCARestriction", ""),
		k.SetDWordValue("ConfigOptions", 8), // yalnız GenericDNSServers geçerli
	)
	notifyDNSClient()
	return err
}

// Clear kuralı siler.
func (NRPT) Clear() error {
	err := registry.DeleteKey(registry.LOCAL_MACHINE, nrptLocal+`\`+nrptKey)
	if errors.Is(err, registry.ErrNotExist) {
		return nil
	}
	notifyDNSClient()
	return err
}

// Applied: kural yazılı.
func (NRPT) Applied() bool {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, nrptLocal+`\`+nrptKey, registry.QUERY_VALUE)
	if err != nil {
		return false
	}
	k.Close()
	return true
}

// foreignServers başka programların (Tailscale gibi) kendi adları için yazdığı sunuculardır;
// filtre bunlara dokunmaz.
func foreignServers() (out []netip.Addr) {
	for _, root := range []string{nrptLocal, nrptPolicy} {
		for _, k := range subKeys(root) {
			if strings.EqualFold(k, nrptKey) {
				continue
			}
			for _, a := range parseServers(regString(root+`\`+k, "GenericDNSServers")) {
				if usable(a) {
					out = append(out, a)
				}
			}
		}
	}
	return out
}

func subKeys(path string) []string {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, path, registry.ENUMERATE_SUB_KEYS)
	if err != nil {
		return nil
	}
	defer k.Close()
	names, _ := k.ReadSubKeyNames(-1)
	return names
}

func createVolatile(parent registry.Key, name string) (registry.Key, error) {
	p, err := windows.UTF16PtrFromString(name)
	if err != nil {
		return 0, err
	}
	var h windows.Handle
	r, _, _ := procRegCreateKeyEx.Call(uintptr(parent), uintptr(unsafe.Pointer(p)), 0, 0, regVolatile,
		registry.SET_VALUE|registry.QUERY_VALUE, 0, uintptr(unsafe.Pointer(&h)), 0)
	if r != 0 {
		return 0, fmt.Errorf("kural anahtarı: %w", windows.Errno(r))
	}
	return registry.Key(h), nil
}

// notifyDNSClient DNS istemcisine ayarın değiştiğini söyler. İzin verilmezse kendisi fark eder.
func notifyDNSClient() {
	m, err := windows.OpenSCManager(nil, nil, windows.SC_MANAGER_CONNECT)
	if err != nil {
		return
	}
	defer windows.CloseServiceHandle(m)
	h, err := windows.OpenService(m, windows.StringToUTF16Ptr("Dnscache"), windows.SERVICE_PAUSE_CONTINUE)
	if err != nil {
		return
	}
	s := &mgr.Service{Name: "Dnscache", Handle: h}
	defer s.Close()
	_, _ = s.Control(svc.ParamChange)
}
