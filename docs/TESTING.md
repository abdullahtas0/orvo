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

### Değişmez başına property testleri (02.12.2026)

| Değişmez | Property testi | Ne üretiliyor |
|---|---|---|
| INV-01, 02, 03, 21 | `test/core/graph_property_test.dart`, `test/api/api_property_test.dart` | Rastgele graf ve yazma betiği, kâhinle karşılaştırma |
| INV-04 | `test/core/invariant_property_test.dart` | Çalışma anında kapanan, rastgele uzunlukta döngü |
| INV-05 | aynı dosya | Rastgele eşitlik (mod n) ve yazma dizisi |
| INV-10..13 (çekirdek) | aynı dosya | Rastgele effect'ler, rastgele hata fırlatanlar, elle çalıştırılan flush'lar |
| INV-10, 11 (widget) | `test/flutter/build_property_test.dart` | Build sırasında yazan rastgele widget ağaçları (40 tohum) |
| INV-20 | `test/core/invariant_property_test.dart` | Dispose sonrası rastgele işlemler |
| INV-22, 30, 31, 32 | `test/api/async_property_test.dart` | Rastgele sırada biten çalışmalar, veri ya da hata, Future okumaları |
| INV-23, 24 | `test/core/invariant_property_test.dart` | Rastgele ham yaşam döngüsü dizileri (atlamalı, sırasız) |
| INV-33, 34 | `test/api/async_property_test.dart` | Rastgele anahtarlarla izleme, bırakma, okuma |
| INV-50, 51 | `test/core/invariant_property_test.dart` | Rastgele hassas node'lar; olaylarda ve snapshot'ta sızıntı yok |
| INV-67 | `test/api/unwatched_async_test.dart` | Rastgele izleme, bırakma, girdi değişikliği, `invalidate` ve okuma; model çalışma sayısını ve okunan değeri tutar |

- **Property'si olmayanlar:** INV-40, 41 ve 42 yapısal kurallar. `test/architecture_test.dart` her dosyayı eksiksiz tarıyor, rastgele girdiye gerek yok. INV-43 bir süreç kuralı: aynı test seti CI'da VM, dart2js ve dart2wasm'da koşuyor.
- **Mutasyonlar:** her yeni property testi, ilgili kural bozulunca başarısız oluyor. Denenen mutasyonlar:
  - flush ilk hatada duruyor;
  - türetilmiş node eşitliğe bakmıyor;
  - `suspended`, `hidden`'dan önce geliyor;
  - eski async sonuçlar uygulanıyor;
  - hata önceki veriyi atıyor;
  - anahtarlı node bırakılmıyor;
  - zamanlayıcı build sırasında flush ediyor;
  - hassas değer gizlenmiyor.
- **Bulunan hata:** INV-20 property testi, dispose edilmiş bir container'da `run`'ın, "asla fırlatmaz" sözleşmesine rağmen `StateError` fırlattığını buldu. Düzeltildi: `run` `null` ile, `runOrThrow` `ActionCancelled(disposed)` ile tamamlanıyor.
- **Derin tarama:** `flutter test test/core test/api --dart-define=ORVO_RUNS=2000` 02.12.2026'da geçti; async testleri bu ayarla 1500 ve 500 tohum koşuyor.

## İsimlendirme

Bir değişmezi doğrulayan testin adı değişmez kimliğiyle başlar: `INV-01: ...`. Böylece hangi kuralın hangi testle korunduğu aranabilir (`grep -rn "INV-01" packages/orvo/test`).

## E2E

Örnek uygulamada `integration_test`:

| Hedef | Komut |
|---|---|
| macOS / Linux / Windows | `flutter test integration_test -d macos` (veya `linux`, `windows`); Linux CI'da `xvfb-run -a` ile |
| iOS simülatör / Android emülatör | `flutter test integration_test -d <cihaz id>` |
| Web | chromedriver 4444 portunda çalışırken: `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart -d web-server --browser-name=chrome --headless` |

