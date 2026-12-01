# ADR-0002: 2 paket: `nova_state` + `nova_state_lint`
- Durum: Önerildi (isim kesinleşmedi)
- Tarih: 2026-12-01

## Bağlam
İlk mimari 13 paket/modül öneriyordu. Bunun çok fazla olduğu kararlaştırıldı ve en aza indirilmesi istendi.

## Karar
- **`nova_state`** (Flutter paketi): çekirdek, scope, Flutter binding, async, action, ve opsiyonel import yollarında query, collection, persist, testing, devtools. `extension/devtools/` ve `skills/` de bu pakette.
- **`nova_state_lint`** (saf Dart): analyzer plugin.

Ayrı paketin zorunlu gerekçeleri:
1. dart.dev, analyzer plugin'i giriş noktası `lib/main.dart` olan bağımsız bir paket olarak tanımlıyor.
2. Analyzer'a bağlı paketler web/Wasm puanı alamıyor (riverpod_lint 130/160, signals_lint 140/160). Ana pakete girerse ana paket de 160'ı kaybeder.
3. Analyzer sürüm kilidi runtime kullanıcısına geçmemeli (signals #509/#510).

## Sonuçlar
- Saf Dart çekirdek ayrı paket değil. Gerekirse 2.x'te ayrılır ([ADR-0004](0004-core-flutterdan-bagimsiz.md)).
- `nova` adı pub.dev'de alınmış (discontinued bir Ethereum kütüphanesi). `nova_state` 30.11.2026 itibarıyla boştu.

## Kanıt
[Ürün yapılandırma raporu](../research/2026-11-30-urun-yapilandirma-raporu.md)

## Açık sorular
- İsim: `nova_state` mi, yoksa aramada `nova_*` gürültüsüne takılmayan yeni bir ad mı? Skill önekleri ve verified publisher kurulumu bu karara bağlı.
