# ADR-0002: 2 paket: `orvo` + `orvo_lint`
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
İlk mimari 13 paket/modül öneriyordu. Bunun çok fazla olduğu kararlaştırıldı ve en aza indirilmesi istendi. İlk çalışma adı `nova` idi, ama pub.dev'de alınmış (discontinued bir Ethereum kütüphanesi).

Kullanıcı kararı (30.11.2026): "nova gibi tek kelimelik ve okunuşu kolay" bir ad olacak. Saf Dart v1 hedefi değil. Test paketi olmayacak. Dokümantasyon ve README sağlam olacak.

## Karar
- **Ad: `orvo` (01.12.2026 doğrulamasında yüksek riskli çıktı, yeniden değerlendiriliyor; bkz. [doğrulama](../research/2026-12-01-dogrulama.md)).**  Tek kelime, iki hece, kolay okunuyor ve `nova` ile aynı gökyüzü çağrışımını taşıyor. `orvo` ve `orvo_lint` pub.dev'de boş (30.11 ve 01.12.2026'da doğrulandı). Hata kodu öneki `OV0xx`, skill öneki `orvo-`.
- **`orvo`** (Flutter paketi): çekirdek, scope, Flutter binding, async, action, ve opsiyonel import yollarında query, collection, persist, diagnostics. `extension/devtools/` ve `skills/` de bu pakette.
- **`orvo_lint`** (saf Dart, dev-dependency): analyzer plugin.
- **Ayrı test paketi yok** (`orvo_test` yayınlanmaz). Runtime'da `package:test`, `flutter_test` veya `mocktail` bağımlılığı yok. Test yardımcıları gerekirse bağımlılıksız bir `orvo/testing.dart` yolunda durur. flutter_riverpod `flutter_test`'i normal bağımlılık olarak aldığı için `dart:io` çekiyor ve web desteğini kaybediyor ([gap-matrix](../research/gap-matrix.md)). Not: 140/160 puanının sebebi bu değil, statik analizden kaybedilen 20 puan.
- **Saf Dart çekirdek paketi v1'de yok.** `lib/src/core/` Flutter import etmeden yazılır, ihtiyaç kanıtlanırsa 2.x'te ayrılır ([ADR-0004](0004-core-flutterdan-bagimsiz.md)).

`orvo_lint`'in ayrı paket olmasının zorunlu gerekçeleri:
1. dart.dev, analyzer plugin'i giriş noktası `lib/main.dart` olan bağımsız bir paket olarak tanımlıyor.
2. Analyzer'a bağlı kod web'de derlenmez. Ana pakete girerse ana paket `platform:web` ve `is:wasm-ready` etiketlerini kaybeder; 1.0 çıkış kriteri bu etiketleri istiyor. (Düzeltme, 01.12.2026: bu puan kaybettirmez. pana web desteklemeyen pakete platform puanının tamamını, 20/20 verir. riverpod_lint'in 130 ve signals_lint'in 140 puanı dokümantasyon, statik analiz, pubspec ve bağımlılık eksiklerinden geliyor ([doğrulama](../research/verify/araclar.md)).)
3. Analyzer sürüm kilidi runtime kullanıcısına geçmemeli (signals #509/#510). `analysis_server_plugin` 0.3.26, `analyzer` 14.7.0 ve `analyzer_plugin` 0.14.20'yi birebir sürümle sabitliyor.

Kullanıcı `orvo_lint`'i `dev_dependencies`'e eklemek zorunda değil. Kök `analysis_options.yaml`'daki `plugins:` bölümü yeterli; analysis server plugin'i kendisi çözüyor. `orvo_lint`'te `example/` olmalı, riverpod_lint bu yüzden dokümantasyon puanının tamamını kaybediyor.

## Kanıt
- [Ürün yapılandırma raporu](../research/2026-11-30-urun-yapilandirma-raporu.md)
- [İlk isim araştırması ve nihai plan (vega)](../research/2026-11-30-isim-ve-nihai-plan-vega.md)
- [vega risk raporu](../research/verify/isim-vega-riski.md)
- [İsim süreci ve orvo kararı](../research/2026-12-01-isim-orvo.md)

## Açık riskler
- **Ticari marka taraması yapılmadı** (otomatik sorgulanamadı). Yayından önce USPTO, EUIPO, WIPO ve TÜRKPATENT'te elle yapılacak. Bilinen çakışmalar: ORVO adlı bir POS yazılımı (farklı alan); benzer ad "Orva, Inc." ABD'de tescilli, bu yüzden yazım `orvo` olarak korunur.
