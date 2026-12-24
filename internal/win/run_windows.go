package win

import (
	"context"
	"errors"
	"log/slog"
	"net/netip"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"

	"networkguard/internal/core"
	"networkguard/internal/dns"
	"networkguard/internal/enforce"
	"networkguard/internal/gate"
)

// Engine hizmetin de deneme komutunun da çalıştırdığı motordur.
type Engine struct {
	Core    *core.Engine
	Options core.Options
	// Pipe: köprü için yerel kanal açılsın.
	Pipe bool
	// Ready kural uygulanınca ya da uygulanamayınca çağrılır (nil olabilir).
	Ready func(core.Health)
}

// Run ctx bitene kadar çalışır; dönerken DNS ayarı olağan hâlindedir.
func (r *Engine) Run(ctx context.Context) error {
	log := r.Options.Log
	saved, redirects := Redirects(r.Options.Dir)
	browsers := NewPolicies(r.Options.Dir)
	restore := func() { _ = enforce.Restore(append(redirects, browsers), log) }
	var enf *enforce.Enforcer
	r.Options.RulesChanged = func() { Flush(); enf.Poke() } // önbellekteki yanıt eski kuralı yaşatmasın
	e, err := core.Open(r.Options)
	if err != nil {
		restore()
		return err
	}
	r.Core = e
	n := NewNet(ctx, saved.Saved)
	enf = enforce.New(enforce.Options{
		Redirects: redirects,
		Serve: func(ctx context.Context) (<-chan error, error) {
			s, err := dns.Listen(Address.String(), dns.Options{
				Block:    e.Blocked,
				Probe:    enf.Seen,
				Upstream: func() []netip.AddrPort { return n.Upstream() },
				Log:      log,
			})
			if err != nil {
				return nil, err
			}
			c := make(chan error, 1)
			go func() { c <- s.Run(ctx) }()
			return c, nil
		},
		Filter: OpenFilter, Lookup: Lookup, Flush: Flush, Online: n.Online, Changes: n.Changes(),
		Engaged: e.Engaged, Browsers: browsers, WantBrowsers: e.ProtectBrowsers,
		Health: func(h core.Health) {
			e.SetHealth(h)
			if r.Ready != nil {
				r.Ready(h)
			}
		},
		Log: log,
	})
	if r.Pipe {
		if err := ServePipe(ctx, EnginePipe(e)); err != nil {
			restore()
			return err
		}
		if err := serveApp(ctx, e, r.Options.Dir); err != nil { // kurallar uygulamasız da işler
			log.Error("kendi uygulamasının kanalı açılamadı", "err", err)
		}
	}
	saver := make(chan struct{})
	go func() { e.Run(ctx); close(saver) }()
	enf.Run(ctx)
	<-saver
	return nil
}

func serveApp(ctx context.Context, e *core.Engine, dir string) error {
	g, err := gate.Open(e, gate.Options{Dir: dir, Name: "Bu bilgisayardaki Güvenlik ağı uygulaması"})
	if err != nil {
		return err
	}
	return ServePipe(ctx, AppPipe(g, e.Log()))
}

// RunService hizmet olarak çalışır.
func RunService(e *Engine) error {
	err := svc.Run(ServiceName, &handler{e, e.Options.Log})
	if errors.Is(err, windows.ERROR_FAILED_SERVICE_CONTROLLER_CONNECT) {
		return errors.New("bu komutu Windows hizmet yöneticisi çalıştırır; denemek için: netguard try")
	}
	return err
}

type handler struct {
	e   *Engine
	log *slog.Logger
}

func (h *handler) Execute(_ []string, req <-chan svc.ChangeRequest, st chan<- svc.Status) (bool, uint32) {
	const accepts = svc.AcceptStop | svc.AcceptShutdown
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- h.e.Run(ctx) }()
	st <- svc.Status{State: svc.Running, Accepts: accepts}
	for {
		select {
		case err := <-done:
			if err != nil {
				h.log.Error("motor durdu", "err", err)
				return true, 1 // hizmet yöneticisi kurtarma adımlarını çalıştırır
			}
			return false, 0
		case c := <-req:
			switch c.Cmd {
			case svc.Interrogate:
				st <- c.CurrentStatus
			case svc.Stop, svc.Shutdown:
				st <- svc.Status{State: svc.StopPending, WaitHint: uint32(stopWait.Milliseconds())}
				cancel()
			}
		}
	}
}
