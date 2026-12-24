package win

import (
	"bufio"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"

	"networkguard/contract"
	"networkguard/internal/core"
)

// Bu testler kayıt defterine ve hizmetlere yazar; kişinin bilgisayarında kendiliğinden çalışmaz.
func needSandbox(t *testing.T) {
	if os.Getenv("NETGUARD_SANDBOX") == "" {
		t.Skip("NETGUARD_SANDBOX yok")
	}
}

func TestNRPT(t *testing.T) {
	needSandbox(t)
	n := NRPT{}
	if err := n.Clear(); err != nil {
		t.Fatal("yokken:", err)
	}
	other := nrptLocal + `\{11111111-0000-0000-0000-000000000000}`
	k, _, err := registry.CreateKey(registry.LOCAL_MACHINE, other, registry.ALL_ACCESS)
	if err != nil {
		t.Fatal(err)
	}
	_ = k.SetStringValue("GenericDNSServers", "100.100.100.100; fd7a::53")
	k.Close()
	defer registry.DeleteKey(registry.LOCAL_MACHINE, other)
	for range 2 {
		if err := n.Apply(); err != nil {
			t.Fatal(err)
		}
	}
	if !n.Applied() || regString(nrptLocal+`\`+nrptKey, "GenericDNSServers") != "127.53.53.53" {
		t.Error("kural yazılmadı")
	}
	if s := foreignServers(); len(s) != 2 {
		t.Errorf("başka programın sunucuları: %v", s)
	}
	if err := n.Clear(); err != nil || n.Applied() {
		t.Error("silinmedi", err)
	}
	if len(subKeys(nrptLocal)) != 1 {
		t.Error("başka programın kuralına dokunuldu")
	}
}

func TestAdaptersOfflineRestore(t *testing.T) {
	needSandbox(t)
	id := "{22222222-0000-0000-0000-000000000000}"
	k, _, err := registry.CreateKey(registry.LOCAL_MACHINE, ifaces4+id, registry.ALL_ACCESS)
	if err != nil {
		t.Fatal(err)
	}
	defer registry.DeleteKey(registry.LOCAL_MACHINE, ifaces4+id)
	defer k.Close()
	_ = k.SetStringValue("NameServer", Address.Addr().String())
	dir := t.TempDir()
	b, _ := json.Marshal(map[string]string{id: "9.9.9.9", "{33333333-0000-0000-0000-000000000000}": ""})
	if err := os.WriteFile(filepath.Join(dir, fileAdapters), b, 0o600); err != nil {
		t.Fatal(err)
	}
	a := NewAdapters(dir)
	g, _ := windows.GUIDFromString(id)
	if a.Saved(g) != "9.9.9.9" {
		t.Error("yedek okunmadı")
	}
	if err := a.Clear(); err != nil {
		t.Fatal(err)
	}
	if s, _, _ := k.GetStringValue("NameServer"); s != "9.9.9.9" {
		t.Errorf("geri konmadı: %q", s)
	}
	if _, err := os.Stat(filepath.Join(dir, fileAdapters)); !os.IsNotExist(err) {
		t.Error("yedek silinmedi")
	}
}

func TestPipe(t *testing.T) {
	needSandbox(t)
	e, err := core.Open(core.Options{Dir: t.TempDir(), Version: "0.2.0", Platform: "windows"})
	if err != nil {
		t.Fatal(err)
	}
	go ServePipe(t.Context(), EnginePipe(e))
	for range 2 { // ikinci bağlantı da kabul edilir
		n, _ := windows.UTF16PtrFromString(contract.Pipe)
		var h windows.Handle
		for range 50 {
			if h, err = windows.CreateFile(n, windows.GENERIC_READ|windows.GENERIC_WRITE, 0, nil, windows.OPEN_EXISTING, windows.FILE_FLAG_OVERLAPPED, 0); err == nil {
				break
			}
			time.Sleep(20 * time.Millisecond)
		}
		if err != nil {
			t.Fatal(err)
		}
		c := os.NewFile(uintptr(h), "istemci")
		defer c.Close()
		if _, err := c.Write([]byte(`{"v":1,"id":1,"method":"netguard.hello"}` + "\n")); err != nil {
			t.Fatal(err)
		}
		line, err := bufio.NewReader(c).ReadString('\n')
		t.Log(line, err)
		var m contract.Message
		if err != nil || json.Unmarshal([]byte(line), &m) != nil || m.Error != nil {
			t.Errorf("%s %v", line, err)
		}
	}
	if windows.NewLazySystemDLL("ntdll.dll").NewProc("wine_get_version").Find() == nil {
		t.Skip("Wine ilk örnek bayrağını denetlemiyor; gerçek Windows'ta denenmeli")
	}
	if _, err := EnginePipe(e).create(windows.FILE_FLAG_FIRST_PIPE_INSTANCE); err == nil {
		t.Error("aynı adla ikinci kanal açıldı")
	}
}

// Kanalın bütün örnekleri dolunca motor durmaz; yer açılınca kanal geri gelir.
func TestPipeReturns(t *testing.T) {
	needSandbox(t)
	e, err := core.Open(core.Options{Dir: t.TempDir(), Version: "0.2.0", Platform: "windows"})
	if err != nil {
		t.Fatal(err)
	}
	n, _ := windows.UTF16PtrFromString(contract.Pipe)
	open := func(wait time.Duration) (*os.File, error) {
		var h windows.Handle
		var err error
		for end := time.Now().Add(wait); time.Now().Before(end); time.Sleep(20 * time.Millisecond) {
			if h, err = windows.CreateFile(n, windows.GENERIC_READ|windows.GENERIC_WRITE, 0, nil, windows.OPEN_EXISTING, windows.FILE_FLAG_OVERLAPPED, 0); err == nil {
				return os.NewFile(uintptr(h), "istemci"), nil
			}
		}
		return nil, err
	}
	time.Sleep(200 * time.Millisecond) // önceki testin kanalı kapansın
	go ServePipe(t.Context(), EnginePipe(e))
	var all []*os.File
	for range pipeInstances {
		c, err := open(3 * time.Second)
		if err != nil {
			t.Fatal(err)
		}
		all = append(all, c)
	}
	time.Sleep(200 * time.Millisecond)
	for _, c := range all {
		c.Close()
	}
	c, err := open(3 * pipeRetry)
	if err != nil {
		t.Fatal("kanal geri gelmedi:", err)
	}
	defer c.Close()
	if _, err := c.Write([]byte(`{"v":1,"id":1,"method":"netguard.hello"}` + "\n")); err != nil {
		t.Fatal(err)
	}
	if line, err := bufio.NewReader(c).ReadString('\n'); err != nil || !strings.Contains(line, "contract") {
		t.Error(line, err)
	}
}

// Dilimin kuralı adından bulunur; yaz saati ve bilinmeyen ad.
func TestZones(t *testing.T) {
	z := &Zones{}
	cur := z.Current()
	now := time.Now()
	if at, ok := z.At(cur, now); !ok || at.Format(time.DateTime) != now.Format(time.DateTime) || !at.Equal(now) {
		t.Errorf("şimdiki dilim %q: %v %v, beklenen %v", cur, at, ok, now)
	}
	for _, c := range []struct {
		zone, utc, local string
	}{
		{"Turkey Standard Time", "2026-01-05T19:30:00Z", "22:30"},
		{"Turkey Standard Time", "2026-07-05T21:30:00Z", "00:30"},
		{"W. Europe Standard Time", "2026-01-05T12:00:00Z", "13:00"},
		{"W. Europe Standard Time", "2026-07-05T12:00:00Z", "14:00"},
		{"W. Europe Standard Time" + noDST, "2026-07-05T12:00:00Z", "13:00"},
		{"Pacific Standard Time", "2026-01-05T19:30:00Z", "11:30"},
		{"India Standard Time", "2026-01-05T12:00:00Z", "17:30"},
	} {
		utc, _ := time.Parse(time.RFC3339, c.utc)
		if at, ok := z.At(c.zone, utc); !ok || at.Format("15:04") != c.local || !at.Equal(utc) {
			t.Errorf("%s %s: %v %v, beklenen %s", c.zone, c.utc, at, ok, c.local)
		}
	}
	for _, bad := range []string{"", "yok", `Turkey Standard Time\Dynamic DST`} {
		if _, ok := z.At(bad, now); ok {
			t.Errorf("%q kabul edildi", bad)
		}
	}
}

func TestSecureDir(t *testing.T) {
	needSandbox(t)
	d := filepath.Join(t.TempDir(), "x")
	for range 2 {
		if err := SecureDir(d); err != nil {
			t.Fatal(err)
		}
	}
}

func TestNetwork(t *testing.T) {
	n := NewNet(t.Context(), func(windows.GUID) string { return "" })
	t.Log("sunucular:", n.Upstream())
	a, err := adapters()
	t.Log(a, err)
	if err != nil {
		t.Error(err)
	}
}

func TestPolicies(t *testing.T) {
	needSandbox(t)
	const root = `SOFTWARE\NetguardTest\`
	defer func() {
		for _, k := range []string{`Google\Chrome`, `Microsoft\Edge`, `Google`, `Microsoft`, `BraveSoftware`, `Mozilla\Firefox`, `Mozilla`, ``} {
			_ = registry.DeleteKey(registry.LOCAL_MACHINE, root+k)
		}
	}()
	set := func(key string) registry.Key {
		k, _, err := registry.CreateKey(registry.LOCAL_MACHINE, root+key, registry.ALL_ACCESS)
		if err != nil {
			t.Fatal(err)
		}
		return k
	}
	chrome, edge := set(`Google\Chrome`), set(`Microsoft\Edge`)
	defer chrome.Close()
	defer edge.Close()
	_ = chrome.SetStringValue("DnsOverHttpsMode", "automatic") // bizden önce ayarlanmış
	_ = edge.SetStringValue("DnsOverHttpsMode", "off")         // zaten istenen değer
	dir := t.TempDir()
	open := func() *Policies { p := NewPolicies(dir); p.root = root; return p }
	for range 2 {
		if err := open().Apply(); err != nil {
			t.Fatal(err)
		}
	}
	for _, b := range browserPolicies {
		if v, err := open().read(b); err != nil || !b.ours(v) {
			t.Errorf("%s yazılmadı: %+v %v", b.id(), v, err)
		}
	}
	_ = edge.SetDWordValue("BuiltInDnsClientEnabled", 1) // sonradan başkası değiştirdi
	if err := open().Clear(); err != nil {
		t.Fatal(err)
	}
	if s, _, _ := chrome.GetStringValue("DnsOverHttpsMode"); s != "automatic" {
		t.Errorf("eski değer geri konmadı: %q", s)
	}
	if _, _, err := chrome.GetIntegerValue("BuiltInDnsClientEnabled"); err == nil {
		t.Error("yazdığımız kaldı")
	}
	if s, _, _ := edge.GetStringValue("DnsOverHttpsMode"); s != "off" {
		t.Error("başkasının değeri silindi")
	}
	if n, _, _ := edge.GetIntegerValue("BuiltInDnsClientEnabled"); n != 1 {
		t.Error("sonradan değiştirilen değer ezildi")
	}
	if k, err := registry.OpenKey(registry.LOCAL_MACHINE, root+`Mozilla\Firefox\DNSOverHTTPS`, registry.QUERY_VALUE); err == nil {
		k.Close()
		t.Error("boş anahtar kaldı")
	}
	if _, err := os.Stat(filepath.Join(dir, filePolicies)); !os.IsNotExist(err) {
		t.Error("yedek kaldı")
	}
}
