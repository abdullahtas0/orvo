# PLATFORMS.md doğrulama raporu (01.12.2026)

Kapsam: `docs/PLATFORMS.md`. Flutter iddiaları yerel **Flutter 3.50.0 stable** SDK'sına göre kontrol edildi (framework `ab29120`, engine `371f772`, `bin/cache/flutter.version.json`). Engine kaynağı repoda var: `engine/src/flutter/...`. İşletim sistemi ve tarayıcı iddiaları resmi kaynaklardan kontrol edildi. Doğrulanamayan maddeler **DOĞRULANAMADI** olarak işaretlendi.

Kısaltmalar: `FL` = `/Users/abdullahtas/Development/flutter`, `ENG` = `FL/engine/src/flutter`.

---

## 1. Düzeltme listesi

### D1. Bölüm 2 tablosu, "Restoration verisi uygulamaya yeniden verilir" satırı, Web sütunu — YANLIŞ

- **Yanlış iddia:** "✅ tarayıcı geri/ileri butonunda yeni `rootBucket`"
- **Doğrusu:** Flutter 3.50'de web'de state restoration **çalışmıyor**. Web engine'i `flutter/restoration` kanalını hiç uygulamıyor. Framework'te `SystemChannels.restoration` bir `OptionalMethodChannel` (`FL/packages/flutter/lib/src/services/system_channels.dart:478`). Cevap gelmeyince `get` çağrısı `null` döner. Ardından `enabled: update != null && ...` false olur ve `rootBucket == null` kalır, yani restoration kapalıdır (`services/restoration.dart` içinde `_getRootBucketFromEngine` ve `_parseAndHandleRestorationUpdateFromEngine`).
  - Kanalın uygulandığı tek yerler: `ENG/shell/platform/android/.../systemchannels/RestorationChannel.java` ve `ENG/shell/platform/darwin/ios/framework/Source/FlutterEngine.mm`. `ENG/lib/web_ui/lib` içinde "restoration" araması yalnızca erişilebilirlik odağıyla ilgili sonuçlar veriyor.
  - Dokümandaki "geri/ileri butonu" cümlesi `restoration.dart:59-65` içinde "e.g." diye geçen bir **örnek senaryo**. Web'de uygulanmış değil.
- **Kaynaklar:**
  - flutter/flutter#187707 (açık, 2026-06): "state restoration is not supported in Flutter web yet." (mdebbar: "From offline chat with Chun-Heng: State restoration isn't supported yet on web.") https://github.com/flutter/flutter/issues/187707
  - flutter/flutter#65777 (açık, 2020'den beri): "Integrate Navigator 2.0 and state restoration for the web". Web engine'inin restorable state'i history entry'ye yazması hâlâ yapılacaklar listesinde. https://github.com/flutter/flutter/issues/65777
- **Tasarıma etkisi:** "Web'de `rootBucket` değişebilir, ayrı test gerekir" maddesi şimdilik geçersiz. `RestorationManager.isReplacing` yolu yalnızca bir API sözleşmesi olarak kalmalı. Web'de restoration'ın `null` bucket ile **kapalı** geldiği durum test edilmeli. Bölüm 6'daki "Web: geri/ileri restoration" testi de buna göre değişmeli.

### D2. Bölüm 2 tablosu, macOS / Windows / Linux sütunu — "DOĞRULANAMADI" yerine kesin cevap var

- **Mevcut:** "DOĞRULANAMADI (SDK dokümanı masaüstünden bahsetmiyor)"
- **Doğrusu:** Masaüstünde restoration **desteklenmiyor**. Bunun nedeni D1 ile aynı: macOS, Windows ve Linux embedder'larında `flutter/restoration` kanalı yok (`grep -ril restoration ENG/shell/platform/{darwin/macos,windows,linux}` boş). Bu yüzden `rootBucket` `null` olur ve restoration kapalı kalır.
- **Not:** macOS şablonundaki `applicationSupportsSecureRestorableState` (`FL/packages/flutter_tools/templates/app/macos.tmpl/Runner/AppDelegate.swift:10`) AppKit'in **pencere** restoration'ıdır. Flutter `RestorationManager` ile ilgisi yok, karıştırılmamalı.
- **Kaynak:** Engine kaynağı (yukarıda). Ayrıca flutter/flutter#174314'te bir Flutter ekip üyesinin cümlesi var: "AFAIK, state restoration is for mobile (and possibly web in the future) only." https://github.com/flutter/flutter/issues/174314 . Bu resmi bir karar değil, engine kaynağı asıl kanıttır.

