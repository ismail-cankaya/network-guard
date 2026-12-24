package core

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
)

// files, motorun klasöründeki JSON dosyalarıdır. Yazma yarıda kalırsa eski dosya durur.
type files struct{ dir string }

func (f files) read(name string, v any) error {
	b, err := os.ReadFile(filepath.Join(f.dir, name))
	if err != nil {
		return err
	}
	return json.Unmarshal(b, v)
}

func (f files) write(name string, v any) error {
	b, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	t, err := os.CreateTemp(f.dir, name+".*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(t.Name())
	_, err = t.Write(b)
	if err == nil {
		err = t.Sync()
	}
	if cerr := t.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		return err
	}
	return os.Rename(t.Name(), filepath.Join(f.dir, name))
}

// load dosyayı v'ye okur. Dosya yoksa v değişmez; bozuksa kenara alınır ve bad döner.
func (f files) load(name string, v any) (bad bool, err error) {
	err = f.read(name, v)
	if err == nil || errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	var pe *fs.PathError
	if errors.As(err, &pe) { // okunamıyor: dosya yerinde kalsın
		return false, err
	}
	return true, f.aside(name)
}

// aside geçersiz dosyayı kenara alır.
func (f files) aside(name string) error {
	p := filepath.Join(f.dir, name)
	return os.Rename(p, p+".bad")
}
