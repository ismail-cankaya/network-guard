// Package contract, uzaktan kontrol köprüsü ile motor arasındaki `netguard.*` sözleşmesidir
// (README.md). Zarf, hata kodları ve iki tarafın da sınandığı örnekler buradadır.
package contract

import (
	"embed"
	"encoding/json"
)

const (
	// Version, bu motorun konuştuğu sözleşme sürümüdür; MinVersion desteklediği en eskisi.
	Version    = 1
	MinVersion = 1

	// MaxMessage, tek satırın (mesajın) üst sınırıdır.
	MaxMessage = 1 << 20

	// Pipe, Windows'taki yerel kanaldır; yalnız sistem hizmetleri açabilir.
	Pipe = `\\.\pipe\netguard-engine`

	// AppPipe, Güvenlik ağının kendi uygulamasının Windows'taki yerel kanalıdır; yalnız Yöneticiler
	// açabilir ve arkasında parola denetimi vardır (ADR-0023).
	AppPipe = `\\.\pipe\netguard-app`

	// AppID, kendi uygulamasının yönetici listesindeki kimliğidir. Köprüden gelen istek bunu taşıyamaz.
	AppID = "app"
)

// Vectors, iki tarafın sınandığı örnekler.
//
//go:embed vectors/*.json
var Vectors embed.FS

// Data, motorların ortak listeleri.
//
//go:embed data/*.json
var Data embed.FS

// Metotlar.
const (
	MethodHello          = "netguard.hello"
	MethodDevices        = "netguard.devices"
	MethodPerson         = "netguard.person"
	MethodCheck          = "netguard.check"
	MethodStatus         = "netguard.status"
	MethodRulesGet       = "netguard.rules.get"
	MethodRulesPut       = "netguard.rules.put"
	MethodLogGet         = "netguard.log.get"
	MethodLogClear       = "netguard.log.clear"
	MethodManagersGet    = "netguard.managers.get"
	MethodManagersSet    = "netguard.managers.set"
	MethodManagersRemove = "netguard.managers.remove"
)

// Olaylar.
const (
	EventChanged = "netguard.changed"
	EventAlert   = "netguard.alert"
)

// AlertInactive (EventAlert, "what"): hizmet çalışıyor ama kurallar uygulanamıyor.
const AlertInactive = "inactive"

// AlertTimeZone: cihazın saat dilimi değişti; saat kuralları eskisiyle sürüyor.
const AlertTimeZone = "timezone"

// Hata kodları.
const (
	CodeInvalid   = "invalid"         // istek ya da liste kurallara uymuyor
	CodeUnknown   = "unknown_method"  // motor bu metodu bilmiyor
	CodeForbidden = "forbidden"       // yönetici değil
	CodeProof     = "proof_required"  // parola ya da parmak izi gerekli
	CodeStale     = "stale"           // liste eski; Data.seq cihazdaki
	CodeUpdate    = "update_required" // sözleşme sürümleri uyuşmuyor
	CodeInternal  = "internal"
)

// From, isteği köprüye yapandır. Alanları köprü doldurur; kumandadan geleni kullanmaz.
type From struct {
	// ID eşleşme kimliği; Local ve Bridge isteklerinde boş olabilir.
	ID   string `json:"id,omitempty"`
	Name string `json:"name,omitempty"`
	// Local: cihazın başındaki uygulama.
	Local bool `json:"local,omitempty"`
	// Proof: köprü parolayı ya da parmak izini doğruladı.
	Proof bool `json:"proof,omitempty"`
	// Bridge: köprünün kendi isteği (hello, devices).
	Bridge bool `json:"bridge,omitempty"`
	// App: istek motorun içinden, kendi uygulamasının kapısından geldi. Kanaldan okunmaz.
	App bool `json:"-"`
}

// Error, protokol hatasıdır.
type Error struct {
	Code    string         `json:"code"`
	Message string         `json:"message"`
	Data    map[string]any `json:"data,omitempty"`
}

func (e *Error) Error() string { return e.Code + ": " + e.Message }

// Message, tek satırlık zarftır: istek (Method), yanıt (Result ya da Error) ya da olay (Event).
type Message struct {
	V      int             `json:"v"`
	ID     int64           `json:"id,omitempty"`
	Method string          `json:"method,omitempty"`
	From   *From           `json:"from,omitempty"`
	Params json.RawMessage `json:"params,omitempty"`
	Result json.RawMessage `json:"result,omitempty"`
	Error  *Error          `json:"error,omitempty"`
	Event  string          `json:"event,omitempty"`
	Data   json.RawMessage `json:"data,omitempty"`
}