### D3. Bölüm 1 tablosu, `paused` satırı, Web sütunu — eksik ve kısmen yanlış

- **Yanlış iddia:** "❌ hiç girilmez"
- **Doğrusu:** Web engine'i `paused` **göndermez**. Ama web'de bütün view'lar kaldırılınca engine `detached` gönderir. Bu durumda framework `_generateStateTransitions` ile ara durumları sentezler: `resumed → inactive → hidden → paused → detached` (`FL/packages/flutter/lib/src/services/binding.dart:313-345`, `state == detached` dalı). Yani multi-view modunda son view kaldırılınca web'de `paused`'a girilir ve `onPause` ile `onDetach` çağrılır.
- **Kaynak:** `ENG/lib/web_ui/lib/src/engine/platform_dispatcher/app_lifecycle_state.dart` (`_onViewCountChanged`: views boşsa `detached`, değilse `resumed`). Ayrıca `services/binding.dart:329-334`.

### D4. Bölüm 1 tablosu, `detached` satırı, Web sütunu — koşulu eksik

- **Mevcut:** "✅"
- **Doğrusu:** ✅, ama yalnızca **bütün view'lar kaldırıldığında** girilir. Bu pratikte multi-view (`app.removeView`) modunda olur. Sekme kapanması veya sayfadan ayrılma `detached` üretmez. Web engine `pagehide`, `beforeunload` veya `freeze` dinlemiyor, yalnızca `focus`, `blur`, `visibilitychange` ve view sayısı değişikliklerini dinliyor (aynı dosya).

### D5. "Tasarıma etkisi 1" maddesi — `onDetach` iddiası kaynak içinde çelişkili

- **İddia:** "`onDetach` yalnızca iOS ve Android'de çağrılır (`app_lifecycle_listener.dart:...169`)"
- **Doğrusu:** `AppLifecycleListener.onDetach` dokümanında gerçekten "only called on iOS and Android" yazıyor (`app_lifecycle_listener.dart:166-170`). Ancak `AppLifecycleState.detached` dokümanı "applicable on Android, iOS, and web" diyor (`platform_dispatcher.dart:2378-2389`). Bunu `ENG/shell/platform/common/app_lifecycle_state.h` da söylüyor: "On Android, iOS, and web, also the final state ...". Listener'ın kodu (`app_lifecycle_listener.dart:262-267`) platform kontrolü yapmıyor, `detached` gelince `onDetach` çağrılıyor. Dolayısıyla web multi-view'da `onDetach` **çağrılır**. Listener dokümanı eskimiş.
- Satır numarası düzeltmesi: `onPause` 144, `onRestart` 153, `onDetach` 170. "143, 152, 169" bir satır kaymış. Enum bloğu 2376'da başlıyor.

### D6. Bölüm 1 tablosu, `onExitRequested` satırı — doğru, ama kaynak notu ve koşullar eksik

- Engine'e göre üç masaüstü de `System.requestAppExit` gönderiyor:
  - **macOS:** `FlutterAppDelegate.applicationShouldTerminate:` (`ENG/shell/platform/darwin/macos/framework/Source/FlutterAppDelegate.mm:77-93`). Yalnızca Quit / `terminate:` ile tetiklenir. Şablonda `applicationShouldTerminateAfterLastWindowClosed` true döndüğü için son pencereyi kapatmak da bu yola girer.
  - **Windows:** `WM_CLOSE` geldiğinde, **yalnızca sürecin son penceresiyse** (`ENG/shell/platform/windows/windows_lifecycle_manager.cc:57-59`, `IsLastWindowOfProcess`). Bunun için framework'ün `System.initializationComplete` göndermiş olması gerekir (`services/binding.dart`, `initializationComplete`).
  - **Linux:** GTK `delete-event` (`ENG/shell/platform/linux/fl_view.cc:97-99`).
  - **macOS ek koşulu:** Dart tarafı hazır olmadan gelen istek doğrudan `required` (iptal edilemez) olur (`FlutterEngine.mm`, `requestApplicationTermination`, `acceptingRequests` kontrolü).
