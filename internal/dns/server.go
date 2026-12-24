package dns

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/netip"
	"sync"
	"time"
)

const (
	maxParallel = 512 // UDP sorguları
	maxTCP      = 64  // TCP bağlantıları; ayrı sayılır ki açık tutulan bağlantılar UDP'yi durdurmasın
	maxUDP      = 65535
	tcpIdle     = 10 * time.Second
	tryTimeout  = 2 * time.Second
	allTimeout  = 6 * time.Second
)

// Options, yanıtlayıcının bağımlılıklarıdır.
type Options struct {
	// Block: name kapalı. Her sorguda çağrılır.
	Block func(name string) bool
	// Probe: name motorun kendi denetim sorgusu. Sınırlardan önce sorulur: yoğunluk, yönlendirme
	// çalışmıyor sanılıp kurallar bırakılmasın. Hızlı dönmelidir; nil olabilir.
	Probe func(name string) bool
	// Upstream, olağan DNS sunucularıdır; her sorguda çağrılır, önbelleği çağırana kalır.
	Upstream func() []netip.AddrPort
	// Dial testler içindir; nil → net.Dialer.
	Dial func(ctx context.Context, network, addr string) (net.Conn, error)
	Log  *slog.Logger
}

// Server, UDP ve TCP'de aynı adresi dinler.
type Server struct {
	o      Options
	udp    net.PacketConn
	tcp    net.Listener
	sem    chan struct{} // UDP
	tcpSem chan struct{}
	wg     sync.WaitGroup
}

// Listen addr'ı ("127.53.53.53:53") açar.
func Listen(addr string, o Options) (*Server, error) {
	if o.Dial == nil {
		o.Dial = (&net.Dialer{}).DialContext
	}
	if o.Log == nil {
		o.Log = slog.New(slog.DiscardHandler)
	}
	l, err := net.Listen("tcp", addr)
	if err != nil {
		return nil, err
	}
	p, err := net.ListenPacket("udp", l.Addr().String()) // ":0" verildiyse aynı kapı
	if err != nil {
		l.Close()
		return nil, err
	}
	return &Server{o: o, udp: p, tcp: l, sem: make(chan struct{}, maxParallel), tcpSem: make(chan struct{}, maxTCP)}, nil
}

// Addr dinlenen adrestir.
func (s *Server) Addr() netip.AddrPort { return s.tcp.Addr().(*net.TCPAddr).AddrPort() }

// Run ctx bitene kadar yanıtlar; dinleyici kapanırsa hata döner.
func (s *Server) Run(ctx context.Context) error {
	ctx, cancel := context.WithCancel(ctx)
	defer s.wg.Wait()
	defer cancel()
	stop := context.AfterFunc(ctx, func() { s.udp.Close(); s.tcp.Close() })
	defer stop()
	errc := make(chan error, 2)
	go func() { errc <- s.serveUDP(ctx) }()
	go func() { errc <- s.serveTCP(ctx) }()
	err := <-errc
	cancel()
	<-errc
	return err
}

// start işi sınırın içinde başlatır; doluysa sorgu düşer, istemci yeniden sorar.
func (s *Server) start(sem chan struct{}, f func()) bool {
	select {
	case sem <- struct{}{}:
	default:
		return false
	}
	s.wg.Add(1)
	go func() {
		defer func() { <-sem; s.wg.Done() }()
		f()
	}()
	return true
}

func (s *Server) serveUDP(ctx context.Context) error {
	buf := make([]byte, maxUDP)
	for {
		n, from, err := s.udp.ReadFrom(buf)
		if err != nil {
			if ctx.Err() != nil {
				return nil
			}
			var ne net.Error
			if errors.Is(err, net.ErrClosed) || !errors.As(err, &ne) {
				return err
			}
			continue // Windows, kapanan istemci için "bağlantı sıfırlandı" verir
		}
		q := append([]byte(nil), buf[:n]...)
		if r := s.probe(q); r != nil {
			_, _ = s.udp.WriteTo(r, from)
			continue
		}
		s.start(s.sem, func() {
			if r := s.Answer(ctx, q, "udp"); r != nil {
				_, _ = s.udp.WriteTo(r, from)
			}
		})
	}
}

