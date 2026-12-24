package dns

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"net"
	"net/netip"
	"strings"
	"testing"
	"time"

	"networkguard/contract"
)

func unhex(t *testing.T, s string) []byte {
	t.Helper()
	b, err := hex.DecodeString(strings.ReplaceAll(s, " ", ""))
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func TestVectors(t *testing.T) {
	var v struct {
		Cases []struct {
			Query, Name, Blocked, Reply string
			Type                        uint16
			Error                       bool
		}
	}
	b, _ := contract.Vectors.ReadFile("vectors/dns.json")
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatal(err)
	}
	for _, c := range v.Cases {
		m := unhex(t, c.Query)
		q, err := ParseQuestion(m)
		if (err != nil) != c.Error {
			t.Fatalf("%s: hata %v", c.Query, err)
		}
		if c.Error {
			if r := Reply(m, RcodeFormat); !bytes.Equal(r, unhex(t, c.Reply)) {
				t.Errorf("%s: %x", c.Query, r)
			}
			continue
		}
		if q.Name != c.Name || q.Type != c.Type {
			t.Errorf("%s: %+v", c.Query, q)
		}
		if r := Reply(m, RcodeNXDomain); !bytes.Equal(r, unhex(t, c.Blocked)) {
			t.Errorf("%s: %x", c.Query, r)
		}
	}
}

func query(id uint16, name string) []byte {
	m := binary.BigEndian.AppendUint16(nil, id)
	m = append(m, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0)
	for _, l := range strings.Split(name, ".") {
		m = append(append(m, byte(len(l))), l...)
	}
	return append(m, 0, 0, 1, 0, 1)
}

// upstream olağan sunucunun yerine geçer: her sorguya mark'lı başarılı yanıt.
func upstream(t *testing.T, mark byte, before func(net.PacketConn, net.Addr, []byte)) netip.AddrPort {
	t.Helper()
	p, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := p.LocalAddr().(*net.UDPAddr).AddrPort()
	l, err := net.Listen("tcp", addr.String())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { p.Close(); l.Close() })
	answer := func(q []byte) []byte { return append(Reply(q, 0), mark) }
	go func() {
		b := make([]byte, 2000)
		for {
			n, from, err := p.ReadFrom(b)
			if err != nil {
				return
			}
			if before != nil {
				before(p, from, b[:n])
			}
			_, _ = p.WriteTo(answer(b[:n]), from)
		}
	}()
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			if q, err := readTCP(c); err == nil {
				_ = writeTCP(c, answer(q))
			}
			c.Close()
		}
	}()
	return addr
}

func start(t *testing.T, ups ...netip.AddrPort) *Server {
	t.Helper()
	s, err := Listen("127.0.0.1:0", Options{
		Block:    func(n string) bool { return n == "kapali.com" },
		Upstream: func() []netip.AddrPort { return ups },
	})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan error, 1)
	go func() { done <- s.Run(ctx) }()
	t.Cleanup(func() {
		cancel()
		if err := <-done; err != nil {
			t.Errorf("Run: %v", err)
		}
	})
	return s
}

func ask(t *testing.T, s *Server, network string, q []byte) []byte {
	t.Helper()
	c, err := net.Dial(network, s.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(5 * time.Second))
	if network == "tcp" {
		if err := writeTCP(c, q); err != nil {
			t.Fatal(err)
		}
		r, err := readTCP(c)
		if err != nil {
			t.Fatal(err)
		}
		return r
	}
	_, _ = c.Write(q)
	b := make([]byte, 2000)
	n, err := c.Read(b)
	if err != nil {
		t.Fatal(err)
	}
	return b[:n]
}

func TestServer(t *testing.T) {
	s := start(t, upstream(t, 7, nil))
	for _, network := range []string{"udp", "tcp"} {
		q := query(0x4242, "acik.com")
		if r := ask(t, s, network, q); !bytes.Equal(r, append(Reply(q, 0), 7)) {
			t.Errorf("%s açık site: %x", network, r)
		}
		q = query(0x4243, "KAPALI.com")
		if r := ask(t, s, network, q); !bytes.Equal(r, Reply(q, RcodeNXDomain)) {
			t.Errorf("%s kapalı site: %x", network, r)
		}
	}
}

func TestFallsToNextServer(t *testing.T) {
	dead, _ := net.ListenPacket("udp", "127.0.0.1:0")
	addr := dead.LocalAddr().(*net.UDPAddr).AddrPort()
	dead.Close()
	s := start(t, addr, upstream(t, 9, nil))
	if r := ask(t, s, "udp", query(1, "acik.com")); r[len(r)-1] != 9 {
		t.Errorf("ikinci sunucu: %x", r)
	}
}

func TestNoServer(t *testing.T) {
	s := start(t)
	if r := ask(t, s, "udp", query(1, "acik.com")); r[3]&0xf != RcodeFailure {
		t.Errorf("%x", r)
	}
}

// Kimliği ya da sorusu tutmayan yanıt (sahte ya da geç) alınmaz.
func TestIgnoresForeignReply(t *testing.T) {
	up := upstream(t, 7, func(p net.PacketConn, to net.Addr, q []byte) {
		wrong := append(Reply(q, 0), 66)
		wrong[0] ^= 0xff
		_, _ = p.WriteTo(wrong, to)
		other := append(query(0, "baska.com"), 66)
		copy(other, q[:2])
		other[2] |= 0x80
		_, _ = p.WriteTo(other, to)
	})
	s := start(t, up)
	if r := ask(t, s, "udp", query(1, "acik.com")); r[len(r)-1] != 7 {
		t.Errorf("%x", r)
	}
}

func FuzzParse(f *testing.F) {
	f.Add(query(1, "a.com"))
	f.Fuzz(func(t *testing.T, m []byte) {
		if q, err := ParseQuestion(m); err == nil && q.end > len(m) {
			t.Fatal("sınır dışı")
		}
		_ = Reply(m, RcodeFormat)
	})
}

// Yerleri dolduran bir program ne öteki sorguları ne de motorun denetimini durdurabilir: denetim
// yanıtsız kalırsa motor kuralları bırakır.
func TestFullServerStillAnswers(t *testing.T) {
	s, err := Listen("127.0.0.1:0", Options{
		Block:    func(n string) bool { return n == "kapali.com" },
		Probe:    func(n string) bool { return n == "denetim.internal" },
		Upstream: func() []netip.AddrPort { return nil },
	})
	if err != nil {
		t.Fatal(err)
	}
	go s.Run(t.Context())
	for range maxParallel + 100 {
		c, err := net.Dial("tcp", s.Addr().String())
		if err != nil {
			t.Fatal(err)
		}
		defer c.Close()
	}
	for end := time.Now().Add(5 * time.Second); len(s.tcpSem) < maxTCP; time.Sleep(time.Millisecond) {
		if time.Now().After(end) {
			t.Fatal("TCP yerleri dolmadı")
		}
	}
	q := query(1, "kapali.com")
	if r := ask(t, s, "udp", q); !bytes.Equal(r, Reply(q, RcodeNXDomain)) {
		t.Errorf("TCP doluyken UDP: %x", r)
	}
	for range cap(s.sem) {
		s.sem <- struct{}{}
	}
	q = query(2, "denetim.internal")
	if r := ask(t, s, "udp", q); !bytes.Equal(r, Reply(q, RcodeNXDomain)) {
		t.Errorf("UDP doluyken denetim: %x", r)
	}
	for range cap(s.sem) {
		<-s.sem
	}
}
