package core

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"sync"

	"networkguard/contract"
)

// Serve bir köprü bağlantısını yanıtlar: satır başına bir JSON zarfı. Bağlantı kapanınca döner.
func (e *Engine) Serve(ctx context.Context, c io.ReadWriteCloser) { e.ServeWith(ctx, c, e.Handle) }

// ServeWith istekleri handle ile yanıtlar; olaylar yine motordandır.
func (e *Engine) ServeWith(ctx context.Context, c io.ReadWriteCloser, handle func(contract.Message) contract.Message) {
	defer c.Close()
	defer context.AfterFunc(ctx, func() { c.Close() })()
	var mu sync.Mutex
	send := func(m contract.Message) {
		b, err := json.Marshal(m)
		if err != nil {
			return
		}
		mu.Lock()
		defer mu.Unlock()
		if _, err := c.Write(append(b, '\n')); err != nil {
			c.Close()
		}
	}
	events := make(chan contract.Message, 64)
	defer e.Subscribe(func(m contract.Message) {
		select {
		case events <- m:
		default: // köprü okumuyor; durumu yeniden sorunca öğrenir
		}
	})()
	done := make(chan struct{})
	defer close(done)
	go func() {
		for {
			select {
			case m := <-events:
				send(m)
			case <-done:
				return
			}
		}
	}()
	sc := bufio.NewScanner(c)
	sc.Buffer(make([]byte, 0, 4096), contract.MaxMessage)
	for sc.Scan() {
		var m contract.Message
		if err := json.Unmarshal(sc.Bytes(), &m); err != nil || m.Method == "" {
			send(contract.Message{V: contract.Version, ID: m.ID, Error: fail(contract.CodeInvalid, "mesaj çözülemedi")})
			continue
		}
		send(handle(m))
	}
}