- **Doküman çelişkisi:** `services/binding.dart:477` "Currently this is only supported on macOS and Linux" diyor, ama Windows engine'i bunu uyguluyor. Doküman eskimiş görünüyor. Windows davranışı için entegrasyon testi şart.
- Framework uyarısı da PLATFORMS.md'ye alıntılanmalı: "Do not rely on this function as a place to save critical data, because you will be disappointed." (`services/binding.dart:464-475`). Kalıcılaştırma `onExitRequested`'e bağlanmamalı.

### D7. "Tasarıma etkisi 4": "timer'lar ve future'lar çalışmaya devam eder" — yalnızca framework seviyesinde doğru

- `scheduler/binding.dart:416-429` yalnızca frame'leri kapatıyor (`hidden`, `paused` ve `detached` için `_setFramesEnabledState(false)`). Bu kısım doğru.
- **Eksik olan:** İşletim sistemi ve tarayıcı, Dart timer'larını durdurur veya kısar:
  - **iOS:** Uygulama arka plana geçtikten kısa süre sonra askıya alınır (bkz. B2). Askıdaki süreçte Dart kodu çalışamaz.
  - **Web:** Gizli sekmede timer'lar kısılır (Chrome'da saniyede bir, 5 dakika sonra dakikada bir), sayfa dondurulunca (freeze) hiç çalışmaz (bkz. B1).
  - **Android:** OEM pil optimizasyonlarında periyodik timer'ların 1,5–2 dakika sonra durduğu raporlanmış: flutter/flutter#94094 (açık) https://github.com/flutter/flutter/issues/94094 . Bu bir bug raporu, resmi davranış değil.
- **Düzeltilmiş cümle önerisi:** "Arka planda Flutter frame çizmez. Timer'ları ve future'ları Flutter durdurmaz, ama işletim sistemi veya tarayıcı süreci askıya alabilir veya timer'ları kısabilir. Arka planda zamanlanmış işe güvenilmez."

### D8. Bölüm 1 tablosu, Web (JS/Wasm) satırları — iki davranış notu eksik

1. **Başlangıç durumu:** Web engine `resumed` ile başlar ve `activate()` sırasında mevcut `document.visibilityState` değerini okumaz (`app_lifecycle_state.dart:22` ve `activate()`). Sayfa arka plan sekmesinde açılırsa durum ilk `visibilitychange` olayına kadar yanlış biçimde `resumed` kalır.
2. **Sentezleme:** Web engine `hidden → resumed` gibi doğrudan geçişler gönderir. Framework araya `inactive` ekler (`services/binding.dart:335-337`), dolayısıyla `onShow` ve `onResume` sırası korunur. JS ve Wasm aynı `web_ui` kodunu kullandığı için iki hedef arasında fark yok.

### D9. Bölüm 2, "Restoration verisi küçük tutulmalı" — somut sayı eklenmeli

- "Bazı platformlar boyutu sınırlar" doğru ama belirsiz. Android sayısı aşağıda (B3): binder tamponu süreç başına **1 MB** ve paylaşımlı, önerilen üst sınır **50 KB**. Flutter dokümanı bunu doğrudan söylüyor.

### D10. Bölüm 2, iOS hücresi — eklenmesi gereken not

- iOS 3.50 engine'i UIScene yolunda restoration verisini `NSUserActivity` içine, `restorationIdentifier` anahtarıyla ve uygulama paketinin değişiklik zamanıyla birlikte yazıyor (`ENG/shell/platform/darwin/ios/framework/Source/FlutterSceneLifeCycle.mm:353-377`). Uygulama güncellenince eski veri muhtemelen yok sayılıyor. Bunun okuma tarafı ayrıntılı kontrol edilmedi: DOĞRULANAMADI. Eski yol `encodeRestorableStateWithCoder` (`FlutterViewController.mm:2237-2250`).

---

## 2. Bölüm 5'teki açık maddelerin çözümü

### B1. Tarayıcıda arka plan sekmesi, timer kısıtlaması ve Page Lifecycle

**Chrome (88 ve sonrası).** Kaynak: https://developer.chrome.com/blog/timer-throttling-in-chrome-88

