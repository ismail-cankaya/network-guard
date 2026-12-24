package win

import (
	"log/slog"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
)

// failMark, boyu içinde yazan programın hizmet olarak başlamamasını sağlar.
const failMark = "test-fail"

// TestMain: Install bu test programını hizmet olarak kurar; o zaman boş bir hizmet gibi davranır.
func TestMain(m *testing.M) {
	if len(os.Args) > 1 && os.Args[1] == "run" {
		self, _ := os.Executable()
		st, _ := os.Stat(self)
		b, _ := os.ReadFile(filepath.Join(filepath.Dir(self), failMark))
		if string(b) == strconv.FormatInt(st.Size(), 10) {
			os.Exit(3)
		}
		_ = svc.Run(ServiceName, idle{})
		return
	}
	os.Exit(m.Run())
}

type idle struct{}

func (idle) Execute(_ []string, req <-chan svc.ChangeRequest, st chan<- svc.Status) (bool, uint32) {
	st <- svc.Status{State: svc.Running, Accepts: svc.AcceptStop}
	for c := range req {
		if c.Cmd == svc.Stop {
			return false, 0
		}
		st <- c.CurrentStatus
	}
	return false, 0
}

// Güncelleme hangi adımda kalırsa kalsın eski sürüm çalışır ve kayıtta onun sürümü yazar.
func TestFailedUpdateKeepsOldVersion(t *testing.T) {
	needSandbox(t)
	if installed, _ := Running(); installed {
		t.Skip("Güvenlik ağı kurulu")
	}
	log := slog.New(slog.DiscardHandler)
	if err := Install("1.0.0", log); err != nil {
		t.Fatal(err)
	}
	defer func() {
		if err := Uninstall(log); err != nil {
			t.Error(err)
		}
	}()
	prog, _ := ProgramDir()
	exe := filepath.Join(prog, exeName)
	// Eski sürüm: sonuna bir bayt eklenmiş program.
	if err := StopService(); err != nil {
		t.Fatal(err)
	}
	f, err := os.OpenFile(exe, os.O_APPEND|os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	_, _ = f.Write([]byte{0})
	f.Close()
	old, _ := os.Stat(exe)
	check := func(what string, err error) {
		t.Helper()
		if err == nil {
			t.Errorf("%s: hata dönmedi", what)
		}
		if _, running := Running(); !running {
			t.Errorf("%s: eski sürüm çalışmıyor (%v)", what, err)
		}
		if v := regString(uninstallKey, "DisplayVersion"); v != "1.0.0" {
			t.Errorf("%s: kayıtta %s", what, v)
		}
		if st, err := os.Stat(exe); err != nil || st.Size() != old.Size() {
			t.Errorf("%s: eski program yerinde değil", what)
		}
	}

	if err := os.Mkdir(exe+".new", 0o700); err != nil {
		t.Fatal(err)
	}
	check("kopyalanamadı", Install("2.0.0", log))
	_ = os.Remove(exe + ".new")

	mark := filepath.Join(prog, failMark)
	if err := os.WriteFile(mark, []byte(strconv.FormatInt(old.Size()-1, 10)), 0o600); err != nil {
		t.Fatal(err)
	}
	check("yeni sürüm başlamadı", Install("2.0.0", log))
	_ = os.Remove(mark)

	if err := Install("2.0.0", log); err != nil {
		t.Fatal(err)
	}
	if _, running := Running(); !running || regString(uninstallKey, "DisplayVersion") != "2.0.0" {
		t.Error("güncellenmedi")
	}
}

func TestPlainDir(t *testing.T) {
	const dir, link = windows.FILE_ATTRIBUTE_DIRECTORY, windows.FILE_ATTRIBUTE_REPARSE_POINT
	if !plainDir(dir) || plainDir(dir|link) || plainDir(windows.FILE_ATTRIBUTE_NORMAL) {
		t.Error("bağlantı ya da dosya klasör sayıldı")
	}
}

// Önceden konmuş bağlantı silinir; hedefine dokunulmaz.
func TestSecureDirReplacesJunction(t *testing.T) {
	needSandbox(t)
	base := t.TempDir()
	target, dir := filepath.Join(base, "hedef"), filepath.Join(base, "NetworkGuard")
	if err := SecureDir(target); err != nil { // sahibi sistem: eski denetim bunu geçirirdi
		t.Fatal(err)
	}
	planted := filepath.Join(target, "rules.json")
	if err := os.WriteFile(planted, []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	out, _ := exec.Command("cmd", "/c", "mklink", "/J", dir, target).CombinedOutput()
	if _, err := os.Lstat(dir); err != nil {
		t.Skip("bağlantı açılamadı (Wine); gerçek Windows'ta denenmeli: ", strings.TrimSpace(string(out)))
	}
	if err := SecureDir(dir); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(dir, "rules.json")); !os.IsNotExist(err) {
		t.Error("klasör hâlâ başka yere gidiyor")
	}
	if _, err := os.Stat(planted); err != nil {
		t.Error("hedefe dokunuldu:", err)
	}
}

// Var olan bir dosyanın yerine klasör açılır.
func TestSecureDirReplacesFile(t *testing.T) {
	needSandbox(t)
	dir := filepath.Join(t.TempDir(), "x")
	if err := os.WriteFile(dir, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := SecureDir(dir); err != nil {
		t.Fatal(err)
	}
	if st, err := os.Lstat(dir); err != nil || !st.IsDir() {
		t.Error("klasör açılmadı", err)
	}
}
