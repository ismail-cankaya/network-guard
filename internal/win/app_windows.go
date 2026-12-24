package win

import (
	"errors"
	"fmt"
	"io"
	"os"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"

	"networkguard/contract"
)

// sqosIdentification: SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION. Karşıdaki süreç bizim
// yetkimizle iş yapamaz.
const sqosIdentification = 0x00100000 | 0x00010000

// RelayApp kendi uygulamasının satırlarını in'den motora, yanıtları out'a taşır (ADR-0024). in
// kapanınca döner. Hizmet kapalıysa ErrStopped.
func RelayApp(in io.Reader, out io.Writer) error {
	if !Elevated() {
		return ErrNotAdmin
	}
	c, err := dialApp(serverIsSystem)
	if err != nil {
		return err
	}
	return relay(c, in, out)
}

func relay(c io.ReadWriteCloser, in io.Reader, out io.Writer) error {
	defer c.Close()
	done := make(chan error, 2)
	go func() { _, err := io.Copy(c, in); done <- err }()
	go func() { _, err := io.Copy(out, c); done <- err }()
	return <-done
}

// ErrStopped: motorun kanalı açık değil.
var ErrStopped = errors.New("Güvenlik ağı hizmeti çalışmıyor")

func dialApp(check func(windows.Handle) error) (*os.File, error) {
	n, err := windows.UTF16PtrFromString(contract.AppPipe)
	if err != nil {
		return nil, err
	}
	h, err := windows.CreateFile(n, windows.GENERIC_READ|windows.GENERIC_WRITE, 0, nil, windows.OPEN_EXISTING,
		windows.FILE_FLAG_OVERLAPPED|sqosIdentification, 0)
	if errors.Is(err, windows.ERROR_FILE_NOT_FOUND) {
		return nil, ErrStopped
	} else if err != nil {
		return nil, err
	}
	if err := check(h); err != nil {
		windows.CloseHandle(h)
		return nil, err
	}
	return os.NewFile(uintptr(h), contract.AppPipe), nil
}

// serverIsSystem: aynı adla kanal açan başka bir program parolayı alamasın.
func serverIsSystem(h windows.Handle) error {
	var pid uint32
	if err := windows.GetNamedPipeServerProcessId(h, &pid); err != nil {
		return err
	}
	p, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION, false, pid)
	if err != nil {
		return fmt.Errorf("motorun süreci açılamadı: %w", err)
	}
	defer windows.CloseHandle(p)
	var t windows.Token
	if err := windows.OpenProcessToken(p, windows.TOKEN_QUERY, &t); err != nil {
		return err
	}
	defer t.Close()
	u, err := t.GetTokenUser()
	if err != nil {
		return err
	}
	if !u.User.Sid.IsWellKnown(windows.WinLocalSystemSid) {
		return errors.New("yerel kanalı SYSTEM olmayan bir süreç açmış")
	}
	return nil
}

// InstalledVersion kurulu sürümdür; kurulu değilse boş.
func InstalledVersion() string {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, uninstallKey, registry.QUERY_VALUE)
	if err != nil {
		return ""
	}
	defer k.Close()
	v, _, err := k.GetStringValue("DisplayVersion")
	if err != nil {
		return ""
	}
	return v
}
