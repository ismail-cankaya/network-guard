// Package enforce, sistemin sorgularını yanıtlayıcıya yönlendirir ve bunun gerçekten çalıştığını
// sürekli sınar. Bir şey ters giderse her şeyi geri alır: kurallar durur, internet açık kalır.
package enforce

import (
	"context"
	"crypto/rand"
	"io"
	"log/slog"
	"strings"
	"sync"
	"time"

	"networkguard/internal/core"
)

const (
	checkEvery = time.Minute
	// retryAfter: hiçbir yol çalışmadıysa bu kadar beklenir; her deneme interneti kısa süre etkiler.
	retryAfter = 10 * time.Minute
	probeWait  = 3 * time.Second
	probeTries = 3

	// probeSuffix, denetim sorgularının bittiği addır; internete hiç çıkmaz.
	probeSuffix = ".probe.netguard.internal"
)

// Sorunlar (Health.Problem).
const (
	ProblemPort     = "port"       // yanıtlayıcının kapısı açılamadı
	ProblemRedirect = "redirect"   // Windows sorguları bize yollamıyor; kurallar uygulanmıyor
	ProblemFilter   = "direct_dns" // kurallar uygulanıyor, ama doğrudan DNS kapatılamadı
	ProblemBrowsers = "browsers"   // kurallar uygulanıyor, ama tarayıcı ilkeleri yazılamadı
)

// Redirect, sistemin DNS sorgularını yanıtlayıcıya çeviren bir yoldur. Clear, Apply hiç
// çağrılmamışken ya da önceki bir çalışmadan kalan için de çalışır.
type Redirect interface {
	Name() string
	Apply() error
	Clear() error
}

// renewer, ağ değişince yenilenmesi gereken yoldur (yeni takılan ağ kartı).
type renewer interface{ Renew() error }

// Options, işletim sistemine dokunan bölümlerdir.
type Options struct {
	Redirects []Redirect // sırayla denenir
	// Serve yanıtlayıcıyı açar; kanal, o durunca hata verir.
	Serve func(ctx context.Context) (<-chan error, error)
	// Filter doğrudan DNS'i kapatır; Close geri alır.
	Filter func() (io.Closer, error)
	// Lookup adı sistemin kendi çözücüsüyle sorar; sonucu önemsizdir.
	Lookup func(ctx context.Context, name string)
	Flush  func()      // sistemin DNS önbelleğini boşaltır
	Online func() bool // olağan DNS sunucusu var
	// Changes ağ değişince haber verir.
	Changes <-chan struct{}
	// Engaged: uygulanacak bir şey var (kip "Serbest" değil).
	Engaged func() bool
	// Browsers tarayıcıların şifreli DNS'ini kapatır; WantBrowsers istenip istenmediğidir.
	Browsers     Redirect
	WantBrowsers func() bool
	Health       func(core.Health)
	Log          *slog.Logger
}

// Enforcer yönlendirmenin sahibidir.
type Enforcer struct {
	o    Options
	poke chan struct{}

	mu   sync.Mutex
	wait map[string]chan struct{}

	stopServe context.CancelFunc
	served    <-chan error
	current   Redirect
	filter    io.Closer
	retryAt   time.Time
}

// New kurar; Run'a kadar sisteme dokunmaz.
func New(o Options) *Enforcer {
	if o.Log == nil {
		o.Log = slog.New(slog.DiscardHandler)
	}
	return &Enforcer{o: o, poke: make(chan struct{}, 1), wait: map[string]chan struct{}{}}
}

// Poke durumu hemen yeniden değerlendirir (liste değişti).
func (x *Enforcer) Poke() {
	select {
	case x.poke <- struct{}{}:
	default:
	}
}

// Seen yanıtlayıcıya gelen adın denetim sorgusu olup olmadığıdır.
func (x *Enforcer) Seen(name string) bool {
	if !strings.HasSuffix(name, probeSuffix) {
		return false
	}
	x.mu.Lock()
	defer x.mu.Unlock()
	if c := x.wait[name]; c != nil {
		close(c)
		delete(x.wait, name)
	}
	return true
}

// Run ctx bitene kadar uygular; dönerken her şeyi geri alır.
func (x *Enforcer) Run(ctx context.Context) {
	Restore(x.o.Redirects, x.o.Log) // önceki çalışma yarıda kalmış olabilir
	defer x.clearBrowsers()
	defer x.release()
	t := time.NewTicker(checkEvery)
	defer t.Stop()
	for {
		x.step(ctx)
		select {
		case <-ctx.Done():
			return
		case err := <-x.served:
			x.o.Log.Error("yanıtlayıcı durdu", "err", err)
			x.release() // önce internet açılsın
		case <-x.o.Changes:
			x.closeFilter() // izinli sunucular değişmiş olabilir
			x.retryAt = time.Time{}
			x.renew()
		case <-x.poke:
			x.retryAt = time.Time{}
		case <-t.C:
		}
	}
}

// Restore yönlendirmelerin hepsini kaldırır (hizmet kapalıyken de çağrılır).
func Restore(rs []Redirect, log *slog.Logger) (err error) {
	for _, r := range rs {
		if e := r.Clear(); e != nil {
			log.Error("yönlendirme kaldırılamadı", "yol", r.Name(), "err", e)
			err = e
		}
	}
	return err
}

