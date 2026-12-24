package win

import (
	"bytes"
	"encoding/binary"
	"strconv"
	"strings"
	"sync"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const (
	zoneRoot = `SOFTWARE\Microsoft\Windows NT\CurrentVersion\Time Zones\`
	// noDST adın sonunda: "yaz saatini kendiliğinden ayarla" kapalı.
	noDST = "|nodst"
)

var (
	kernel32        = windows.NewLazySystemDLL("kernel32.dll")
	getDynamicZone  = kernel32.NewProc("GetDynamicTimeZoneInformation")
	toZoneLocalTime = kernel32.NewProc("SystemTimeToTzSpecificLocalTime")
)

// dynamicZone, DYNAMIC_TIME_ZONE_INFORMATION'dır.
type dynamicZone struct {
	windows.Timezoneinformation
	Key      [128]uint16
	Disabled byte
	_        [3]byte
}

// Zones, Windows'un saat dilimleridir (core.Zones). Dilimin kuralları adıyla makinenin kayıt
// defterinden okunur: kullanıcı oraya yazamaz.
type Zones struct {
	mu     sync.Mutex
	zone   string
	minute time.Time
	offset int
}

// Current sistemin dilimidir.
func (z *Zones) Current() string {
	var d dynamicZone
	if r, _, _ := getDynamicZone.Call(uintptr(unsafe.Pointer(&d))); uint32(r) == 0xffffffff { // TIME_ZONE_ID_INVALID
		return ""
	}
	key := windows.UTF16ToString(d.Key[:])
	if d.Disabled != 0 && key != "" {
		if tz, ok := readZone(key, time.Now().UTC().Year()); ok && tz.DaylightDate.Month != 0 {
			key += noDST
		}
	}
	return key
}

// At t'yi zone'un yerel saatiyle verir. Her sorguda çağrılır; fark dakikada bir hesaplanır.
func (z *Zones) At(zone string, t time.Time) (time.Time, bool) {
	z.mu.Lock()
	defer z.mu.Unlock()
	if m := t.Truncate(time.Minute); zone != z.zone || !m.Equal(z.minute) {
		offset, ok := zoneOffset(zone, m)
		if !ok {
			return t, false
		}
		z.zone, z.minute, z.offset = zone, m, offset
	}
	return t.In(time.FixedZone(zone, z.offset)), true
}

func zoneOffset(zone string, t time.Time) (seconds int, ok bool) {
	key, fixed := strings.CutSuffix(zone, noDST)
	t = t.UTC()
	tz, ok := readZone(key, t.Year())
	if !ok {
		return 0, false
	}
	if fixed {
		tz.StandardDate, tz.DaylightDate = windows.Systemtime{}, windows.Systemtime{}
	}
	in := windows.Systemtime{Year: uint16(t.Year()), Month: uint16(t.Month()), Day: uint16(t.Day()),
		Hour: uint16(t.Hour()), Minute: uint16(t.Minute())}
	var out windows.Systemtime
	r, _, _ := toZoneLocalTime.Call(uintptr(unsafe.Pointer(&tz)), uintptr(unsafe.Pointer(&in)), uintptr(unsafe.Pointer(&out)))
	if r == 0 {
		return 0, false
	}
	local := time.Date(int(out.Year), time.Month(out.Month), int(out.Day), int(out.Hour), int(out.Minute), 0, 0, time.UTC)
	return int(local.Sub(t.Truncate(time.Minute)) / time.Second), true
}

// readZone dilimin o yılki kuralını okur.
func readZone(key string, year int) (tz windows.Timezoneinformation, ok bool) {
	if key == "" || strings.ContainsAny(key, `\/`) {
		return tz, false
	}
	b, ok := zoneValue(key+`\Dynamic DST`, strconv.Itoa(year))
	if !ok {
		b, ok = zoneValue(key, "TZI")
	}
	var v struct { // REG_TZI_FORMAT
		Bias, StandardBias, DaylightBias int32
		StandardDate, DaylightDate       windows.Systemtime
	}
	if !ok || binary.Read(bytes.NewReader(b), binary.LittleEndian, &v) != nil {
		return tz, false
	}
	tz.Bias, tz.StandardBias, tz.DaylightBias = v.Bias, v.StandardBias, v.DaylightBias
	tz.StandardDate, tz.DaylightDate = v.StandardDate, v.DaylightDate
	return tz, true
}

func zoneValue(key, name string) ([]byte, bool) {
	k, err := registry.OpenKey(registry.LOCAL_MACHINE, zoneRoot+key, registry.QUERY_VALUE)
	if err != nil {
		return nil, false
	}
	defer k.Close()
	b, _, err := k.GetBinaryValue(name)
	return b, err == nil
}
