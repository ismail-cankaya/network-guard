package enforce

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"slices"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	"networkguard/internal/core"
)

// machine sahte bir bilgisayardır: çözücüsü, kurulu ve çalışan yönlendirme varsa yanıtlayıcıya sorar.
type machine struct {
	x       *Enforcer
	mu      sync.Mutex
	applied map[string]bool
	works   map[string]bool
	serving bool
	hung    bool
	filter  bool
	online  bool
	engaged bool
	portErr error
	filtErr error
	died    chan error
	health  []core.Health
	events  []string
	renewed int
	changes chan struct{}
	// tarayıcı ilkeleri istenmiyor / yazılamıyor
	noBrowsers  bool
	browsersErr error
}

type way struct {
	m    *machine
	name string
}

func (w way) Name() string { return w.name }
func (w way) Apply() error { w.m.set(w.name, true); return nil }
func (w way) Clear() error { w.m.set(w.name, false); return nil }

// card yedek yol gibi ağ değişince yenilenir.
type card struct{ way }

func (c card) Renew() error {
	c.m.mu.Lock()
	defer c.m.mu.Unlock()
	c.m.renewed++
	return nil
}

type browsers struct{ way }

func (b browsers) Apply() error {
	b.m.mu.Lock()
	err := b.m.browsersErr
	b.m.mu.Unlock()
	if err != nil {
		return err
	}
	return b.way.Apply()
}

func (m *machine) set(name string, on bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.applied[name] != on {
		m.events = append(m.events, map[bool]string{true: "+", false: "-"}[on]+name)
	}
	m.applied[name] = on
}

func (m *machine) Close() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.events, m.filter = append(m.events, "-filter"), false
	return nil
}

func newMachine() *machine {
	m := &machine{applied: map[string]bool{}, works: map[string]bool{"nrpt": true, "adapter": true},
		online: true, engaged: true, changes: make(chan struct{}, 1)}
	m.x = New(Options{
		Redirects: []Redirect{way{m, "nrpt"}, card{way{m, "adapter"}}},
		Serve: func(ctx context.Context) (<-chan error, error) {
			m.mu.Lock()
			defer m.mu.Unlock()
			if m.portErr != nil {
				return nil, m.portErr
			}
			m.events = append(m.events, "+serve")
			m.serving, m.died = true, make(chan error, 1)
			context.AfterFunc(ctx, func() {
				m.mu.Lock()
				defer m.mu.Unlock()
				m.events, m.serving = append(m.events, "-serve"), false
			})
			return m.died, nil
		},
		Filter: func() (io.Closer, error) {
			m.mu.Lock()
			defer m.mu.Unlock()
			if m.filtErr != nil {
				return nil, m.filtErr
			}
			m.events, m.filter = append(m.events, "+filter"), true
			return m, nil
		},
		Lookup: func(_ context.Context, name string) {
			m.mu.Lock()
			ok := m.serving && !m.hung && (m.applied["nrpt"] && m.works["nrpt"] || m.applied["adapter"] && m.works["adapter"])
			m.mu.Unlock()
			if ok {
				m.x.Seen(name)
			}
		},
		Flush: func() {}, Online: func() bool { m.mu.Lock(); defer m.mu.Unlock(); return m.online }, Changes: m.changes,
		Engaged:      func() bool { m.mu.Lock(); defer m.mu.Unlock(); return m.engaged },
		Browsers:     browsers{way{m, "browsers"}},
		WantBrowsers: func() bool { m.mu.Lock(); defer m.mu.Unlock(); return m.engaged && !m.noBrowsers },
		Health: func(h core.Health) {
			m.mu.Lock()
			defer m.mu.Unlock()
			if len(m.health) == 0 || m.health[len(m.health)-1] != h {
				m.health = append(m.health, h)
			}
		},
		Log: slog.New(slog.DiscardHandler),
	})
	return m
}

func (m *machine) last() core.Health { return m.health[len(m.health)-1] }

// wait kilidi bırakır, süreyi geçirir. Testin gövdesi kilidi tutar.
func (m *machine) wait(d time.Duration) {
	m.mu.Unlock()
	time.Sleep(d)
	synctest.Wait()
	m.mu.Lock()
}

// run makineyi sahte saatte çalıştırır; dönen işlev durdurur ve her şeyin geri alındığını denetler.
func run(t *testing.T, f func(m *machine)) {
	t.Helper()
	synctest.Test(t, func(t *testing.T) {
		m := newMachine()
		m.applied["nrpt"] = true // önceki çalışma yarıda kalmış
		ctx, cancel := context.WithCancel(t.Context())
		done := make(chan struct{})
		go func() { m.x.Run(ctx); close(done) }()
		defer func() {
			m.mu.Unlock()
			cancel()
			<-done
			synctest.Wait()
			if m.applied["nrpt"] || m.applied["adapter"] || m.applied["browsers"] || m.filter || m.serving {
				t.Errorf("durunca geri alınmadı: %+v", m)
			}
		}()
		synctest.Wait()
		m.mu.Lock()
		f(m)
	})
}

func TestNormal(t *testing.T) {
	run(t, func(m *machine) {
		if m.last() != (core.Health{Active: true}) || !m.applied["nrpt"] || m.applied["adapter"] || !m.filter {
			t.Errorf("%+v", m)
		}
	})
}

