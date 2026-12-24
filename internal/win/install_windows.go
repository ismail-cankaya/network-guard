package win

import (
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
	"golang.org/x/sys/windows/svc"
	"golang.org/x/sys/windows/svc/mgr"

	"networkguard/internal/enforce"
)

const (
	// ServiceName hizmetin adıdır.
	ServiceName = "NetworkGuard"

	displayName  = "Güvenlik ağı"
	exeName      = "netguard.exe"
	uninstallKey = `SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\NetworkGuard`
	stopWait     = 40 * time.Second
	startWait    = 30 * time.Second

	// Yalnız SYSTEM ve Yöneticiler; üst klasörden izin devralınmaz.
	dataSDDL = "O:BAD:PAI(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)"
)

// ProgramDir programın klasörüdür.
func ProgramDir() (string, error) {
	d, err := windows.KnownFolderPath(windows.FOLDERID_ProgramFiles, 0)
	return filepath.Join(d, "Network Guard"), err
}

// DataDir kuralların ve yönetici listesinin klasörüdür.
func DataDir() (string, error) {
	d, err := windows.KnownFolderPath(windows.FOLDERID_ProgramData, 0)
	return filepath.Join(d, "NetworkGuard"), err
}

// Elevated: süreç yönetici.
func Elevated() bool { return windows.GetCurrentProcessToken().IsElevated() }

// Redirects sırasıyla denenecek yönlendirmelerdir.
func Redirects(dir string) (*Adapters, []enforce.Redirect) {
	a := NewAdapters(dir)
	return a, []enforce.Redirect{NRPT{}, a}
}

// Restore hizmet kapalıyken interneti olağan hâline döndürür. Filtre hizmetle birlikte kalkmıştır.
func Restore(dir string, log *slog.Logger) error {
	_, rs := Redirects(dir)
	err := enforce.Restore(append(rs, NewPolicies(dir)), log)
	Flush()
	return err
}

// SecureDir klasörü açar ve yalnız sisteme bırakır. ProgramData'ya herkes klasör açabildiği için
// başkasının önceden açtığı klasör ya da başka yere giden bağlantı silinir.
func SecureDir(dir string) error {
	sd, err := windows.SecurityDescriptorFromString(dataSDDL)
	if err != nil {
		return err
	}
	sa := &windows.SecurityAttributes{Length: uint32(unsafe.Sizeof(windows.SecurityAttributes{})), SecurityDescriptor: sd}
	name, err := windows.UTF16PtrFromString(dir)
	if err != nil {
		return err
	}
	for range 3 {
		// İzinleriyle birlikte açılır: arada başkası içine dosya koyamaz.
		err := windows.CreateDirectory(name, sa)
		if err == nil {
			return nil
		} else if !errors.Is(err, windows.ERROR_ALREADY_EXISTS) {
			return err
		}
		ok, err := claimDir(name, sd)
		if ok || err != nil && !errors.Is(err, windows.ERROR_FILE_NOT_FOUND) {
			return err
		}
		if err := os.RemoveAll(dir); err != nil { // bağlantının hedefine dokunmaz
			return err
		}
	}
	return errors.New("klasörü başka bir program yeniden açıyor")
}

// claimDir var olan klasör sisteminse izinlerini yazar; değilse ya da bağlantıysa false. Denetim ve
// yazma aynı tanıtıcıyla yapılır, bağlantı izlenmez: arada klasör değiştirilemez.
func claimDir(name *uint16, sd *windows.SECURITY_DESCRIPTOR) (bool, error) {
	const flags = windows.FILE_FLAG_BACKUP_SEMANTICS | windows.FILE_FLAG_OPEN_REPARSE_POINT
	const share = windows.FILE_SHARE_READ | windows.FILE_SHARE_WRITE | windows.FILE_SHARE_DELETE
	h, err := windows.CreateFile(name, windows.READ_CONTROL|windows.WRITE_DAC|windows.WRITE_OWNER|windows.FILE_READ_ATTRIBUTES,
		share, nil, windows.OPEN_EXISTING, flags, 0)
	if errors.Is(err, windows.ERROR_ACCESS_DENIED) { // sahibi bizi dışarıda bırakmış: bizim değil
		return false, nil
	} else if err != nil {
		return false, err
	}
	defer windows.CloseHandle(h)
	var info windows.ByHandleFileInformation
	if err := windows.GetFileInformationByHandle(h, &info); err != nil {
		return false, err
	}
	if !plainDir(info.FileAttributes) {
		return false, nil
	}
	have, err := windows.GetSecurityInfo(h, windows.SE_FILE_OBJECT, windows.OWNER_SECURITY_INFORMATION)
	if err != nil {
		return false, err
	}
	o, _, err := have.Owner()
	if err != nil {
		return false, err
	}
	if !o.IsWellKnown(windows.WinLocalSystemSid) && !o.IsWellKnown(windows.WinBuiltinAdministratorsSid) {
		return false, nil
	}
	owner, _, err := sd.Owner()
	if err != nil {
		return false, err
	}
	dacl, _, err := sd.DACL()
	if err != nil {
		return false, err
	}
	err = windows.SetSecurityInfo(h, windows.SE_FILE_OBJECT,
		windows.OWNER_SECURITY_INFORMATION|windows.DACL_SECURITY_INFORMATION|windows.PROTECTED_DACL_SECURITY_INFORMATION,
		owner, nil, dacl, nil)
	return err == nil, err
}

