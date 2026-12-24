package win

import (
	"context"
	"errors"
	"os"
	"runtime"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"

	"networkguard/contract"
	"networkguard/internal/core"
)

const (
	pipeSDDL      = "D:P(A;;GA;;;SY)"
	pipeInstances = 4
	pipeRetry     = 5 * time.Second
	pipeBuffer    = 64 << 10
	rejectRemote  = 0x00000008 // PIPE_REJECT_REMOTE_CLIENTS
)

// ServePipe ctx bitene kadar yerel kanalı açık tutar. Yalnız SYSTEM bağlanabilir; ağdan gelen
// bağlantıyı Windows reddeder. Ad başkasındaysa kurallar beklemez: kanal arada yeniden denenir.
func ServePipe(ctx context.Context, e *core.Engine) {
	failing := false
	for ctx.Err() == nil {
		h, err := createPipe(windows.FILE_FLAG_FIRST_PIPE_INSTANCE)
		if err == nil {
			failing = false
			err = servePipe(ctx, e, h)
		}
		if err != nil && !failing { // düzelene kadar bir kez
			failing = true
			e.Log().Error("yerel kanal açılamadı; yeniden denenecek", "err", err)
		}
		select {
		case <-ctx.Done():
		case <-time.After(pipeRetry):
		}
	}
}

// servePipe h'den başlayarak bağlantıları kabul eder; yeni örnek açılamazsa döner. Yenisi,
// eldeki örnek kapanmadan açılır: ad boşta kalıp başkasının eline geçmez.
func servePipe(ctx context.Context, e *core.Engine, h windows.Handle) error {
	for {
		cerr := connectPipe(ctx, h)
		if ctx.Err() != nil {
			windows.CloseHandle(h)
			return nil
		}
		next, err := createPipe(0)
		if cerr != nil {
			e.Log().Error("yerel kanal", "err", cerr)
			windows.CloseHandle(h)
		} else {
			go e.Serve(ctx, os.NewFile(uintptr(h), contract.Pipe))
		}
		if err != nil {
			return err
		}
		h = next
	}
}

func createPipe(flags uint32) (windows.Handle, error) {
	sd, err := windows.SecurityDescriptorFromString(pipeSDDL)
	if err != nil {
		return 0, err
	}
	sa := &windows.SecurityAttributes{Length: uint32(unsafe.Sizeof(windows.SecurityAttributes{})), SecurityDescriptor: sd}
	n, err := windows.UTF16PtrFromString(contract.Pipe)
	if err != nil {
		return 0, err
	}
	return windows.CreateNamedPipe(n, windows.PIPE_ACCESS_DUPLEX|windows.FILE_FLAG_OVERLAPPED|flags,
		windows.PIPE_TYPE_BYTE|windows.PIPE_READMODE_BYTE|windows.PIPE_WAIT|rejectRemote,
		pipeInstances, pipeBuffer, pipeBuffer, 0, sa)
}

// connectPipe bir istemci bağlanana ya da ctx bitene kadar bekler.
func connectPipe(ctx context.Context, h windows.Handle) error {
	ev, err := windows.CreateEvent(nil, 1, 0, nil)
	if err != nil {
		return err
	}
	defer windows.CloseHandle(ev)
	ov := &windows.Overlapped{HEvent: ev}
	switch err = windows.ConnectNamedPipe(h, ov); {
	case err == nil, errors.Is(err, windows.ERROR_PIPE_CONNECTED):
		return nil
	case !errors.Is(err, windows.ERROR_IO_PENDING):
		return err
	}
	stop := context.AfterFunc(ctx, func() { _ = windows.CancelIoEx(h, ov) })
	defer stop()
	var n uint32
	err = windows.GetOverlappedResult(h, ov, &n, true)
	runtime.KeepAlive(ov)
	return err
}