CI (`.github/workflows/e2e.yml`): orvo'yu ya da uygulamaları değiştiren her PR'da Linux ve web; `main` değiştiyse her gece, her pazartesi, elle tetiklenince veya PR'da `e2e-full` etiketi varsa Android, iOS, macOS ve Windows da.

**Kapsam:** E2E testi şunları doğruluyor: dokunuşla kaynak, türetilmiş node ve effect üzerinden yeniden çizim (`FrameAwareScheduler`); platform kanalından gelen yaşam döngüsü mesajıyla kaydetme kancası (INV-24). Gerçek işletim sistemi arka plana alma olayları (OS'un kendisinin gönderdiği) otomatik testte üretilemiyor; o senaryolar elle ve cihazda doğrulanıyor.

**Yerelde doğrulananlar (01.12.2026, Flutter 3.50.0):** macOS, iOS simülatör (iPhone 18 Pro, iOS 27), Android emülatör. Web E2E yerelde koşturulmadı (chromedriver kurulu değil), Linux ve Windows yerelde koşturulamaz; bunlar CI'da doğrulanır.

## Kullanıcılar için test kiti (`package:orvo/testing.dart`)

Hiçbir test çerçevesine ve Flutter'a bağlı değil (mimari testi bunu koruyor). `package:test` ve `flutter_test` ile, VM'de ve web'de (dart2js, dart2wasm) çalışır.

| Araç | Ne işe yarar |
|---|---|
| `testContainer(overrides:, clock:, observer:)` | Senkron effect'li container; yazmanın sonucu hemen görünür |
| `FakeClock` | `AsyncData.updatedAt` ve zamana bağlı davranış |
| `settle()` | Bekleyen microtask ve sıfır gecikmeli timer'ların çalışmasına izin verir |
| `record(container, def)` | Bir değerin aldığı bütün değerleri sırayla toplar |
| `EventRecorder` | Gözlemci olaylarını toplar; "bu neden değişti" sorusunu test etmek için |
| `simulateLifecycle(container, LifecycleScript.mobileToBackground)` | Platformların gerçek yaşam döngüsü dizileri (PLATFORMS.md §1) |

Debounce gibi zamanlayıcıya bağlı davranışlar için `package:fake_async` önerilir; orvo'nun kendi testleri de onu kullanıyor.

## CI'da macOS runner kapasitesi

GitHub'ın barındırdığı macOS arm64 runner'larında kapasite sorunu var. 01.12.2026'da iki kez macOS ve iOS E2E işleri hiç başlamadı ("The job was not acquired by Runner of type hosted even after multiple attempts", 0 adım). Bu kodla ilgili değil. Kural:
- Bir iş başlamadan iptal olursa yeniden tetiklenir.
- macOS ve iOS E2E, her sürümden önce yerelde de koşturulur. 01.12.2026 itibarıyla yerelde macOS, iOS simülatör ve Android emülatörde geçiyor.

## DevTools uzantısı

- **Protokol:** `packages/orvo/test/devtools/protocol_test.dart` ayrı bir Dart sürecini `--enable-vm-service` ile başlatıyor ve `vm_service` ile bağlanıyor. Servis uzantılarını ve `orvo:events` akışını DevTools'un kullandığı yoldan test ediyor. `dart` PATH'te olmalı.
- **Uzantı:** `packages/orvo_devtools_extension/test/inspector_test.dart` uzantıyı süreç içinde gerçek `DevToolsBridge`'e bağlıyor. Yanıtlar JSON'a çevrilip geri okunuyor, böylece uygulamanın gönderdiği şeyi uzantının anladığı doğrulanıyor.
- **Derleme:** `extension/devtools/build` commit edilmiyor (44 MB). CI'da derlenip `devtools_extensions validate` ile doğrulanıyor. Yayından önce aynı komut çalıştırılır (`packages/orvo_devtools_extension/README.md`).
- **Elle doğrulama:** örnek uygulamayı debug modda çalıştırıp DevTools'ta orvo sekmesini açmak. Release derlemesindeki boş ekran hatası yalnızca bu yolla bulundu: servis bağlanmadan `serviceManager.service!` okunuyordu. Uzantıda değişiklik yapınca bu adım tekrarlanır.