// plainDir: gerçek klasör; dosya ya da başka yere giden bağlantı değil.
func plainDir(attrs uint32) bool {
	return attrs&windows.FILE_ATTRIBUTE_DIRECTORY != 0 && attrs&windows.FILE_ATTRIBUTE_REPARSE_POINT == 0
}

// Install programı yerine koyar, hizmeti kurar ve başlatır. Kuruluysa günceller, kurallar kalır.
// Yapılamazsa yeni kurulum tümüyle geri alınır; güncellemede eski sürüm yeniden çalıştırılır.
func Install(version string, log *slog.Logger) (err error) {
	if !Elevated() {
		return ErrNotAdmin
	}
	prog, err := ProgramDir()
	if err != nil {
		return err
	}
	data, err := DataDir()
	if err != nil {
		return err
	}
	m, err := mgr.Connect()
	if err != nil {
		return err
	}
	defer m.Disconnect()
	s, err := m.OpenService(ServiceName)
	fresh := err != nil
	if fresh && !errors.Is(err, windows.ERROR_SERVICE_DOES_NOT_EXIST) {
		return err
	}
	exe := filepath.Join(prog, exeName)
	undo := func() error { return nil }
	if fresh {
		defer func() {
			if err != nil {
				err = errors.Join(err, Uninstall(log))
			}
		}()
	} else {
		defer s.Close()
		defer func() {
			if err != nil { // hangi adımda olursa olsun bilgisayar korumasız kalmaz
				err = errors.Join(err, rollback(s, data, undo, log))
			}
		}()
		if err := stop(s); err != nil {
			return err
		}
	}
	if err := SecureDir(data); err != nil {
		return fmt.Errorf("veri klasörü: %w", err)
	}
	if err := os.MkdirAll(prog, 0o755); err != nil {
		return err
	}
	if undo, err = replaceExe(exe); err != nil {
		return fmt.Errorf("program kopyalanamadı: %w", err)
	}
	if fresh {
		s, err = m.CreateService(ServiceName, exe, mgr.Config{StartType: mgr.StartAutomatic, DisplayName: displayName,
			Description:  "Seçilen sitelerin bu bilgisayarda açılmasını engeller. Durursa internet olağan hâliyle çalışır.",
			Dependencies: []string{"Dnscache", "BFE"}}, "run")
		if err != nil {
			return err
		}
		defer s.Close()
	}
	if err := setRecovery(s, exe); errors.Is(err, windows.ERROR_INVALID_LEVEL) {
		log.Warn("bu Windows hizmet kurtarmasını bilmiyor") // Wine
	} else if err != nil {
		return err
	}
	if err := start(s); err != nil {
		return fmt.Errorf("hizmet başlamadı: %w", err)
	}
	// Sürüm en son yazılır: güncelleme geri alınırsa kayıtta eskisi kalır.
	if err := register(prog, exe, version); err != nil {
		return err
	}
	_ = os.Remove(exe + ".old")
	return nil
}

// rollback yarıda kalan güncellemeden eski sürüme döner.
func rollback(s *mgr.Service, data string, undo func() error, log *slog.Logger) error {
	_ = stop(s)
	_ = Restore(data, log)
	if err := undo(); err != nil {
		return fmt.Errorf("eski sürüm geri konamadı: %w", err)
	}
	if err := start(s); err != nil {
		return fmt.Errorf("eski sürüm başlatılamadı: %w", err)
	}
	return nil
}

// setRecovery: çökerse iki kez yeniden başlar. Yine çökerse internet açılır, hizmet kapalı kalır.
func setRecovery(s *mgr.Service, exe string) error {
	if err := s.SetRecoveryActions([]mgr.RecoveryAction{
		{Type: mgr.ServiceRestart, Delay: time.Second},
		{Type: mgr.ServiceRestart, Delay: 5 * time.Second},
		{Type: mgr.RunCommand},
	}, 3600); err != nil {
		return err
	}
	if err := s.SetRecoveryCommand(`"` + exe + `" restore`); err != nil {
		return err
	}
	return s.SetRecoveryActionsOnNonCrashFailures(true)
}

// replaceExe çalışan programı exe'ye kopyalar; undo eskisini geri koyar. Hata dönse de undo geçerlidir.
func replaceExe(exe string) (undo func() error, err error) {
	undo = func() error { return nil }
	self, err := os.Executable()
	if err != nil {
		return undo, err
	}
	if strings.EqualFold(filepath.Clean(self), exe) {
		return undo, nil
	}
	tmp, old := exe+".new", exe+".old"
	if err := copyFile(self, tmp); err != nil {
		return undo, err
	}
	if err := os.Rename(exe, old); err == nil {
		undo = func() error { return os.Rename(old, exe) }
	} else if !errors.Is(err, os.ErrNotExist) {
		return undo, err
	}
	return undo, os.Rename(tmp, exe)
}