func (s *Server) serveTCP(ctx context.Context) error {
	for {
		c, err := s.tcp.Accept()
		if err != nil {
			if ctx.Err() != nil {
				return nil
			}
			return err
		}
		if !s.start(s.tcpSem, func() {
			defer c.Close()
			defer context.AfterFunc(ctx, func() { c.Close() })()
			for {
				_ = c.SetDeadline(time.Now().Add(tcpIdle))
				q, err := readTCP(c)
				if err != nil {
					return
				}
				r := s.Answer(ctx, q, "tcp")
				if r == nil || writeTCP(c, r) != nil {
					return
				}
			}
		}) {
			c.Close()
		}
	}
}

// probe denetim sorgusunun yanıtıdır; başka sorguda nil.
func (s *Server) probe(q []byte) []byte {
	if s.o.Probe == nil || !isQuery(q) || opcode(q) != 0 {
		return nil
	}
	if x, err := ParseQuestion(q); err != nil || !s.o.Probe(x.Name) {
		return nil
	}
	return Reply(q, RcodeNXDomain)
}

// Answer tek sorguyu yanıtlar; yanıtlanmayacak girdide nil.
func (s *Server) Answer(ctx context.Context, q []byte, network string) []byte {
	if !isQuery(q) {
		return nil
	}
	if opcode(q) != 0 {
		return Reply(q, RcodeNotImpl)
	}
	if r := s.probe(q); r != nil { // TCP'den gelen
		return r
	}
	x, err := ParseQuestion(q)
	if err != nil {
		return Reply(q, RcodeFormat)
	}
	if s.o.Block(x.Name) {
		return Reply(q, RcodeNXDomain)
	}
	r, err := s.forward(ctx, q, network)
	if err != nil {
		s.o.Log.Debug("DNS sunucusu yanıt vermedi", "err", err) // site adı günlüğe yazılmaz
		return Reply(q, RcodeFailure)
	}
	return r
}

var errNoUpstream = errors.New("dns: olağan DNS sunucusu yok")

// forward sunucuları sırayla dener. Kimlik her denemede rastgeledir: sahte yanıt tutturulamasın.
func (s *Server) forward(ctx context.Context, q []byte, network string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, allTimeout)
	defer cancel()
	last := errNoUpstream
	for _, up := range s.o.Upstream() {
		if ctx.Err() != nil {
			break
		}
		m := append([]byte(nil), q...)
		_, _ = rand.Read(m[:2])
		r, err := s.exchange(ctx, up.String(), m, network)
		if err != nil {
			last = err
			continue
		}
		copy(r, q[:2])
		return r, nil
	}
	return nil, last
}

func (s *Server) exchange(ctx context.Context, addr string, m []byte, network string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, tryTimeout)
	defer cancel()
	c, err := s.o.Dial(ctx, network, addr)
	if err != nil {
		return nil, err
	}
	defer c.Close()
	d, _ := ctx.Deadline()
	_ = c.SetDeadline(d)
	if network == "tcp" {
		if err := writeTCP(c, m); err != nil {
			return nil, err
		}
		r, err := readTCP(c)
		if err == nil && !answers(r, m) {
			err = errMessage
		}
		return r, err
	}
	if _, err := c.Write(m); err != nil {
		return nil, err
	}
	buf := make([]byte, maxUDP)
	for {
		n, err := c.Read(buf)
		if err != nil {
			return nil, err
		}
		if answers(buf[:n], m) { // başka bir yanıt: beklemeye devam
			return append([]byte(nil), buf[:n]...), nil
		}
	}
}

func readTCP(r io.Reader) ([]byte, error) {
	var l [2]byte
	if _, err := io.ReadFull(r, l[:]); err != nil {
		return nil, err
	}
	b := make([]byte, binary.BigEndian.Uint16(l[:]))
	_, err := io.ReadFull(r, b)
	return b, err
}

func writeTCP(w io.Writer, m []byte) error {
	b := binary.BigEndian.AppendUint16(make([]byte, 0, len(m)+2), uint16(len(m)))
	_, err := w.Write(append(b, m...))
	return err
}