- **Minimal throttling** (sayfa görünürse veya son 30 saniyede ses çaldıysa): timer kısılmaz. Tek istisna 4 ms kuralı: zincir sayısı ≥5 ve istenen süre <4 ms ise süre 4 ms'ye çıkar.
- **Throttling:** "The chain count is less than 5. / The page has been hidden for less than 5 minutes. / WebRTC is in use. ... The browser will check timers in this group once per second."
- **Intensive throttling:** "The page has been hidden for more than 5 minutes. / The chain count is 5 or greater. / The page has been silent for at least 30 seconds. / WebRTC is not in use. In this case, the browser will check timers in this group once per minute."
- Yani "~1 dakika" kuralı gizlilikten **5 dakika sonra** ve yalnızca **zincirlenmiş** (`setInterval` veya iç içe `setTimeout`, zincir ≥5) timer'lar için devreye girer. MDN de aynı kuralları veriyor: https://developer.mozilla.org/en-US/docs/Web/API/Window/setTimeout ("Timeouts in inactive tabs").

**Firefox.** Kaynak: MDN, aynı sayfa.

- "Firefox Desktop has a minimum timeout of 1 second for inactive tabs."
- "Firefox for Android has a minimum timeout of 15 minutes for inactive tabs and may unload them entirely."
- "Firefox does not throttle inactive tabs if the tab contains an AudioContext."
- İzleme (tracking) betikleri için ek kural: arka planda minimum 10 sn, sayfa yüklendikten 30 sn sonra başlar.

**Safari / WebKit.**

- WebKit bug 98474 (2012, "Throttle DOM timers on hidden pages"): "When a page visibility state changes to hidden, all it's DOM Timers should be updated so that their fire time is rounded to the nearest 1 second interval." https://bugs.webkit.org/show_bug.cgi?id=98474
- WebKit blogu, "How Web Content Can Affect Power Usage" (2019): "When a page becomes inactive ... requestAnimationFrame is stopped. ... Timers are throttled. ... on iOS, tabs are completely suspended when possible. on macOS, tabs participate in App Nap ... has its timers throttled." https://webkit.org/blog/8970/how-web-content-can-affect-power-usage/
- Safari'nin **güncel** kısma aralıkları (Chrome'daki 1 dakikalık aşamaya karşılık gelen bir kural var mı): **DOĞRULANAMADI**. Resmi ve güncel bir sayı bulunamadı. Kesin olan şu: iOS Safari'de gizli sekme "mümkün olduğunda tamamen askıya alınır", yani timer'lar hiç çalışmayabilir.

**`requestAnimationFrame`:**

- MDN: "requestAnimationFrame() calls are paused in most browsers when running in background tabs or hidden <iframe>s" https://developer.mozilla.org/en-US/docs/Web/API/Window/requestAnimationFrame
- WebKit: "requestAnimationFrame is stopped" (yukarıdaki blog).
- Flutter web'in frame döngüsü rAF'a dayandığı için gizli sekmede frame üretilmez. Bu, framework'ün `hidden` durumunda frame'leri kapatmasıyla da uyumlu.

**Page Lifecycle.** Kaynak: https://developer.chrome.com/docs/web-platform/page-lifecycle-api