func copyFile(from, to string) error {
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.Create(to)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	return errors.Join(err, out.Sync(), out.Close())
}

func register(prog, exe, version string) error {
	k, _, err := registry.CreateKey(registry.LOCAL_MACHINE, uninstallKey, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	return errors.Join(
		k.SetStringValue("DisplayName", displayName),
		k.SetStringValue("DisplayVersion", version),
		k.SetStringValue("Publisher", "Network Guard"),
		k.SetStringValue("InstallLocation", prog),
		k.SetStringValue("UninstallString", `"`+exe+`" uninstall`),
		k.SetDWordValue("NoModify", 1), k.SetDWordValue("NoRepair", 1),
	)
}

// Uninstall hizmeti durdurur, interneti olağan hâline döndürür, sonra her şeyi siler. Bir adım
// yapılamazsa ötekiler yine denenir.
func Uninstall(log *slog.Logger) error {
	if !Elevated() {
		return ErrNotAdmin
	}
	var errs []error
	note := func(what string, err error) {
		if err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", what, err))
		}
	}
	m, err := mgr.Connect()
	if err != nil {
		return err
	}
	defer m.Disconnect()
	if s, err := m.OpenService(ServiceName); err == nil {
		note("hizmet durdurulamadı", stop(s))
		note("hizmet silinemedi", s.Delete())
		s.Close()
	} else if !errors.Is(err, windows.ERROR_SERVICE_DOES_NOT_EXIST) {
		note("hizmet", err)
	}
	data, err := DataDir()
	if err != nil {
		return err
	}
	if err := Restore(data, log); err != nil {
		note("DNS ayarı geri konamadı", err) // yedek silinmesin: komut yeniden çalıştırılabilir
		return errors.Join(errs...)
	}
	note("veri klasörü", os.RemoveAll(data))
	if err := registry.DeleteKey(registry.LOCAL_MACHINE, uninstallKey); err != nil && !errors.Is(err, registry.ErrNotExist) {
		note("kaldırma kaydı", err)
	}
	prog, err := ProgramDir()
	if err != nil {
		return err
	}
	removeProgram(prog)
	return errors.Join(errs...)
}

// removeProgram çalışan program kendi dosyasını silemezse Windows'a bırakır.
func removeProgram(dir string) {
	if os.RemoveAll(dir) == nil {
		return
	}
	for _, p := range []string{filepath.Join(dir, exeName), dir} {
		if w, err := windows.UTF16PtrFromString(p); err == nil {
			_ = windows.MoveFileEx(w, nil, windows.MOVEFILE_DELAY_UNTIL_REBOOT)
		}
	}
}

// Running: kurulu hizmet çalışıyor.
func Running() (installed, running bool) {
	h, err := windows.OpenSCManager(nil, nil, windows.SC_MANAGER_CONNECT)
	if err != nil {
		return false, false
	}
	defer windows.CloseServiceHandle(h)
	sh, err := windows.OpenService(h, windows.StringToUTF16Ptr(ServiceName), windows.SERVICE_QUERY_STATUS)
	if err != nil {
		return false, false
	}
	defer windows.CloseServiceHandle(sh)
	var st windows.SERVICE_STATUS
	return true, windows.QueryServiceStatus(sh, &st) == nil && st.CurrentState == windows.SERVICE_RUNNING
}

func stop(s *mgr.Service) error {
	st, err := s.Query()
	if err != nil {
		return err
	}
	if st.State == svc.Stopped {
		return nil
	}
	if st.State != svc.StopPending {
		if _, err := s.Control(svc.Stop); err != nil && !errors.Is(err, windows.ERROR_SERVICE_NOT_ACTIVE) {
			return err
		}
	}
	return waitState(s, svc.Stopped, stopWait)
}

func start(s *mgr.Service) error {
	if err := s.Start(); err != nil {
		return err
	}
	return waitState(s, svc.Running, startWait)
}

func waitState(s *mgr.Service, want svc.State, d time.Duration) error {
	for end := time.Now().Add(d); ; time.Sleep(200 * time.Millisecond) {
		st, err := s.Query()
		if err != nil {
			return err
		}
		if st.State == want {
			return nil
		}
		if want == svc.Running && st.State == svc.Stopped {
			return fmt.Errorf("hizmet durdu (kod %d)", st.Win32ExitCode)
		}
		if time.Now().After(end) {
			return errors.New("hizmet zamanında yanıt vermedi")
		}
	}
}

// StopService hizmeti durdurur; kurulu değilse bir şey yapmaz.
func StopService() error {
	m, err := mgr.Connect()
	if err != nil {
		return err
	}
	defer m.Disconnect()
	s, err := m.OpenService(ServiceName)
	if errors.Is(err, windows.ERROR_SERVICE_DOES_NOT_EXIST) {
		return nil
	} else if err != nil {
		return err
	}
	defer s.Close()
	return stop(s)
}
