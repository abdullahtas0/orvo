# Platform sözleşmesi

orvo, Flutter'ın desteklediği bütün hedeflerde birinci sınıf çalışır: **Android, iOS, web (JS), web (Wasm), macOS, Windows, Linux.** "Mobilde çalışıyor, diğerlerinde de büyük ihtimalle çalışır" kabul edilmez. Her davranış her hedefte tanımlı ve testli olmalı ([ADR-0017](adr/0017-platform-sozlesmesi.md)).

Bu sayfadaki Flutter davranışları yerel **Flutter 3.50.0** SDK kaynağından doğrulandı (01.12.2026). Kaynak satırları her bölümde verildi. İşletim sistemi ve tarayıcı davranışları ayrıca işaretlendi.

## 1. Uygulama yaşam döngüsü

Kaynak: `sky_engine/lib/ui/platform_dispatcher.dart:2377-2490` (`AppLifecycleState`), `widgets/app_lifecycle_listener.dart:138-170`.

| Durum | Android | iOS | Web (JS/Wasm) | macOS | Windows / Linux |
|---|---|---|---|---|---|
| `resumed` | ✅ odakta ve görünür | ✅ | ✅ | ✅ | ✅ |
| `inactive` | ✅ görünür, odak yok (split screen, bildirim paneli, telefon araması) | ✅ (app switcher, Touch ID, kontrol merkezi) | ✅ sekme veya pencere odakta değil | ✅ önde değil ama penceresi görünür | ✅ aynı |
| `hidden` | ✅ (`paused`'dan önce sentezlenir) | ✅ (sentezlenir) | ✅ sekme veya pencere görünmüyor | ✅ küçültülmüş veya görünmeyen masaüstünde | ✅ aynı |
| `paused` | ✅ | ✅ | ❌ hiç girilmez | ❌ | ❌ |
| `detached` | ✅ | ✅ | ✅ | ❌ (yalnızca başlangıç varsayılanı) | ❌ |
| `onExitRequested` (iptal edilebilir çıkış) | — | — | — | ✅ | ✅ |

**Tasarıma etkisi:**

1. **Kalıcılaştırma `hidden`'da tetiklenir, `paused` veya `detached`'da değil.** `onPause` ve `onRestart` masaüstünde ve web'de hiç çağrılmaz. `onDetach` yalnızca iOS ve Android'de çağrılır (`app_lifecycle_listener.dart:143,152,169`). "Kapanmadan önce kaydet" mantığı `paused`'a bağlanırsa web ve masaüstünde veri kaybolur. `hidden` ise tek ortak sinyal; Flutter, platformlar arasında tek bir handler yazılabilsin diye mobilde bu durumu bilerek sentezliyor.
2. **Yaşam döngüsünü normalize ederiz.** Çekirdek ham `AppLifecycleState` yerine üç kavram kullanır:
   - **görünür / gizli:** `hidden` sınırı, bütün platformlarda geçerli
   - **odakta / odak dışı:** `inactive` sınırı, bütün platformlarda geçerli
   - **askıya alındı:** `paused`, yalnızca mobil
   Politikalar (duraklat, dönüşte tazele, kalıcılaştır) bu kavramlara bağlanır, platform adlarına değil ([ADR-0012](adr/0012-uygulama-yasam-dongusu-cekirdekte.md)).
3. **Masaüstünde çıkış onayı:** kaydedilmemiş bir mutation varsa `onExitRequested` ile çıkış ertelenebilir. Bu, yalnızca masaüstüne özgü ve opsiyonel bir politikadır.
4. **Arka planda frame çizilmez, ama timer'lar ve future'lar çalışmaya devam eder** (`scheduler/binding.dart:416-429`, gap-matrix). Duraklatma paketin işidir.

## 2. Process death ve state restoration

Kaynak: `services/restoration.dart:55-140`.

| | Android | iOS | Web | macOS / Windows / Linux |
|---|---|---|---|---|
| OS uygulamayı öldürüp geri getirir | ✅ (test: "Don't keep activities") | ✅ (restoration ID gerekir, iOS 14+'ta profile/release modda test edilir) | — | — |
| Restoration verisi uygulamaya yeniden verilir | ✅ | ✅ | ✅ tarayıcı geri/ileri butonunda yeni `rootBucket` | DOĞRULANAMADI (SDK dokümanı masaüstünden bahsetmiyor) |

**Tasarıma etkisi:**
- Restoration verisi küçük tutulmalı ("bazı platformlar boyutu sınırlar"). Buraya veri değil, **kimlik** yazılır: sayfa numarası, seçili ID, filtre. Asıl veri cache'ten ya da persist'ten gelir.
- Veri her değişiklikte proaktif olarak engine'e gönderilir. OS istediğinde senkron olarak hazır olmalı. orvo, restoration'a giden node'ları frame sonunda toplu yazar.
- Web'de `rootBucket` uygulama çalışırken değişebilir (geri/ileri). Dinleyici yeni bucket'a geçmek zorunda. Bunun için ayrı bir test gerekir.
- iOS'ta restoration, native projede bir ayar ister. orvo bunu kuramaz; dokümanda ve hata mesajında açıkça anlatılır.

## 3. Arka plan iş yükü (isolate)

Kaynak: `foundation/constants.dart:95` (`kIsWasm`), ortak bağlam (dart2wasm'de `dart.library.isolate == false`).

| | Android / iOS / macOS / Windows / Linux | Web (JS) | Web (Wasm) |
|---|---|---|---|
| `Isolate.run` | ✅ gerçek paralellik | ❌ | ❌ |
| Flutter `compute` | Isolate'te çalışır | Ana thread'de çalışır | Ana thread'de çalışır |

Ayrım Wasm ile Wasm olmayan arasında değil, **native ile web** arasında. Karar: [ADR-0016](adr/0016-offload-native-ve-web.md).

## 4. Depolama (persist, 1.2)

| | Native | Web |
|---|---|---|
| `dart:io` dosya | ✅ | ❌ (import edilirse paket web puanını kaybeder) |
| Önerilen arka uç | Adaptör (dosya, sqlite, vb.) | Adaptör (IndexedDB / localStorage) |

orvo bir depolama motoru dayatmaz. `persist.dart` bir arayüz ve codec tanımlar. Arka uçlar conditional import ya da kullanıcı adaptörüyle gelir. Ana pakette `dart:io` koşulsuz import edilmez ([INV-41](INVARIANTS.md)).

## 5. Platform davranışları: doğrulanacaklar

Bunlar işletim sistemi ve tarayıcı davranışları. Faz 0'da resmi kaynaklarla doğrulanıp bu tabloya işlenecek:

- [ ] Arka plandaki tarayıcı sekmesinde timer kısıtlaması (throttling): süreler ve tarayıcı farkları
- [ ] iOS'ta arka plana geçince uygulamanın askıya alınana kadar ne kadar süre çalışabildiği
- [ ] Android'de process death sonrası restoration verisinin boyut sınırı
- [ ] Masaüstünde restoration desteği
- [ ] Multi-view: web'de birden çok gömülü view ve masaüstünde çoklu pencere. Scope tek view varsaymamalı (`detached`: "bütün view'lar ayrıldığında")

## 6. Test matrisi (CI)

Her PR'da:

| Hedef | Komut | Kapsam |
|---|---|---|
| Dart VM | `dart test` (core) | Çekirdek değişmez testleri, Flutter'sız |
| Flutter VM | `flutter test` | Widget ve binding testleri |
| Web (JS) | `flutter test --platform chrome` | Aynı testler, dart2js |
| Web (Wasm) | `flutter test --platform chrome --wasm` | Aynı testler, dart2wasm |
| Derleme | `flutter build web --wasm` (örnek uygulama) | Wasm derlemesi kırılmıyor |

Release öncesi (gece veya etiketli sürümde):

| Hedef | Kapsam |
|---|---|
| Android emülatör | Entegrasyon: yaşam döngüsü, "Don't keep activities" ile restoration |
| iOS simülatör | Entegrasyon: yaşam döngüsü, restoration |
| macOS, Windows, Linux | Entegrasyon: `hidden`, `inactive`, çıkış isteği |
| Web (Chrome, Safari, Firefox) | Sekme gizleme, geri/ileri restoration |

Yaşam döngüsü olaylarının platform farkları ayrıca test kiti ile simüle edilir. Böylece her platformun olay sırası birim testte de doğrulanır ([INV-23](INVARIANTS.md)).