- **Frozen:** "the browser suspends execution of freezable tasks ... JavaScript timers and fetch callbacks don't run."
- **Discarded:** "No tasks, event callbacks, or JavaScript of any kind can run in this state". Discard anı gözlemlenemez. Yeniden yüklemede `document.wasDiscarded` kontrol edilebilir.
- **Kaydetme önerisi:** "The transition to hidden is also often the last state change that's reliably observable by developers (this is especially true on mobile, as users can close tabs or the browser app itself, and the beforeunload, pagehide, and unload events are not fired in those cases). This means you should treat the hidden state as the likely end to the user's session. In other words, persist any unsaved application state".
- **Freeze anında:** IndexedDB, BroadcastChannel, WebSocket ve Web Lock bağlantıları kapatılmalı, görünüm durumu `sessionStorage`'a yazılmalı.
- **Tarayıcı desteği** (MDN browser-compat-data, https://bcd.developer.mozilla.org/bcd/api/v0/current/):
  - `freeze`, `resume` ve `wasDiscarded`: yalnızca Chrome 68+ ve Chrome Android 68+. Firefox ve Safari'de **yok**.
  - `visibilitychange`: Chrome 62, Firefox 56, Safari 14.1, iOS Safari 14.5.
  - `pagehide`: hepsinde var.

**Hangi olay güvenilir (özellikle mobil Safari)?**

- MDN `visibilitychange`: "Transitioning to hidden is the last event that's reliably observable by the page, so developers should treat it as the likely end of the user's session" https://developer.mozilla.org/en-US/docs/Web/API/Document/visibilitychange_event
- MDN `pagehide`: "Like the unload and beforeunload events, this event is not reliably fired by browsers, especially on mobile. ... The best event to use to signal the end of a user's session is the visibilitychange event." https://developer.mozilla.org/en-US/docs/Web/API/Window/pagehide_event
- Mobil Safari'ye **özel** resmi bir Apple veya WebKit belgesi bulunamadı: DOĞRULANAMADI. MDN'in genel "mobil" uyarısı ve `visibilitychange`'in iOS Safari 14.5'ten beri desteklenmesi geçerli. Sonuç: tek güvenilir sinyal `visibilitychange` → `hidden`.

**Flutter web `visibilitychange`'i `hidden`'a eşliyor mu? Evet.**

- `ENG/lib/web_ui/lib/src/engine/platform_dispatcher/app_lifecycle_state.dart`:
  - `visibilitychange`: `visibilityState == 'hidden'` ise `hidden`, `'visible'` ise `resumed`.
  - `window`'da `blur` olunca `inactive`, `focus` olunca `resumed`.
  - View sayısı sıfıra inince `detached`.
- `pagehide`, `freeze` ve `beforeunload` **dinlenmiyor**.
- **vega için sonuç:** Flutter'ın `hidden` durumu tarayıcının güvenilir son sinyaline denk geliyor, persist'i `hidden`'a bağlama kararı web için doğru. Ama `hidden` olayından sonra asenkron işler (ör. IndexedDB yazımı) tamamlanmadan sayfa dondurulabilir veya atılabilir. Yazma işi **senkron başlamalı** ve kısa olmalı (bu son cümle bir çıkarımdır).

### B2. iOS: arka planda askıya alınana kadar geçen süre

- Apple, "Extending your app's background execution time": "When your app moves to the background, the system calls your app delegate's applicationDidEnterBackground(_:) method. That method has five seconds to perform any tasks and return. Shortly after that method returns, the system puts your app into the suspended state." https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time
- `beginBackgroundTask(withName:expirationHandler:)`: "This method requests additional background execution time for your app. ... Call this method as early as possible before starting your task, preferably before your app actually enters the background. ... If you don't call endBackgroundTask(_:) for each task before time expires, the system kills the app." https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)
- `backgroundTimeRemaining`: "System conditions may end background execution earlier". Apple **sabit bir üst süre** yayınlamıyor, süre çalışma anında okunur. https://developer.apple.com/documentation/uikit/uiapplication/backgroundtimeremaining
- Yaygın olarak söylenen "~30 sn" veya "~3 dk" değerleri Apple belgelerinde geçmiyor: **DOĞRULANAMADI**.
- "Preparing your UI to run in the background": "Apps don't normally receive any extra execution time after they enter the background." https://developer.apple.com/documentation/uikit/preparing-your-ui-to-run-in-the-background
- **UIScene notu:** Scene kullanılınca `applicationDidEnterBackground` çağrılmaz, `sceneDidEnterBackground` çağrılır. https://developer.apple.com/documentation/uikit/uiscenedelegate/scenedidenterbackground(_:)
- **Dart timer'ları:** Flutter `beginBackgroundTask` çağırmıyor. Framework'te ve iOS embedder'ında böyle bir kullanım aranmadı, bu yüzden kesin değil: DOĞRULANAMADI. Askıya alınmış süreçte timer'ların çalışmayacağı Apple'ın "suspended" tanımından çıkan bir **sonuç**. "Dart timer'ları askıda durur" diyen birincil bir Flutter kaynağı bulunamadı: **DOĞRULANAMADI** (açık kaynak alıntısı yok).
- **vega için sonuç:** iOS'ta `hidden`/`paused` geldiğinde kalıcılaştırma için birkaç saniyelik pencere varsayılmalı. Daha uzun iş gerekiyorsa bir plugin üzerinden `beginBackgroundTask` gerekir (vega çekirdeğinin kapsamı dışında).

### B3. Android: saved instance state boyut sınırı ve Flutter'ın saklama biçimi

