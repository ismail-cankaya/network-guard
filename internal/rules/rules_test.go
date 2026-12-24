package rules

import (
	"encoding/json"
	"errors"
	"testing"
	"time"

	"networkguard/contract"
)

func vectors(t *testing.T, file string, v any) {
	t.Helper()
	b, err := contract.Vectors.ReadFile("vectors/" + file)
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(b, v); err != nil {
		t.Fatal(err)
	}
}

func TestDomains(t *testing.T) {
	var v struct{ Cases []struct{ In, Out string } }
	vectors(t, "domains.json", &v)
	for _, c := range v.Cases {
		if got, _ := Normalize(c.In); got != c.Out {
			t.Errorf("%q → %q, beklenen %q", c.In, got, c.Out)
		}
	}
}

func TestDecide(t *testing.T) {
	var v struct {
		Cases []struct {
			Name   string
			List   json.RawMessage
			Now    string
			People []string
			Ask    []struct {
				Name, Reason, Rule string
				Block              bool
			}
		}
	}
	vectors(t, "rules.json", &v)
	for _, c := range v.Cases {
		t.Run(c.Name, func(t *testing.T) {
			l, err := Parse(c.List)
			if err != nil {
				t.Fatal(err)
			}
			now, err := time.ParseInLocation("2006-01-02T15:04:05", c.Now, time.UTC)
			if err != nil {
				t.Fatal(err)
			}
			for _, a := range c.Ask {
				if d := l.Decide(now, c.People, a.Name); d != (Decision{a.Block, a.Reason, a.Rule}) {
					t.Errorf("%s: %+v, beklenen %+v", a.Name, d, a)
				}
			}
		})
	}
}

func TestLists(t *testing.T) {
	var v struct {
		Cases []struct {
			Name, Error string
			In, Out     json.RawMessage
		}
	}
	vectors(t, "lists.json", &v)
	for _, c := range v.Cases {
		l, err := Parse(c.In)
		got := ""
		switch {
		case errors.Is(err, ErrNewer):
			got = contract.CodeUpdate
		case errors.Is(err, ErrInvalid):
			got = contract.CodeInvalid
		case err != nil:
			t.Fatal(err)
		}
		if got != c.Error {
			t.Errorf("%s: hata %q, beklenen %q", c.Name, got, c.Error)
		}
		if c.Out == nil {
			continue
		}
		var want List
		_ = json.Unmarshal(c.Out, &want)
		a, _ := json.Marshal(l)
		b, _ := json.Marshal(want)
		if string(a) != string(b) {
			t.Errorf("%s: %s, beklenen %s", c.Name, a, b)
		}
	}
}
