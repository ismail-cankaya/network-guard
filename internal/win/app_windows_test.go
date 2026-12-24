package win

import (
	"bufio"
	"bytes"
	"encoding/json"
	"io"
	"os"
	"testing"
	"time"

	"golang.org/x/sys/windows"

	"networkguard/contract"
	"networkguard/internal/core"
	"networkguard/internal/gate"
)

// TestRelayApp uygulamanın satırlarının gerçek kanaldan kapıya gidip geldiğini dener.
func TestRelayApp(t *testing.T) {
	if err := RelayApp(bytes.NewReader(nil), io.Discard); Elevated() && err != ErrStopped {
		t.Fatalf("kanal yokken: %v", err)
	}
	dir := t.TempDir()
	e, err := core.Open(core.Options{Dir: dir, Version: "0.0.0", Platform: "windows"})
	if err != nil {
		t.Fatal(err)
	}
	g, err := gate.Open(e, gate.Options{Dir: dir, Name: "Bu bilgisayar", Iterations: 10})
	if err != nil {
		t.Fatal(err)
	}
	go ServePipe(t.Context(), AppPipe(g, e.Log()))
	u, err := windows.GetCurrentProcessToken().GetTokenUser()
	if err != nil {
		t.Fatal(err)
	}
	// Kanalı açan bu süreç: SYSTEM değilse uygulama parolayı ona yollamamalı.
	if !u.User.Sid.IsWellKnown(windows.WinLocalSystemSid) && Elevated() {
		if err := relayWhenOpen(); err == nil || err == ErrStopped {
			t.Fatalf("SYSTEM olmayan sunucu: %v", err)
		}
	}
	var c *os.File
	for range 50 { // önceki bağlantının yerine yenisi açılana kadar
		if c, err = dialApp(func(windows.Handle) error { return nil }); err == nil {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if err != nil {
		t.Fatal(err)
	}
	in, toRelay := io.Pipe()
	fromRelay, out := io.Pipe()
	done := make(chan error, 1)
	go func() { done <- relay(c, in, out) }()
	lines := bufio.NewReader(fromRelay)
	for _, q := range []string{`{"v":1,"id":1,"method":"netguard.password","params":{"password":"1234"}}`, `{"v":1,"id":2,"method":"netguard.rules.get"}`} {
		if _, err := io.WriteString(toRelay, q+"\n"); err != nil {
			t.Fatal(err)
		}
		var m contract.Message
		for m.ID == 0 { // olaylar
			l, err := lines.ReadString('\n')
			if m = (contract.Message{}); err != nil || json.Unmarshal([]byte(l), &m) != nil || m.Error != nil {
				t.Fatalf("%s %v", l, err)
			}
		}
	}
	toRelay.Close()
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		t.Fatal("girdi kapanınca bitmedi")
	}
}

// relayWhenOpen kanal açılana kadar bekler.
func relayWhenOpen() error {
	var err error
	for range 50 {
		if err = RelayApp(bytes.NewReader(nil), io.Discard); err != ErrStopped {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	return err
}