- "Parcelables and bundles": "The Binder transaction buffer has a limited fixed size, currently 1MB, which is shared by all transactions in progress for the process. ... When the size limit is exceeded, a TransactionTooLargeException is thrown. ... We recommend that you keep saved state to less than 50KB of data. Note: In Android 7.0 (API level 24) and higher, the system throws a TransactionTooLargeException as a runtime exception." https://developer.android.com/guide/components/activities/parcelables-and-bundles
- `TransactionTooLargeException` referansı da aynı 1 MB'ı veriyor: https://developer.android.com/reference/android/os/TransactionTooLargeException
- Flutter dokümanı: "On Android, this is limited to 1 MB and, if the app exceeds this, it crashes with a TransactionTooLargeException error in the native code." https://docs.flutter.dev/platform-integration/android/restore-state-android
- **Flutter'ın saklama biçimi: Bundle içinde `byte[]`.**
  - `ENG/shell/platform/android/io/flutter/embedding/android/FlutterActivityAndFragmentDelegate.java:692-706`: `onSaveInstanceState` sırasında `bundle.putByteArray("framework", flutterEngine.getRestorationChannel().getRestorationData())` çağrılıyor. Plugin state'i `"plugins"` anahtarıyla ayrı bir Bundle'a yazılıyor.
  - Byte dizisi framework'te `StandardMessageCodec` ile kodlanıyor (`restoration.dart`).
  - Kaydetme `host.shouldRestoreAndSaveState()` true ise yapılıyor. Cached engine kullanılıyorsa varsayılan false (`FlutterActivity.java:1498-1508`).
- **vega için sonuç:** 1 MB sınırı süreç genelinde ve diğer binder işlemleriyle paylaşılıyor. Restoration'a yalnızca kimlik yazılmalı. Bir **bütçe kontrolü** (ör. debug modda 50 KB üstü için uyarı) eklemek mantıklı.

### B4. Masaüstünde (macOS, Windows, Linux) state restoration

- **Hayır, çalışmıyor.** Ayrıntı ve kaynaklar D2'de. Web de desteklenmiyor (D1).
- Çalıştığı platformlar yalnızca Android ve iOS.
- Masaüstünde `RootRestorationScope` ve `RestorationMixin` hata vermez. Bucket `null` gelir ve restorable property'ler varsayılan değerlerle çalışır.

### B5. Multi-view ve multi-window

**Web (`multiViewEnabled`).** Kaynak: https://docs.flutter.dev/platform-integration/web/embedding-flutter-web

- "Flutter web applications can also render content into an arbitrary number of elements (commonly divs) of another web application; this is called 'embedded mode' (or 'multi-view')."
- `initializeEngine({multiViewEnabled: true})` ile açılır. Host tarafı `app.addView({hostElement})` ve `app.removeView(viewId)` çağırır.
- "in Flutter web's multi-view mode, the implicitView doesn't exist anymore, so runApp will start failing ... your main.dart must call the runWidget function instead."
- Bu stable'da belgelenmiş bir özellik ve engine'de var (`ENG/lib/web_ui/lib/src/engine/configuration.dart:345`, `app_bootstrap.dart:75`).

**Masaüstü multi-window (3.50): deneysel, stable'da kullanılamaz.**

- `FL/packages/flutter_tools/lib/src/features.dart:263-272`: `windowingFeature`, `master: FeatureChannelSetting(available: true)` ve stable için ayar yok, yani özellik **yalnızca master kanalında** açılabiliyor.
- `FL/packages/flutter/lib/src/foundation/_features.dart`: `@internal bool isWindowingEnabled`, açıklaması "Do not use this API. Flutter will make breaking changes to this API, even in patch versions."
- `widgets/_window.dart:51-60`: "Do not use this API in production applications or packages published to pub.dev." API `widgets.dart`'tan export edilmiyor.
- flutter/flutter#177586 "Multi-Window Pre-launch Checklist" (açık): "Multi-window is currently hidden behind a feature flag." https://github.com/flutter/flutter/issues/177586
- Ana takip issue'su #30701 hâlâ açık: https://github.com/flutter/flutter/issues/30701

**Yaşam döngüsüne etkisi: bütün view'lar için tek durum var.**