func (x *Enforcer) step(ctx context.Context) {
	if ctx.Err() != nil {
		return
	}
	if !x.o.Engaged() {
		x.release()
		x.clearBrowsers()
		x.o.Health(core.Health{Active: true}) // istenen bir şey yok: durum istenenle aynı
		return
	}
	if time.Now().Before(x.retryAt) {
		return
	}
	if x.stopServe == nil {
		sctx, cancel := context.WithCancel(context.WithoutCancel(ctx)) // önce yönlendirme kalkar, sonra yanıtlayıcı
		served, err := x.o.Serve(sctx)
		if err != nil {
			cancel()
			x.o.Log.Error("yanıtlayıcı açılamadı", "err", err)
			x.o.Health(core.Health{Problem: ProblemPort})
			return
		}
		x.stopServe, x.served = cancel, served
	}
	if !x.redirect(ctx) {
		if ctx.Err() == nil {
			x.release()
			x.retryAt = time.Now().Add(retryAfter)
			x.o.Health(core.Health{Problem: ProblemRedirect})
		}
		return
	}
	h := core.Health{Active: true}
	if x.filter == nil {
		f, err := x.o.Filter()
		if err != nil {
			x.o.Log.Error("doğrudan DNS kapatılamadı", "err", err)
			h.Problem = ProblemFilter
		} else {
			x.filter = f
		}
	}
	if x.o.WantBrowsers() {
		if err := x.o.Browsers.Apply(); err != nil {
			x.o.Log.Error("tarayıcı ilkeleri yazılamadı", "err", err)
			if h.Problem == "" {
				h.Problem = ProblemBrowsers
			}
		}
	} else {
		x.clearBrowsers()
	}
	x.o.Health(h)
}

func (x *Enforcer) clearBrowsers() {
	if err := x.o.Browsers.Clear(); err != nil {
		x.o.Log.Error("tarayıcı ilkeleri geri alınamadı", "err", err)
	}
}

// redirect çalışan bir yönlendirme bırakır. Ağ yokken Windows hiç sormaz: sınanmadan beklenir.
func (x *Enforcer) redirect(ctx context.Context) bool {
	if !x.o.Online() {
		if x.current == nil && len(x.o.Redirects) > 0 && x.o.Redirects[0].Apply() == nil {
			x.current = x.o.Redirects[0]
		}
		return x.current != nil
	}
	if x.current != nil && x.probe(ctx) {
		return true
	}
	list := x.o.Redirects
	if x.current != nil { // önce çalışmış olan: ayarı birisi silmiş olabilir
		list = append([]Redirect{x.current}, list...)
		x.current = nil
	}
	for _, r := range list {
		if ctx.Err() != nil {
			return false
		}
		if err := r.Apply(); err != nil {
			x.o.Log.Error("yönlendirme kurulamadı", "yol", r.Name(), "err", err)
			_ = r.Clear()
			continue
		}
		x.o.Flush()
		if x.probe(ctx) {
			x.o.Log.Info("yönlendirme çalışıyor", "yol", r.Name())
			x.current = r
			return true
		}
		x.o.Log.Warn("yönlendirme etkisiz", "yol", r.Name())
		_ = r.Clear()
		x.o.Flush()
	}
	return false
}

// renew yolu değişen ağa uydurur. Sınama bunu göstermez: sorgu eski karttan da gelebilir.
func (x *Enforcer) renew() {
	r, ok := x.current.(renewer)
	if !ok {
		return
	}
	if err := r.Renew(); err != nil {
		x.o.Log.Error("yönlendirme yenilenemedi", "yol", x.current.Name(), "err", err)
	}
	x.o.Flush()
}

// probe sistemin çözücüsüne rastgele bir ad sorar; sorgu yanıtlayıcıya gelirse yönlendirme çalışıyor.
func (x *Enforcer) probe(ctx context.Context) bool {
	for range probeTries {
		name := strings.ToLower(rand.Text()) + probeSuffix
		c := make(chan struct{})
		x.mu.Lock()
		x.wait[name] = c
		x.mu.Unlock()
		pctx, cancel := context.WithTimeout(ctx, probeWait)
		go x.o.Lookup(pctx, name)
		var ok bool
		select {
		case <-c:
			ok = true
		case <-pctx.Done():
		}
		cancel()
		x.mu.Lock()
		delete(x.wait, name)
		x.mu.Unlock()
		if ok || ctx.Err() != nil {
			return ok
		}
	}
	return false
}

func (x *Enforcer) closeFilter() {
	if x.filter != nil {
		if err := x.filter.Close(); err != nil {
			x.o.Log.Error("filtre kaldırılamadı", "err", err)
		}
		x.filter = nil
	}
}

// release sırayla geri alır: filtre, yönlendirme, yanıtlayıcı. Arada DNS'siz an kalmaz.
func (x *Enforcer) release() {
	x.closeFilter()
	if x.current != nil {
		if err := x.current.Clear(); err != nil {
			x.o.Log.Error("yönlendirme kaldırılamadı", "yol", x.current.Name(), "err", err)
		}
		x.current = nil
		x.o.Flush()
	}
	if x.stopServe != nil {
		x.stopServe()
		x.stopServe, x.served = nil, nil
	}
}
