package core

import (
	"time"

	"networkguard/contract"
)

const fileZone = "zone.json"

// Zones, sistemin saat dilimleridir.
type Zones interface {
	// Current sistemin şu anki diliminin adıdır; bilinmiyorsa boş.
	Current() string
	// At t'yi verilen dilimin yerel saatiyle verir; dilim bilinmiyorsa false.
	At(zone string, t time.Time) (time.Time, bool)
}

// zonePin, saat kurallarının dilimidir. Cihazın dilimi değişse de kurallar yöneticinin
// koyduğu dilimde kalır (ADR-0014).
type zonePin struct {
	Zone string `json:"zone"`
	// Told yöneticiye bildirilen yeni dilim; her açılışta yeniden bildirilmez.
	Told string `json:"told,omitempty"`
}

// wall kuralların bakacağı yerel saattir. e.mu altında çağrılır.
func (e *Engine) wall() time.Time {
	now := e.o.Now()
	if e.o.Zones != nil && e.zone.Zone != "" {
		if t, ok := e.o.Zones.At(e.zone.Zone, now); ok {
			return t
		}
	}
	return now
}

// syncZone sistemin dilimine bakar; adopt ya da korunacak saat kuralı yoksa onu alır. e.mu
// altında çağrılır.
func (e *Engine) syncZone(adopt bool) (cur string) {
	if e.o.Zones == nil {
		return ""
	}
	next := e.zone
	cur = e.o.Zones.Current()
	if adopt || next.Zone == "" || len(e.list.Schedules) == 0 {
		if _, ok := e.o.Zones.At(cur, e.o.Now()); ok {
			next.Zone = cur
		}
	}
	e.zoneMoved = next.Zone != "" && next.Zone != cur
	if !e.zoneMoved {
		next.Told = ""
	}
	e.setZone(next)
	return cur
}

// setZone e.mu altında çağrılır.
func (e *Engine) setZone(next zonePin) {
	if next == e.zone {
		return
	}
	e.zone = next
	if err := e.f.write(fileZone, next); err != nil {
		e.o.Log.Warn("saat dilimi yazılamadı", "err", err)
	}
}

// checkZone dilim değiştiyse yöneticiye bir kez bildirir.
func (e *Engine) checkZone() {
	e.mu.Lock()
	was := e.zoneMoved
	cur := e.syncZone(false)
	changed := e.zoneMoved != was
	alert := e.zoneMoved && e.zone.Told != cur && len(e.subs) > 0 // köprü yoksa sonra
	if alert {
		e.setZone(zonePin{Zone: e.zone.Zone, Told: cur})
	}
	e.mu.Unlock()
	if alert {
		e.emit(contract.EventAlert, map[string]string{"what": contract.AlertTimeZone})
	}
	if changed {
		e.changed()
	}
}