- `AppLifecycleState` uygulama genelinde. Dokümanda "All views of an application are hidden" ve "At least one view ... is visible, but none have input focus" deniyor (`platform_dispatcher.dart`).
- **Windows:** Bütün pencerelerin görünürlüğü ve odağı birleştiriliyor. Görünür pencere yoksa `hidden`, odaklı pencere yoksa `inactive` (`windows_lifecycle_manager.cc:208-215`, `UpdateState`).
- **macOS:** `NSApplication` geneline ait occlusion ve active bilgisi kullanılıyor (`FlutterEngine.mm:1683-1711`).
- **Web:** `window` üzerindeki `focus`/`blur` ve `document` üzerindeki `visibilitychange` sayfa geneline ait. View başına bilgi yok, sadece view sayısı sıfıra inince `detached` var. View başına odak bilgisi ayrı bir API'den geliyor (`ENG/lib/web_ui/lib/src/engine/platform_dispatcher/view_focus_binding.dart`, `PlatformDispatcher.onViewFocusChange`).
- **Linux:** `fl_window_state_monitor.cc` pencere başına GTK durumundan lifecycle mesajı gönderiyor. Çoklu pencerede bu mesajların nasıl birleştirildiği: **DOĞRULANAMADI**.
- **vega için sonuç:** Scope tek bir view varsaymamalı. "Görünür/gizli" kavramı uygulama düzeyinde kalmalı. View başına yaşam döngüsü gerekirse `View`/`FlutterView` ve odak olaylarından türetilmeli. Masaüstü multi-window stable olmadığı için şimdilik yalnızca web multi-view test edilebilir.

---

## 3. Yeni maddeler (PLATFORMS.md'ye eklenmeli)

### Y1. Bellek baskısı (`didHaveMemoryPressure`): platform tablosu

Akış: platform, `SystemChannels.system` üzerinden `{"type":"memoryPressure"}` gönderir. Ardından `ServicesBinding.handleMemoryPressure()` çalışır (varsayılan olarak yalnızca `rootBundle.clear()`), sonra `WidgetsBindingObserver.didHaveMemoryPressure` çağrılır (`services/binding.dart:157-181`, `widgets/binding.dart:1388-1404`).

| Platform | Gönderiliyor mu | Kaynak |
|---|---|---|
| Android | ✅ `onTrimMemory(level)` ile, `level >= TRIM_MEMORY_RUNNING_LOW` ve ilk frame çizilmişse | `FlutterActivityAndFragmentDelegate.java:1035-1050` |
| iOS | ✅ `UIApplicationDidReceiveMemoryWarningNotification` ile | `ENG/.../darwin/ios/framework/Source/FlutterEngine.mm:282-283, 1130-1135` |
| Web (JS/Wasm) | ❌ `web_ui`'de `memoryPressure` yok | `grep` boş |
| macOS / Windows / Linux | ❌ embedder'larda gönderen yok (`embedder.cc:3635` yalnızca genel embedder API'si) | `grep` boş |

**Önemli Android ayrıntısı.** Android dokümanına göre `TRIM_MEMORY_RUNNING_LOW = 10`, `TRIM_MEMORY_UI_HIDDEN = 20` ve `TRIM_MEMORY_BACKGROUND = 40`. API 34'ten beri uygulamalara yalnızca `UI_HIDDEN` ve `BACKGROUND` seviyeleri bildiriliyor: "Apps are not notified of this level since API level 34" (`RUNNING_*`, `MODERATE`, `COMPLETE` için). https://developer.android.com/reference/android/content/ComponentCallbacks2

Flutter'ın eşiği 10 olduğu ve `UI_HIDDEN` (20) bu eşiğin üstünde kaldığı için, Android'de `didHaveMemoryPressure` **UI her gizlendiğinde (arka plana geçişte) de** tetiklenir. Bu bir gerçek bellek baskısı sinyali değil. Bu sonuç kaynak koddan ve sabit değerlerden çıkarıldı, cihazda test edilmedi.

**vega için sonuç:** `didHaveMemoryPressure` üzerine "cache'i boşalt" politikası kurulacaksa, Android'de bunun arka plana geçişte de çalışacağı kabul edilmeli. Web ve masaüstünde bu sinyal hiç gelmez, cache sınırları (LRU veya boyut) sinyalden bağımsız olmalı.

### Y2. Bağlantı (connectivity) sinyali

