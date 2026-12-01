# ADR-0002: 2 paket: `vega` + `vega_lint`
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
İlk mimari 13 paket/modül öneriyordu. Bunun çok fazla olduğu kararlaştırıldı ve en aza indirilmesi istendi. İlk çalışma adı `nova` idi, ama pub.dev'de alınmış (discontinued bir Ethereum kütüphanesi).

Kullanıcı kararı (30.11.2026): "nova gibi tek kelimelik ve okunuşu kolay" bir ad olacak. Saf Dart v1 hedefi değil. Test paketi olmayacak. Dokümantasyon ve README sağlam olacak.

## Karar
- **Ad: `vega`.** Tek kelime, iki hece, kolay okunuyor ve `nova` ile aynı gökyüzü çağrışımını taşıyor. `vega` ve `vega_lint` pub.dev'de boş (30.11 ve 01.12.2026'da doğrulandı). Hata kodu öneki `VG0xx`, skill öneki `vega-`.
- **`vega`** (Flutter paketi): çekirdek, scope, Flutter binding, async, action, ve opsiyonel import yollarında query, collection, persist, diagnostics. `extension/devtools/` ve `skills/` de bu pakette.
- **`vega_lint`** (saf Dart, dev-dependency): analyzer plugin.
- **Ayrı test paketi yok** (`vega_test` yayınlanmaz). Runtime'da `package:test`, `flutter_test` veya `mocktail` bağımlılığı yok. Test yardımcıları gerekirse bağımlılıksız bir `vega/testing.dart` yolunda durur. flutter_riverpod'un 140/160'ta kalmasının ve web uyumsuz sayılmasının sebebi `flutter_test`'i normal bağımlılık olarak alması ([gap-matrix](../research/gap-matrix.md)).
- **Saf Dart çekirdek paketi v1'de yok.** `lib/src/core/` Flutter import etmeden yazılır, ihtiyaç kanıtlanırsa 2.x'te ayrılır ([ADR-0004](0004-core-flutterdan-bagimsiz.md)).

`vega_lint`'in ayrı paket olmasının zorunlu gerekçeleri:
1. dart.dev, analyzer plugin'i giriş noktası `lib/main.dart` olan bağımsız bir paket olarak tanımlıyor.
2. Analyzer'a bağlı paketler web/Wasm puanı alamıyor (riverpod_lint 130/160, signals_lint 140/160). Ana pakete girerse ana paket de 160'ı kaybeder.
3. Analyzer sürüm kilidi runtime kullanıcısına geçmemeli (signals #509/#510).

## Kanıt
- [Ürün yapılandırma raporu](../research/2026-11-30-urun-yapilandirma-raporu.md)
- [İsim araştırması ve nihai plan](../research/2026-11-30-isim-ve-nihai-plan-vega.md)

## Açık riskler
- **Ticari marka taraması yapılmadı.** "Vega" başka alanlarda da kullanılan bir ad (ör. Vega görselleştirme grameri, AMD Radeon Vega). Yayından önce kontrol edilmeli. Yedek adlar (pub.dev'de 30.11.2026 itibarıyla boş): `braid`, `strand`, `rill`, `fluxion`, `axis`, `pivot`.
