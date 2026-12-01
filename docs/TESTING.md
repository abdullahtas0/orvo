# Test kuralları

## Katmanlar

| Katman | Nerede | Ne doğrular |
|---|---|---|
| Mimari koruma | `packages/orvo/test/architecture_test.dart` | INV-40/41/42, `dart.library.html` yasağı. Kaynak ağacını okur, yalnızca VM'de koşar |
| Birim ve senaryo | `packages/orvo/test/` | Tek tek davranışlar, bilinen regresyon senaryoları (ör. riverpod #4808) |
| Property-based | `packages/orvo/test/` + `test/support/` | Değişmezlerin rastgele graflarda korunması |
| E2E | `packages/orvo/example/integration_test/` | Örnek uygulamanın gerçek hedeflerde çalışması |

## Derleyici kapsamı

Web'de üç derleyici var. Hiçbir tek komut üçünü birden kapsamıyor:

| Komut | Derleyici | Kapsam |
|---|---|---|
| `flutter test` | Dart VM | Bütün testler |
| `flutter test --platform chrome` | **DDC** (geliştirme derleyicisi) | Bütün testler. `flutter test` web'de dart2js kullanamaz (flutter_tools `web_test_compiler.dart:125`) |
| `flutter test --platform chrome --wasm` | dart2wasm | Bütün testler |
| `dart test -p chrome -c dart2js --exclude-tags flutter` | **dart2js** (üretim web derleyicisi) | Flutter'a bağlı olmayan testler |
| `dart test -p chrome -c dart2wasm --exclude-tags flutter` | dart2wasm | Flutter'a bağlı olmayan testler |

**Kural:** Flutter engine'i gerektiren her test dosyası `@Tags(['flutter'])` ile işaretlenir (bkz. `packages/orvo/dart_test.yaml`). Çekirdek testleri `package:test` kullanır ve Flutter'a bağlanmaz; böylece dart2js altında da koşar.

**Neden önemli:** F0.2'de `1 << 32` ifadesi VM ve Wasm'da 4294967296, web'de (JS) ise 0 çıktı ve 8 testi kırdı. Web'de Dart'ın bitsel işlemleri 32 bitle sınırlı. 2^32 gibi değerler kaydırmayla değil, sabit olarak yazılır (`0x100000000`).

## Property-based testler

- Üretici: `test/support/graph_gen.dart`. Referans değerlendirici ("kâhin"): `test/support/graph_spec.dart` içindeki `Oracle`. Çekirdek testleri aynı grafı gerçek uygulamayla kurar ve her gözlemlenebilir değeri kâhinle karşılaştırır.
- Rastgelelik: `test/support/seeded_random.dart` (`SeededRandom`, xorshift32). Aynı tohum VM, dart2js ve dart2wasm'da aynı diziyi üretir; bu bir altın testle sabitlenmiştir. `dart:math` `Random` kullanılmaz.
- Koşucu: `test/support/property.dart`. Varsayılan 200 tohum. Bir hata, tohumu ve yeniden üretme komutunu yazar:

  ```
  flutter test --dart-define=ORVO_SEED=1234 --dart-define=ORVO_RUNS=1
  ```

  `--dart-define` `flutter test` altında VM, DDC ve dart2wasm'da çalışır (`Platform.environment` ise `dart:io` ister).
- **Sınırlama:** `dart test` `--dart-define` desteklemiyor (`package:test`'te derleyiciye argüman geçirme yolu yok). dart2js ve dart2wasm koşuları bu yüzden varsayılan tohum sayısını kullanır. Derin tarama VM'de yapılır: `flutter test test/core --dart-define=ORVO_RUNS=5000`.

## İsimlendirme

Bir değişmezi doğrulayan testin adı değişmez kimliğiyle başlar: `INV-01: ...`. Böylece hangi kuralın hangi testle korunduğu aranabilir (`grep -rn "INV-01" packages/orvo/test`).

## E2E

Örnek uygulamada `integration_test`:

| Hedef | Komut |
|---|---|
| macOS / Linux / Windows | `flutter test integration_test -d macos` (veya `linux`, `windows`); Linux CI'da `xvfb-run -a` ile |
| iOS simülatör / Android emülatör | `flutter test integration_test -d <cihaz id>` |
| Web | chromedriver 4444 portunda çalışırken: `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart -d web-server --browser-name=chrome --headless` |

CI (`.github/workflows/e2e.yml`): her PR'da Linux ve web; her gece, elle tetiklenince veya PR'da `e2e-full` etiketi varsa Android, iOS, macOS ve Windows da.

**Şu anki kapsam (dürüst not):** orvo'nun henüz bir API'si yok. Bu yüzden E2E testi şimdilik uygulamanın açılıp ilk kareyi çizdiğini doğruluyor. orvo'yu kullanan senaryolar (state güncellemesi, yaşam döngüsü, kalıcılık) F0.3'ten itibaren eklenecek.

**Yerelde doğrulananlar (01.12.2026, Flutter 3.50.0):** macOS, iOS simülatör (iPhone 18 Pro, iOS 27), Android emülatör. Web E2E yerelde koşturulmadı (chromedriver kurulu değil), Linux ve Windows yerelde koşturulamaz; bunlar CI'da doğrulanır.
