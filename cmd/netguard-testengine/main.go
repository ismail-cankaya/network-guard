// Command netguard-testengine, motorun çekirdeğini sisteme dokunmadan bir TCP adresinde açar.
// Köprünün ve ekranların birlikte çalışma sınamaları içindir; kurulum dosyasına girmez.
//
//	netguard-testengine --data <klasör> [--listen 127.0.0.1:0] [--app]
//
// --app: köprünün değil, kendi uygulamasının kapısı.
//
// Hazır olunca adresi tek satır yazar; stdin kapanınca durur.
package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"

	"networkguard/internal/core"
	"networkguard/internal/gate"
)

func main() {
	data := flag.String("data", "", "veri klasörü (zorunlu)")
	listen := flag.String("listen", "127.0.0.1:0", "yalnız bu bilgisayarın içi")
	app := flag.Bool("app", false, "kendi uygulamasının kapısı")
	flag.Parse()
	if *data == "" {
		flag.Usage()
		os.Exit(2)
	}
	if err := run(*data, *listen, *app); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(data, listen string, app bool) error {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	var e *core.Engine
	e, err := core.Open(core.Options{Dir: data, Version: "0.0.0-test", Platform: "test",
		Log:          slog.New(slog.NewTextHandler(os.Stderr, nil)),
		RulesChanged: func() { e.SetHealth(core.Health{Active: true}) }})
	if err != nil {
		return err
	}
	e.SetHealth(core.Health{Active: true})
	serve := e.Serve
	if app {
		g, err := gate.Open(e, gate.Options{Dir: data, Name: "Bu cihaz"})
		if err != nil {
			return err
		}
		serve = g.Serve
	}
	l, err := net.Listen("tcp", listen)
	if err != nil {
		return err
	}
	if !l.Addr().(*net.TCPAddr).IP.IsLoopback() {
		return fmt.Errorf("yalnız 127.0.0.1 dinlenebilir")
	}
	context.AfterFunc(ctx, func() { l.Close() })
	go func() { _, _ = io.Copy(io.Discard, os.Stdin); cancel() }()
	fmt.Println(l.Addr())
	for {
		c, err := l.Accept()
		if err != nil {
			return nil
		}
		go serve(ctx, c)
	}
}
