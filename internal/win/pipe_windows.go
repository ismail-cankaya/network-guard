package win

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"os"
	"runtime"
	"unsafe"

	"golang.org/x/sys/windows"

	"networkguard/contract"
	"networkguard/internal/core"
	"networkguard/internal/gate"
)

const (
	engineSDDL = "D:P(A;;GA;;;SY)"
	// Yükseltilmemiş süreçte Yöneticiler grubu yalnız reddetmeye yarar: bağlanmak yönetici onayı ister.
	appSDDL       = "D:P(A;;GA;;;SY)(A;;GA;;;BA)"
	pipeInstances = 4
	pipeBuffer    = 64 << 10
	rejectRemote  = 0x00000008 // PIPE_REJECT_REMOTE_CLIENTS
)

// pipe, bir yerel kanalın adı, izni ve bağlananı yanıtlayan işlevidir.
type pipe struct {
	name, sddl string
	serve      func(context.Context, io.ReadWriteCloser)
	log        *slog.Logger
}

// EnginePipe köprünün kanalıdır; yalnız SYSTEM bağlanabilir.
func EnginePipe(e *core.Engine) pipe { return pipe{contract.Pipe, engineSDDL, e.Serve, e.Log()} }

// AppPipe kendi uygulamasının kanalıdır; yönetici olarak açılmış süreçler bağlanabilir, parolayı
// kapı sorar (ADR-0023).
func AppPipe(g *gate.Gate, log *slog.Logger) pipe {
	return pipe{contract.AppPipe, appSDDL, g.Serve, log}
}

// ServePipe yerel kanalı açar; ağdan gelen bağlantıyı Windows reddeder. Aynı adla başka bir program
// daha önce kanal açtıysa hata döner.
func ServePipe(ctx context.Context, p pipe) error {
	h, err := p.create(windows.FILE_FLAG_FIRST_PIPE_INSTANCE)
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
				p.log.Error("yerel kanal", "ad", p.name, "err", err)
			} else {
				go p.serve(ctx, os.NewFile(uintptr(h), p.name))
			}
			// Yenisi hemen açılır: ad boşta kalıp başkasının eline geçmez.
			if h, err = p.create(0); err != nil {
				p.log.Error("yerel kanal yeniden açılamadı", "ad", p.name, "err", err)
				return
			}
		}
	}()
	return nil
}

func (p pipe) create(flags uint32) (windows.Handle, error) {
	sd, err := windows.SecurityDescriptorFromString(p.sddl)
	if err != nil {
		return 0, err
	}
	sa := &windows.SecurityAttributes{Length: uint32(unsafe.Sizeof(windows.SecurityAttributes{})), SecurityDescriptor: sd}
	n, err := windows.UTF16PtrFromString(p.name)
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
