// Command netguard, Güvenlik ağı motorunun Windows hizmeti ve onu kuran, kaldıran, deneyen komuttur.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"syscall"
	"time"

	"networkguard/contract"
	"networkguard/internal/core"
	"networkguard/internal/rules"
	"networkguard/internal/win"
)

// version derlerken verilir: -ldflags "-X main.version=0.2.0"
var version = "dev"

const (
	platform = "windows"
	maxLog   = 1 << 20
	logName  = "engine.log"

	// exitStopped (app): hizmet kurulu değil ya da kapalı.
	exitStopped = 3

	usage = `Güvenlik ağı

  netguard install              kurar ya da günceller, hizmeti başlatır
  netguard uninstall            kaldırır; kurallar da silinir, internet olağan hâline döner
  netguard restore              hizmeti durdurur, DNS ayarını olağan hâline döndürür; hizmet kurulu kalır
  netguard status               hizmetin ve yönlendirmenin durumu
  netguard try <site> [dakika]  kurmadan dener: siteyi süreyle kapatır, bitince her şeyi geri alır
  netguard version
  netguard state                kurulu sürümü JSON olarak yazar (kendi uygulaması için)
  netguard app                  kendi uygulamasını motora bağlar

Kurma, kaldırma, deneme ve geri döndürme yönetici olarak açılmış pencere ister.
`
)

func main() {
	arg := func(i int) string {
		if len(os.Args) > i {
			return os.Args[i]
		}
		return ""
	}
	console := slog.New(slog.NewTextHandler(os.Stderr, nil))
	var err error
	switch arg(1) {
	case "run":
		err = run()
	case "install":
		if err = win.Install(version, console); err == nil {
			fmt.Println("Kuruldu ve çalışıyor. Yöneticiyi Uzaktan kontrol uygulamasından seçin.")
		}
	case "uninstall":
		if err = win.Uninstall(console); err == nil {
			fmt.Println("Kaldırıldı. İnternet olağan hâliyle çalışıyor.")
		}
	case "restore":
		err = restore(console)
	case "status":
		err = status()
	case "try":
		err = try(arg(2), arg(3))
	case "state":
		installed, running := win.Running()
		s := map[string]any{"wanted": version, "installed": installed, "running": running, "version": win.InstalledVersion()}
		err = json.NewEncoder(os.Stdout).Encode(s)
	case "app":
		if err = win.RelayApp(os.Stdin, os.Stdout); errors.Is(err, win.ErrStopped) {
			os.Exit(exitStopped)
		}
	case "version":
		fmt.Println(version)
	default:
		fmt.Print(usage)
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "Olmadı:", err)
		os.Exit(1)
	}
}

func run() error {
	if !win.Elevated() {
		return win.ErrNotAdmin
	}
	dir, err := win.DataDir()
	if err != nil {
		return err
	}
	if err := win.SecureDir(dir); err != nil {
		return err
	}
	f, err := openLog(filepath.Join(dir, logName))
	if err != nil {
		return err
	}
	defer f.Close()
	log := slog.New(slog.NewTextHandler(f, nil))
	log.Info("başladı", "sürüm", version)
	defer log.Info("durdu")
	return win.RunService(&win.Engine{Pipe: true, Options: core.Options{Dir: dir, Version: version, Platform: platform, Log: log}})
}

// openLog büyüyen günlüğü baştan başlatır; bir önceki kalır.
func openLog(path string) (*os.File, error) {
	if st, err := os.Stat(path); err == nil && st.Size() > maxLog {
		_ = os.Rename(path, path+".old")
	}
	return os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
}

func restore(log *slog.Logger) error {
	if !win.Elevated() {
		return win.ErrNotAdmin
	}
	dir, err := win.DataDir()
	if err != nil {
		return err
	}
	if err := errors.Join(win.StopService(), win.Restore(dir, log)); err != nil {
		return err
	}
	fmt.Println("İnternet olağan hâliyle çalışıyor.")
	if installed, _ := win.Running(); installed {
		fmt.Println("Hizmet kurulu; bilgisayar yeniden başlayınca yine açılır.")
	}
	return nil
}

func status() error {
	installed, running := win.Running()
	word := map[bool]string{true: "evet", false: "hayır"}
	fmt.Println("Kurulu:            ", word[installed])
	fmt.Println("Çalışıyor:         ", word[running])
	fmt.Println("Yönlendirme yazılı:", word[win.NRPT{}.Applied()])
	return nil
}

// try gerçek motoru geçici klasörde, köprüsüz çalıştırır.
func try(site, minutes string) error {
	if !win.Elevated() {
		return win.ErrNotAdmin
	}
	if installed, _ := win.Running(); installed {
		return errors.New("Güvenlik ağı kurulu; önce: netguard uninstall")
	}
	domain, err := rules.Normalize(site)
	if err != nil {
		return errors.New("kullanım: netguard try example.com 2")
	}
	n := 2
	if minutes != "" {
		if n, err = strconv.Atoi(minutes); err != nil || n < 1 || n > 60 {
			return errors.New("süre 1 ile 60 dakika arasında olmalı")
		}
	}
	// Kurulu hizmetin klasörü: deneme yarıda kalırsa "netguard restore" eski ayarı burada bulur.
	dir, err := win.DataDir()
	if err != nil {
		return err
	}
	if err := win.SecureDir(dir); err != nil {
		return err
	}
	if err := win.Restore(dir, slog.New(slog.DiscardHandler)); err != nil {
		return err
	}
	list, err := json.Marshal(rules.List{Seq: 1, Mode: rules.ModeList, Sites: []rules.Site{{Site: domain, Action: rules.ActionBlock}}})
	if err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(dir, "rules.json"), list, 0o600); err != nil {
		return err
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM) // pencerenin kapatılması da
	defer cancel()
	ctx, cancel = context.WithTimeout(ctx, time.Duration(n)*time.Minute)
	defer cancel()
	var last *core.Health
	e := &win.Engine{Options: core.Options{Dir: dir, Version: version, Platform: platform,
		Log: slog.New(slog.NewTextHandler(os.Stderr, nil))},
		Ready: func(h core.Health) {
			if last != nil && *last == h {
				return
			}
			last = &h
			if h.Active {
				fmt.Printf("%s kapalı. %d dakika sürer; bitirmek için Ctrl+C.\n", domain, n)
			}
			if h.Problem != "" {
				fmt.Println("Sorun:", h.Problem)
			}
		}}
	fmt.Println("Deneniyor (sözleşme", strconv.Itoa(contract.Version)+")…")
	err = errors.Join(e.Run(ctx), win.Restore(dir, e.Options.Log))
	if err == nil {
		err = os.RemoveAll(dir)
		fmt.Println("Bitti. DNS ayarı olağan hâlinde.")
	}
	return err
}
