/// Ekranların dili (ADR-0025). Uygulama açılırken ve dil değişince verir; varsayılan Türkçe.
enum GuardLanguage { tr, en }

GuardLanguage guardLanguage = GuardLanguage.tr;

/// Metnin seçili dildekisi.
String tx(String tr, String en) => guardLanguage == GuardLanguage.en ? en : tr;
