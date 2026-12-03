# ADR-0002: 2 paket: `orvo` + `orvo_lint`
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
İlk mimari çok sayıda paket ve modül öneriyordu. Paket sayısı en aza indirildi: kullanıcı tek bir paket ekler, isteğe bağlı modüller ayrı import yollarından gelir.

## Karar
- **Ad: `orvo`.** Hata kodu öneki `OV0xx`, skill öneki `orvo-`.
- **`orvo`** (Flutter paketi): çekirdek, scope, Flutter binding, async, action, ve opsiyonel import yollarında query, collection, persist, restore, history. `extension/devtools/` ve `skills/` de bu pakette.
- **`orvo_lint`** (saf Dart, dev-dependency): analyzer plugin.
- **Ayrı test paketi yok.** Runtime'da `package:test`, `flutter_test` veya `mocktail` bağımlılığı yok. Test yardımcıları bağımlılıksız `orvo/testing.dart` yolunda durur. flutter_riverpod `flutter_test`'i normal bağımlılık olarak aldığı için `dart:io` çekiyor ve web desteğini kaybediyor.
- **Saf Dart çekirdek paketi v1'de yok.** `lib/src/core/` Flutter import etmeden yazılır, ihtiyaç kanıtlanırsa ayrılır ([ADR-0004](0004-core-flutterdan-bagimsiz.md)).

`orvo_lint`'in ayrı paket olmasının gerekçeleri:
1. dart.dev, analyzer plugin'i giriş noktası `lib/main.dart` olan bağımsız bir paket olarak tanımlıyor.
2. Analyzer'a bağlı kod web'de derlenmez. Ana pakete girerse ana paket `platform:web` ve `is:wasm-ready` etiketlerini kaybeder.
3. Analyzer sürüm kilidi runtime kullanıcısına geçmemeli (signals #509/#510).

Kullanıcı `orvo_lint`'i `dev_dependencies`'e eklemek zorunda değil. Kök `analysis_options.yaml`'daki `plugins:` bölümü yeterli. `orvo_lint`'te `example/` olmalı; riverpod_lint bu yüzden dokümantasyon puanının tamamını kaybediyor.
