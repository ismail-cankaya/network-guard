package win

import (
	"context"
	"errors"
	"os"
	"runtime"
	"unsafe"

	"golang.org/x/sys/windows"

	"networkguard/contract"
	"networkguard/internal/core"
)

const (
	pipeSDDL      = "D:P(A;;GA;;;SY)"
	pipeInstances = 4
	pipeBuffer    = 64 << 10
	rejectRemote  = 0x00000008 // PIPE_REJECT_REMOTE_CLIENTS
)

// ServePipe yerel kanalı açar. Yalnız SYSTEM bağlanabilir; ağdan gelen bağlantıyı Windows reddeder.
// Aynı adla başka bir program daha önce kanal açtıysa hata döner.
func ServePipe(ctx context.Context, e *core.Engine) error {
	h, err := createPipe(windows.FILE_FLAG_FIRST_PIPE_INSTANCE)
	if err != nil {
		return err
	}
	go func() {
		for {
			if err := connectPipe(ctx, h); err != nil {
				windows.CloseHandle(h)
				if ctx.Err() != nil {
					return
				}
				e.Log().Error("yerel kanal", "err", err)
			} else {
				go e.Serve(ctx, os.NewFile(uintptr(h), contract.Pipe))
			}
			// Yenisi hemen açılır: ad boşta kalıp başkasının eline geçmez.
			if h, err = createPipe(0); err != nil {
				e.Log().Error("yerel kanal yeniden açılamadı", "err", err)
				return
			}
		}
	}()
	return nil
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