- Flutter çekirdeğinde bağlantı API'si **yok** (`FL/packages/flutter/lib` içinde "connectivity" yalnızca ikon adlarında geçiyor). Sinyal bir plugin veya kullanıcı adaptörüyle gelmeli. vega çekirdeği bir `ConnectivitySource` arayüzü tanımlamalı.
- **Web:**
  - `navigator.onLine` ve `online`/`offline` olayları her tarayıcıda var. Ama MDN şöyle diyor: "connection to LAN is considered online, even though the LAN may not have Internet access ... this property is inherently unreliable, and you should not disable features based on the online status". Chrome Linux notu (BCD): "Linux: Always returns true" (Chrome 2+ notları). https://developer.mozilla.org/en-US/docs/Web/API/Navigator/onLine
  - `NetworkInformation` (`navigator.connection`) yalnızca Chromium'da var. Firefox masaüstünde 31'de eklenip 32'de kaldırıldı, Firefox Android'de 99'da kaldırıldı, Safari'de hiç yok (BCD `api.NetworkInformation`).
- **iOS/macOS:** Apple'ın önerdiği araç `NWPathMonitor` (Network framework). Plugin uygulamaları bu kapsamda incelenmedi.
- **Android, Windows, Linux:** Plugin düzeyindeki ayrıntılar (ör. `connectivity_plus`) birincil platform kaynaklarıyla kontrol edilmedi: **DOĞRULANAMADI**.
- **vega için sonuç:** "Online" sinyali yalnızca bir **ipucu** olarak kullanılmalı. Yeniden deneme ve tazeleme kararı gerçek istek hatasına dayanmalı. "Offline'da sorguyu durdur" politikası varsayılan olarak açık olmamalı.

### Y3. Masaüstünde uygulama çıkışı

- Ayrıntılar D6'da. `exitApplication(AppExitType.cancelable)` ile programatik çıkış isteği yapılabilir, `required` tipi iptal edilemez (`services/binding.dart:523-545`). Cevap pratikte hiçbir zaman `exit` olarak dönmez, çünkü o noktada uygulama kapanmış olur.
- Çıkış onayı Windows'ta yalnızca **son pencere** kapanırken çalışır. Görev yöneticisinden öldürme, oturum kapatma vb. durumlarda bildirim gelmez (framework uyarısı, D6).
- Web'de `onExitRequested` yok. `beforeunload` Flutter tarafından dinlenmiyor ve MDN'e göre mobilde güvenilmez.

### Y4. Web'de dondurma (freeze) ve atma (discard) ile vega etkisi

- Chrome gizli sekmeyi dondurabilir veya atabilir. Dondurulunca timer ve fetch callback'leri çalışmaz. Flutter bu olayları bir yaşam döngüsü durumuna eşlemiyor (B1).
- Polling ve "dönüşte tazele" politikaları `hidden → resumed` geçişine bağlanmalı. Dondurma sırasında açık kalan IndexedDB bağlantıları diğer sekmeleri etkileyebilir (Chrome Page Lifecycle önerisi). Web persist adaptörü bağlantı ömrünü kısa tutmalı.

### Y5. Masaüstünde küçültülmüş pencerede rebuild durur

- `hidden` durumunda frame'ler kapanır ve build/layout yapılmaz. Bu beklenen davranış. Kullanıcılar bunu hata olarak raporluyor: flutter/flutter#178198 "Flutter desktop stops rebuilding when minimized" (açık) https://github.com/flutter/flutter/issues/178198
- vega'da "state güncellendi ama UI çizilmedi" durumu masaüstünde normaldir. Testlerde ve dokümanda bu belirtilmeli.

### Y6. Test matrisine eklenecekler

- **Web:** `hidden` olayında persist'in **senkron** başladığını kontrol eden test. Arka plan sekmesinde açılış (başlangıç durumu `resumed` sorunu, D8). Multi-view'da son view kaldırılınca `paused → detached` sentezi (D3).
- **Android:** Arka plana geçişte `didHaveMemoryPressure` tetikleniyor mu (Y1). 50 KB restoration bütçesi.
- **Windows:** Tek pencerede çıkış onayı. Çoklu native pencerede onay gelmemesi.
- **Web ve masaüstü:** Restoration bucket'ın `null` geldiği durum (D1, D2). Mevcut "geri/ileri restoration" testi kaldırılmalı.