// Yedek yolda sonradan takılan kart da yönlendirilir.
func TestRenewsAdapterOnNetworkChange(t *testing.T) {
	run(t, func(m *machine) {
		m.changes <- struct{}{}
		m.wait(time.Second)
		if m.renewed != 0 {
			t.Error("kullanılmayan yol yenilendi")
		}
		m.works["nrpt"] = false
		m.wait(5 * time.Minute)
		m.changes <- struct{}{}
		m.wait(time.Second)
		if m.renewed != 1 || !m.last().Active || !m.filter {
			t.Errorf("%+v", m)
		}
	})
}

func TestReleaseOrder(t *testing.T) {
	run(t, func(m *machine) {
		m.events = nil
		m.engaged = false
		m.x.Poke()
		m.wait(0)
		m.events = slices.DeleteFunc(m.events, func(s string) bool { return s == "-browsers" }) // sırası önemsiz
		if want := []string{"-filter", "-nrpt", "-serve"}; !slices.Equal(m.events, want) {
			t.Errorf("%v, beklenen %v", m.events, want)
		}
	})
}

func TestFallsBackToAdapter(t *testing.T) {
	run(t, func(m *machine) {
		m.works["nrpt"] = false
		m.wait(5 * time.Minute)
		if !m.last().Active || m.applied["nrpt"] || !m.applied["adapter"] {
			t.Errorf("%+v", m)
		}
	})
}

// Hiçbir yol çalışmıyorsa internet açık kalır ve neden yazılır; düzelince yeniden uygulanır.
func TestNothingWorks(t *testing.T) {
	run(t, func(m *machine) {
		m.works["nrpt"], m.works["adapter"] = false, false
		m.wait(3*time.Minute + 30*time.Second)
		if m.last() != (core.Health{Problem: ProblemRedirect}) || m.applied["nrpt"] || m.applied["adapter"] || m.filter {
			t.Errorf("%+v", m)
		}
		m.works["nrpt"] = true
		m.wait(retryAfter + time.Minute)
		if !m.last().Active {
			t.Error("düzelince uygulanmadı")
		}
	})
}

func TestSettingRemovedByHand(t *testing.T) {
	run(t, func(m *machine) {
		m.applied["nrpt"] = false
		m.wait(2 * time.Minute)
		if !m.last().Active || !m.applied["nrpt"] {
			t.Errorf("%+v", m)
		}
	})
}

// Yanıtlayıcı asılı kalırsa yönlendirme bırakılır: yoksa internet kesik kalırdı.
func TestHungResponder(t *testing.T) {
	run(t, func(m *machine) {
		m.hung = true
		m.wait(3*time.Minute + 30*time.Second)
		if m.last().Active || m.applied["nrpt"] || m.applied["adapter"] || m.filter {
			t.Errorf("%+v", m)
		}
	})
}

func TestResponderDies(t *testing.T) {
	run(t, func(m *machine) {
		m.events = nil
		m.died <- errors.New("kapandı")
		m.wait(0)
		if len(m.events) < 2 || m.events[1] != "-nrpt" || !m.last().Active {
			t.Errorf("%v %+v", m.events, m.last())
		}
	})
}

func TestPortTaken(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		m := newMachine()
		m.portErr = errors.New("dolu")
		ctx, cancel := context.WithCancel(t.Context())
		go m.x.Run(ctx)
		synctest.Wait()
		if m.last() != (core.Health{Problem: ProblemPort}) || m.applied["nrpt"] {
			t.Errorf("%+v", m)
		}
		cancel()
		synctest.Wait()
	})
}

func TestFilterFails(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		m := newMachine()
		m.filtErr = errors.New("yok")
		ctx, cancel := context.WithCancel(t.Context())
		go m.x.Run(ctx)
		synctest.Wait()
		if m.last() != (core.Health{Active: true, Problem: ProblemFilter}) {
			t.Errorf("%+v", m.last())
		}
		cancel()
		synctest.Wait()
	})
}

// Ağ yokken Windows sorgu göndermez; çalışan yönlendirme bozuk sanılıp yedeğe geçilmez.
func TestOfflineIsNotFailure(t *testing.T) {
	run(t, func(m *machine) {
		m.online, m.works["nrpt"] = false, false
		m.wait(10 * time.Minute)
		if !m.last().Active || !m.applied["nrpt"] || m.applied["adapter"] {
			t.Errorf("%+v", m)
		}
		m.online, m.works["nrpt"] = true, true
		m.changes <- struct{}{}
		m.wait(0)
		if !m.last().Active || !m.filter {
			t.Errorf("%+v", m)
		}
	})
}

func TestBrowserPolicies(t *testing.T) {
	run(t, func(m *machine) {
		if !m.applied["browsers"] {
			t.Error("yazılmadı")
		}
		m.noBrowsers = true
		m.x.Poke()
		m.wait(0)
		if m.applied["browsers"] || !m.last().Active {
			t.Error("seçim kapatılınca kaldı")
		}
		m.noBrowsers, m.browsersErr = false, errors.New("izin yok")
		m.x.Poke()
		m.wait(0)
		if m.last() != (core.Health{Active: true, Problem: ProblemBrowsers}) {
			t.Errorf("%+v", m.last())
		}
	})
}
