# Platform sözleşmesi

Paket, Flutter'ın desteklediği bütün hedeflerde birinci sınıf çalışır: **Android, iOS, web (JS), web (Wasm), macOS, Windows, Linux.** "Mobilde çalışıyor, diğerlerinde de büyük ihtimalle çalışır" kabul edilmez. Her davranış her hedefte tanımlı ve testli olmalı ([ADR-0017](adr/0017-platform-sozlesmesi.md)).

**Doğrulama:** 01.12.2026'da yerel Flutter 3.50.0 SDK'sının framework ve engine kaynağından (`engine/src/flutter`, embedder'lar dahil) ve resmi Android, Apple, MDN ve Chrome dokümanlarından doğrulandı. Kısaltmalar: `FL` = `packages/flutter/lib/src`, `ENG` = `engine/src/flutter`.

## 1. Uygulama yaşam döngüsü

Kaynak: `sky_engine/lib/ui/platform_dispatcher.dart:2376-2490` (`AppLifecycleState`), `FL/widgets/app_lifecycle_listener.dart`, `FL/services/binding.dart:313-345` (ara durumların sentezi), web için `ENG/lib/web_ui/lib/src/engine/platform_dispatcher/app_lifecycle_state.dart`.

| Durum | Android | iOS | Web (JS/Wasm) | macOS | Windows / Linux |
|---|---|---|---|---|---|
| `resumed` | ✅ odakta ve görünür | ✅ | ✅ (başlangıç durumu, bkz. not 1) | ✅ | ✅ |
| `inactive` | ✅ görünür, odak yok (split screen, bildirim paneli, telefon araması) | ✅ (app switcher, Touch ID, kontrol merkezi) | ✅ sekme veya pencere odakta değil (`blur`) | ✅ önde değil ama penceresi görünür | ✅ aynı |
| `hidden` | ✅ (`paused`'dan önce sentezlenir) | ✅ (sentezlenir) | ✅ sekme görünmüyor (`visibilitychange`) | ✅ küçültülmüş veya görünmeyen masaüstünde | ✅ aynı |
| `paused` | ✅ | ✅ | 🟡 engine göndermez; yalnızca multi-view'da son view kaldırılınca framework `detached`'dan önce sentezler | ❌ | ❌ |
| `detached` | ✅ | ✅ | 🟡 yalnızca multi-view'da bütün view'lar kaldırılınca. **Sekme kapanması `detached` üretmez** | ❌ | ❌ |
| `onExitRequested` (iptal edilebilir çıkış) | — | — | — | ✅ (Quit veya son pencere) | ✅ Windows: yalnızca sürecin son penceresi kapanırken; Linux: GTK `delete-event` |

**Notlar:**
1. **Web başlangıç durumu yanlış olabilir.** Web engine `resumed` ile başlar ve açılışta `document.visibilityState`'i okumaz. Sayfa arka plan sekmesinde açılırsa durum, ilk `visibilitychange` olayına kadar yanlış biçimde `resumed` kalır. Paketimiz açılışta gerçek görünürlüğü ayrıca kontrol etmeli.
2. **Web'in dinlediği olaylar:** yalnızca `focus`, `blur`, `visibilitychange` ve view sayısı değişiklikleri. `pagehide`, `beforeunload` ve `freeze` dinlenmiyor. JS ve Wasm aynı `web_ui` kodunu kullanır, iki hedef arasında fark yok.
3. **Doküman çelişkisi:** `AppLifecycleListener.onDetach`'in dokümanı "yalnızca iOS ve Android" diyor, ama kodda platform kontrolü yok. Web multi-view'da da çağrılıyor (`app_lifecycle_listener.dart:166-170` ile `:262-267`). Benzer şekilde `services/binding.dart:477` çıkış isteği için "yalnızca macOS ve Linux" diyor, oysa Windows engine'i de destekliyor. İki doküman da eskimiş.
4. **macOS çıkış isteği:** Dart tarafı hazır olmadan gelen istek iptal edilemez (`required`) hâle gelir.
5. **Framework uyarısı:** çıkış isteği için "Do not rely on this function as a place to save critical data" (`services/binding.dart:464-475`). Kalıcılaştırma `onExitRequested`'e bağlanmaz.

**Tasarıma etkisi:**

1. **Kalıcılaştırma `hidden`'a geçişte başlar, senkron olarak.** `paused` ve `detached` web ve masaüstünde gelmez (web'de yalnızca multi-view özel durumunda gelir), çıkış isteği de güvenilir değil. Web'de de son güvenilir olay `visibilitychange` → hidden. `pagehide`, `beforeunload` ve `unload` mobilde güvenilmez (Chrome Page Lifecycle, MDN).
2. **Yaşam döngüsü normalize edilir.** Çekirdek ham `AppLifecycleState` yerine üç kavram kullanır:
   - **görünür / gizli:** `hidden` sınırı, bütün platformlarda
   - **odakta / odak dışı:** `inactive` sınırı, bütün platformlarda
   - **askıya alındı:** `paused`, pratikte yalnızca mobil
   Politikalar (duraklat, dönüşte tazele, kalıcılaştır) bu kavramlara bağlanır, platform adlarına değil ([ADR-0012](adr/0012-uygulama-yasam-dongusu-cekirdekte.md)).
3. **Masaüstünde çıkış onayı opsiyoneldir.** Kaydedilmemiş bir mutation varken `onExitRequested` ile çıkış ertelenebilir. Ama veri bu olaya güvenilerek kaydedilmez.
4. **Arka planda zamanlanmış işe güvenilmez.** Flutter arka planda frame çizmez (`FL/scheduler/binding.dart:416-429`). Timer'ları ve future'ları Flutter durdurmaz, ama işletim sistemi ve tarayıcı süreci askıya alır ya da timer'ları kısar (bkz. §5). Polling ve "dönüşte tazele" politikaları zamanlayıcıya değil, `hidden → resumed` geçişine bağlanır.
5. **Masaüstünde küçültülmüş pencerede rebuild durur.** Bu beklenen davranış (flutter/flutter#178198). "State güncellendi ama UI çizilmedi" durumu masaüstünde normaldir, dokümanda ve testlerde belirtilir.

## 2. Process death ve state restoration

Kaynak: `FL/services/restoration.dart`, `FL/services/system_channels.dart:478`, engine embedder'ları.

| | Android | iOS | Web | macOS / Windows / Linux |
|---|---|---|---|---|
| Restoration | ✅ | ✅ | ❌ **desteklenmiyor** | ❌ **desteklenmiyor** |
| Neden | `RestorationChannel.java` | `FlutterEngine.mm` | Web engine `flutter/restoration` kanalını uygulamıyor, `rootBucket` `null` döner. flutter/flutter#187707 (açık): "state restoration is not supported in Flutter web yet"; #65777 (2020'den beri açık) | Embedder'larda kanal yok, `rootBucket` `null` |
| Nasıl test edilir | "Don't keep activities" ayarı | iOS 14+'ta profile/release modda | — | — |

`restoration.dart`'taki "tarayıcının geri/ileri butonu" cümlesi yalnızca bir örnek senaryo. Web'de uygulanmış değil. macOS şablonundaki `applicationSupportsSecureRestorableState` ise AppKit'in pencere restoration'ı, Flutter'ın `RestorationManager`'ı ile ilgisi yok.

**Boyut ve depolama:**
- **Android:** Flutter, restoration verisini Bundle içinde `"framework"` anahtarıyla byte dizisi olarak saklar. Binder tamponu süreç başına **1 MB** ve süreçte paylaşımlı. Android dokümanı kaydedilen state için **50 KB**'ın altını öneriyor ([Parcelables and bundles](https://developer.android.com/guide/components/activities/parcelables-and-bundles)).
- **iOS:** UIScene yolunda veri `NSUserActivity` içine, uygulama paketinin değişiklik zamanıyla birlikte yazılıyor (`FlutterSceneLifeCycle.mm:353-377`). Uygulama güncellenince eski verinin yok sayıldığı muhtemel; okuma tarafı DOĞRULANAMADI.

**Tasarıma etkisi:**
- **Restoration yalnızca Android ve iOS özelliğidir.** Diğer hedeflerde `rootBucket` `null` gelir ve paket bunu hatasız karşılar. "Restoration kapalı" durumu web ve masaüstünde test edilir.
- Restoration'a veri değil, **kimlik** yazılır: sayfa numarası, seçili ID, filtre. Asıl veri cache'ten veya persist'ten gelir. Paket restoration verisi için bir bütçe uygular (Android için 50 KB'ın altı) ve aşılırsa debug modda uyarır.
- Veri her değişiklikte proaktif olarak engine'e gönderilir; OS istediğinde senkron hazır olmalı. Paket, restoration'a giden node'ları frame sonunda toplu yazar.
- `RestorationMixin` bir widget `State`'ine bağlıdır, ama `RestorationManager.rootBucket` ve `RestorationBucket` widget'sız da kullanılabilir. Paket, bucket'ı doğrudan sahiplenir.
- iOS'ta restoration native projede bir ayar ister. Paket bunu kuramaz; dokümanda ve hata mesajında anlatılır.

## 3. Arka plan iş yükü (isolate)

Kaynak: `FL/foundation/constants.dart:95` (`kIsWasm`, const), conditional import değerleri yerel olarak doğrulandı.

| | Native (Android, iOS, macOS, Windows, Linux) | Web (JS) | Web (Wasm) |
|---|---|---|---|
| `Isolate.run` | ✅ gerçek paralellik | ❌ | ❌ |
| Flutter `compute` | Isolate'te | Ana thread'de | Ana thread'de |
| `TransferableTypedData` | ✅ | ❌ | ❌ (`UnsupportedError`) |

Conditional import değerleri (VM / dart2js / dart2wasm):

| Koşul | VM | dart2js | dart2wasm |
|---|---|---|---|
| `dart.library.io` | true | false | false |
| `dart.library.isolate` | true | false | false |
| `dart.library.js_interop` | false | true | true |
| `dart.library.html` | false | true | **false** |

Kural: varsayılan dosya + `if (dart.library.io)` / `if (dart.library.js_interop)`. **`dart.library.html` asla kullanılmaz:** dart2wasm'de false döner ve pana bunu Wasm uyumluluğunda reddeder.

Ayrım Wasm ile Wasm olmayan arasında değil, **native ile web** arasında. Karar: [ADR-0016](adr/0016-offload-native-ve-web.md).

## 4. Diğer platform sinyalleri

### Bellek baskısı (`didHaveMemoryPressure`)

| Android | iOS | Web | Masaüstü |
|---|---|---|---|
| ✅, ama aşağıdaki nota bakın | ✅ (`UIApplicationDidReceiveMemoryWarningNotification`) | ❌ | ❌ |

Android'de Flutter, `onTrimMemory` seviyesi 10 (`TRIM_MEMORY_RUNNING_LOW`) ve üstündeyse sinyal gönderir. API 34'ten beri uygulamalara yalnızca 20 (`UI_HIDDEN`) ve 40 (`BACKGROUND`) seviyeleri bildiriliyor ([ComponentCallbacks2](https://developer.android.com/reference/android/content/ComponentCallbacks2)). Bu yüzden Android'de `didHaveMemoryPressure` **her arka plana geçişte de** tetiklenir. Bu sonuç kaynak koddan ve sabitlerden çıkarıldı, cihazda doğrulanacak.

**Tasarıma etkisi:** cache sınırları (LRU veya boyut) bu sinyalden bağımsız çalışır. Sinyal yalnızca ek bir boşaltma ipucudur.

### Bağlantı (connectivity)

Flutter çekirdeğinde bağlantı API'si yok. Web'de `navigator.onLine` güvenilmez: LAN bağlantısı internet olmasa da "online" sayılır, Chrome Linux'ta her zaman true döner ([MDN](https://developer.mozilla.org/en-US/docs/Web/API/Navigator/onLine)). Network Information API yalnızca Chromium'da var.

**Tasarıma etkisi:** çekirdek bir `ConnectivitySource` arayüzü tanımlar, uygulaması plugin veya kullanıcı adaptörüyle gelir. "Online" sinyali yalnızca bir ipucudur; yeniden deneme ve tazeleme kararı gerçek istek hatasına dayanır. "Offline'da sorguyu durdur" varsayılan olarak kapalıdır.

### Çoklu view ve çoklu pencere

- **Web:** `multiViewEnabled` stabil ve dokümante. View'lar JS'ten eklenip kaldırılır, `runApp` yerine `runWidget` kullanılır ([embedding](https://docs.flutter.dev/platform-integration/web/embedding-flutter-web)).
- **Masaüstü çoklu pencere:** Flutter 3.50'de yalnızca master kanalında, bir feature flag arkasında, "production'da kullanmayın" notuyla (flutter/flutter#177586, #30701).
- **Yaşam döngüsü:** uygulama için tek bir durum var. Windows ve macOS bütün pencerelerini tek duruma birleştiriyor; Linux'un nasıl birleştirdiği DOĞRULANAMADI.

**Tasarıma etkisi:** scope tek bir view varsaymaz. Yaşam döngüsü uygulama düzeyindedir, view düzeyinde değil.

## 5. İşletim sistemi ve tarayıcı davranışları

| Konu | Davranış | Kaynak |
|---|---|---|
| Chrome, gizli sekme | Timer'lar saniyede bir kontrol edilir. 5 dakika gizli kaldıktan sonra zincirleme timer'lar (5 ve üzeri) dakikada bire iner; koşul: sayfa 30 saniyedir sessiz ve WebRTC kullanılmıyor | [Chrome timer throttling](https://developer.chrome.com/blog/timer-throttling-in-chrome-88) |
| Firefox, gizli sekme | Masaüstünde en az 1 saniye, Android'de 15 dakika | [MDN setTimeout](https://developer.mozilla.org/en-US/docs/Web/API/Window/setTimeout) |
| Safari, gizli sekme | Timer'lar 1 saniyeye yuvarlanır; iOS gizli sekmeleri fırsat buldukça tamamen askıya alır. Güncel Safari aralıkları DOĞRULANAMADI | [WebKit #98474](https://bugs.webkit.org/show_bug.cgi?id=98474), [WebKit blog](https://webkit.org/blog/8970/how-web-content-can-affect-power-usage/) |
| `requestAnimationFrame` | Gizli sekmede durur | [MDN](https://developer.mozilla.org/en-US/docs/Web/API/Window/requestAnimationFrame) |
| Chrome freeze/discard | Gizli sekme dondurulabilir (timer ve fetch callback'leri çalışmaz) veya atılabilir. `freeze`, `resume`, `wasDiscarded` yalnızca Chrome'da. Flutter bunları dinlemiyor | [Page Lifecycle API](https://developer.chrome.com/docs/web-platform/page-lifecycle-api) |
| iOS arka plan | `applicationDidEnterBackground`'da yaklaşık 5 saniye, sonra kısa sürede askıya alınma. `beginBackgroundTask` ek süre verir, ama sabit bir limit yayımlanmıyor (`backgroundTimeRemaining` ile okunur). Dart timer'larının askıda durduğu bundan çıkıyor ama Flutter kaynağı bunu doğrudan söylemiyor: DOĞRULANAMADI | [Apple](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time) |
| Android arka plan | OEM pil optimizasyonlarında periyodik timer'ların 1,5–2 dakika sonra durduğu raporlanmış (flutter/flutter#94094, açık bug raporu, resmi davranış değil) | flutter/flutter#94094 |
| Safari ve Firefox'ta Wasm | Flutter 3.50'de `--wasm` derlemesi Safari 26.2+ ve Firefox 147+'da varsayılan olarak JS'e düşer; `wasmAllowList` açılmadıkça Wasm çalışmaz | Flutter 3.50 `flutter build web --wasm` |

**Tasarıma etkisi:** web persist adaptörü IndexedDB bağlantılarını kısa ömürlü tutar (dondurulmuş sekmedeki açık bağlantı diğer sekmeleri etkileyebilir; Chrome Page Lifecycle önerisi).

## 6. Depolama (persist, 1.2)

| | Native | Web |
|---|---|---|
| `dart:io` dosya | ✅ | ❌ (import edilirse paket web desteğini kaybeder) |
| Önerilen arka uç | Adaptör (dosya, sqlite, vb.) | Adaptör (IndexedDB / localStorage) |

Paket bir depolama motoru dayatmaz. `persist.dart` bir arayüz ve codec tanımlar, arka uçlar conditional import veya kullanıcı adaptörüyle gelir. Ana pakette `dart:io` koşulsuz import edilmez ([INV-41](INVARIANTS.md)).

## 7. Test matrisi (CI)

Komutlar ve bayraklar yerel Flutter 3.50.0 ile çalıştırılarak doğrulandı.

**Flutter ve Dart sürümleri:**
- PR'lar ve gecelik e2e her zaman en son stabil Flutter'la koşar.
- `compat.yml` her pazartesi tüm repoyu stable ve beta kanallarında dener (`.github/scripts/compat_check.sh`: analiz, VM, Chrome dart2js ve Wasm testleri, benchmark testleri, Wasm web derlemesi). Zamanlanmış bir çalışma başarısız olursa `compat` etiketli bir issue açılır ya da mevcut olana yorum eklenir.
- `flutter-release.yml` her gün yeni bir stabil sürüm olup olmadığına bakar. Varsa aynı kontrolleri onunla koşar ve sürümü `.github/flutter-stable.txt` ile CLAUDE.md'ye yazan, sonucu gövdesinde taşıyan bir PR açar.
- `dependabot.yml` GitHub Actions ve pub bağımlılıklarını haftalık, gruplanmış PR'larla günceller. Benchmark'lardaki rakip paketler ayrı bir grupta.

**Yalnızca etkilenen işler koşar.** `ci.yml` ve `e2e.yml` önce değişen dosyalara bakar (`.github/scripts/changed_areas.py`, testleri aynı klasördeki `*_test.py` dosyalarında):
- Değişiklik, aynı dalda iş akışının geçtiği son commit'ten itibaren ölçülür; PR'ın tabanında o zamandan beri değişenler de sayılır. Böyle bir koşu yoksa ölçüm PR'ın tabanından başlar. Başarısız ya da iptal edilmiş koşu başlangıç noktası olmaz, bu yüzden kanıtlanmamış bir şey atlanmaz.
- Biçim, analiz ve `packages/orvo` VM testleri her zaman koşar. `lib/` değişince aşağıdakilerin hepsi koşar; yalnızca doküman değişince diğer işler atlanır.
- Tanınmayan dosya, iş akışının kendisi, `pubspec.lock` ya da algılamanın hata vermesi her şeyi koşturur. Elle tetikleme ve `e2e-full` etiketi de öyle.
- Son gece koşusu geçtiyse ve `main` o zamandan beri değişmediyse gecelik e2e atlanır; pazartesi her durumda koşar.

**orvo'yu değiştiren her PR'da:**

| Hedef | Komut | Kapsam |
|---|---|---|
| Biçim | `dart format --set-exit-if-changed .` | pana biçim hatalarını statik analiz puanından düşüyor |
| Analiz | `flutter analyze` | Sıfır hata, uyarı ve info |
| Alt sınır bağımlılıklar | `flutter pub downgrade` + `flutter analyze` | pana'nın "dependency constraint lower bounds" kontrolü (20 puan) |
| Dart VM | `dart test` (çekirdek) | Değişmez testleri, Flutter'sız |
| Flutter VM | `flutter test` | Widget ve binding testleri |
| Web (JS) | `flutter test --platform chrome` | Aynı testler, dart2js |
| Web (Wasm) | `flutter test --platform chrome --wasm` | Aynı testler, dart2wasm |
| Çekirdek web yedeği | `dart test -p chrome` ve `dart test -p chrome -c dart2wasm` | `--platform` bayrağı kaldırılırsa diye (aşağıdaki risk) |
| Derleme | `flutter build web --wasm` (örnek uygulama) | Wasm derlemesi kırılmıyor |
| Puan | `dart pub global run pana --exit-code-threshold 0` (paketin kopyası üzerinde) | 160/160 |

**Derleyici notu:** `flutter test --platform chrome` JS için DDC kullanır, dart2js'i değil. Üretim derleyicisi dart2js, Flutter'a bağlı olmayan testler için `dart test -p chrome -c dart2js` ile kapsanır ([TESTING.md](TESTING.md)).

**Risk:** `flutter test --platform` gizli bir bayrak. Yardım metninde "(deprecated) … intended for testing the Flutter framework itself and may be removed at any time" yazıyor. Kaldırılırsa çekirdek testleri `dart test -p chrome` ile koşmaya devam eder; Flutter binding testleri için alternatif aranır.

**Release öncesi** (gece veya etiketli sürümde):

| Hedef | Kapsam |
|---|---|
| Android emülatör (`reactivecircus/android-emulator-runner@v2`) | Yaşam döngüsü; arka planda süreç öldürülerek restoration (`example/tool/restore_probe.sh`, ADR-0029); 50 KB restoration bütçesi; arka plana geçişte `didHaveMemoryPressure` |
| iOS simülatör (macOS runner) | Yaşam döngüsü, restoration |
| macOS | `hidden`, `inactive`, çıkış isteği |
| Windows | Tek pencerede çıkış onayı |
| Linux (`xvfb-run`) | `hidden`, `inactive`, çıkış isteği |
| Web: Chrome, Safari, Firefox (`flutter drive`, `--browser-name`) | Sekme gizlenince persist'in senkron başlaması; arka plan sekmesinde açılış (not 1); multi-view'da son view kaldırılınca `paused → detached`; restoration'ın `null` bucket ile kapalı gelmesi |

### Bilinen sorun: macOS'ta "Failed to foreground app; open returned 1"

`flutter test`/`flutter run -d macos` her açılışta bu hatayı yazar (flutter/flutter#176850, açık). Kök sebep yerelde doğrulandı (01.12.2026): flutter_tools uygulamayı çalıştırılabilir dosyasıyla başlatır ve VM service bulunur bulunmaz `open <bundle>` çağırır (`macos_device.dart`, `onAttached`). Uygulama o anda LaunchServices kaydını henüz bitirmemiştir; `open`, `_LSOpenURLsWithCompletionHandler() failed with error -600` (procNotFound) ile 1 döner. Test sonucunu etkilemez, ama pencere arka planda kalabilir.

Düzeltme önerisi Flutter'a gönderildi: **flutter/flutter#197717** (`open`'ı 10 × 100 ms yeniden dener, uygulama kapanınca durur, hata mesajına stderr'i ekler). Aynı master revizyonunda yamasız iki uyarı, yamalı sıfır uyarı ölçüldü.

- **02.12.2026, yerelde:** orvo_news'un profile E2E'si macOS'ta arka arkaya koşturulunca bazı çalışmalar takıldı. Uygulama penceresi öne gelmemişti ve başka pencerelerin arkasında kalmıştı. Görünmeyen bir pencere yeni kare almadığı için test ilerlemedi; bir çalışmada bu `pumpAndSettle timed out` olarak göründü. Aynı kod diğer çalışmalarda geçti. CI işlerinin zaman sınırı bu yüzden var.

### Derleme modları (02.12.2026)

İki uygulamanın E2E testi her hedefte debug'ın yanında AOT bir derlemeyle de koşuyor: örnek uygulama ve dogfood uygulaması `apps/orvo_news`. CI'da her iş bu iki uygulama için bir matris olarak çalışıyor.

- **Native:** `flutter drive --profile` (Linux, Windows, macOS, Android emülatör). Flutter Driver native hedeflerde release derlemeyi çalıştırmıyor ("does not support running in release mode"). Profile, release gibi AOT derleniyor ve assert'leri kapatıyor; bu yüzden release'e en yakın seçenek.
- **Web:** debug ve `--release` Chrome, Firefox ve Safari'de; `--release --wasm` Chrome'da.
  - Firefox ve Safari'de varsayılan olarak Wasm çalışmaz: Flutter yükleyicisinin Wasm izin listesi yalnızca Blink'i içeriyor (`{blink:true, gecko:false, webkit:false}`). `flutter build web --wasm` bu tarayıcılara derlemenin dart2js yedeğini veriyor. Bu yedek, release çalışmasının sürdüğü JS kodu. Safari'de üretim Wasm derlemesinin yedekle açıldığı elle doğrulandı (02.12.2026).
  - `flutter drive --wasm` ise yalnızca dart2wasm derliyor, yedek yok. Bu yüzden Firefox ve Safari'de uygulama hiç başlamıyor ve araç hata vermeden CI zaman aşımına kadar bekliyor (flutter/flutter#172006, açık; bu durum oraya eklendi). CI bu tarayıcılarda bu adım yerine üretim Wasm derlemesinde dart2js yedeğinin bulunduğunu denetliyor.
- **iOS:** simülatör profile ve release'i desteklemiyor, iOS debug'da koşuyor. Release için fiziksel cihaz gerekiyor.

**Bulunan sorun:** test profile modda başarısız oldu, debug'da geçiyordu. Sebep Flutter'da: `tester.enterText`, kayıtlı bir `TestTextInput` yoksa metni istemci kimliği `-1` ile gönderiyor. Framework bu kimliği yalnızca bir `assert` içinde kabul ediyor (`services/text_input.dart`), bu yüzden profile ve release'te metin sessizce düşüyor. Test, `binding.testTextInput.register()` ile her modda çalışıyor (flutter/flutter#161417'deki çözüm). Yerelde profile modda macOS ve Android emülatörde doğrulandı.

**Okunamayan hatalar:** profile ve release derlemelerinde `integration_test` başarısız bir testin ayrıntısını kaybediyor. Native'de yalnızca "Instance of 'FlutterErrorDetails'" yazıyor, web'de hiçbir şey yazmıyor. Sebep: bu modlarda araç `--delete-tostring-package-uri=package:flutter` ile derliyor, yani `FlutterErrorDetails.toString()` yok. Binding ise hatayı bu metinle kaydediyor. orvo_news'un testleri `integration_test/support.dart` ile hatanın kendisini ve yığın izini kaydediyor. Bildirim: flutter/flutter#197770.

Yaşam döngüsü olaylarının platform farkları test kitiyle de simüle edilir. Böylece her platformun olay sırası birim testte doğrulanır ([INV-23](INVARIANTS.md)).
