# Bağımsız denetim: Riverpod + ortak ekosistem iddiaları (01.12.2026)

Yöntem: pub.dev'den bugün indirilen tarball'lar (`scratchpad/audit-src/<paket>/`, hiçbiri çalıştırılmadı): riverpod 3.5.0, flutter_riverpod 3.5.0, hooks_riverpod 3.5.0, riverpod_annotation 4.0.8, riverpod_lint 3.2.0, riverpod_sqflite 0.4.8, riverpod_devtools 1.3.1. pub.dev `/api/packages/<n>`, `/score`, `/metrics` (pana raporu bölümleri dahil). GitHub API yalnızca abdullahtas0 token'ıyla. riverpod.dev sayfaları curl ile alındı. Dart arşivi `VERSION` dosyaları, Flutter `releases_macos.json`, dart-lang/sdk CHANGELOG ve `sdk/lib/_internal/wasm/common/isolate_patch.dart`, build_runner CHANGELOG, yerel SDK `/Users/abdullahtas/Development/flutter` (Flutter 3.50.0, Dart 3.14.0).

Kısaltmalar: R = `docs/research/gap/riverpod.md`, OB = `docs/research/2026-11-29-ortak-baglam.md`, GM = `docs/research/gap-matrix.md`, ADR-xxxx = `docs/adr/xxxx-*.md`, V = `docs/VISION.md`. `rp@` = riverpod@3.5.0, `frp@` = flutter_riverpod@3.5.0.

## Önce YANLIŞ ve KISMEN olanlar

| İddia | Dosya | Hüküm | Doğru değer ve kaynak |
|---|---|---|---|
| "Analyzer'a bağlı paketler web/Wasm puanı alamıyor (riverpod_lint 130/160, signals_lint 140/160). Ana pakete girerse ana paket de 160'ı kaybeder." | ADR-0002:19 | **YANLIŞ** (puanlar doğru, sebep yanlış) | İki paket de pana'da **Platform support 20/20** alıyor. riverpod_lint −30: Documentation 0/20 (dartdoc %0, example yok) + Static analysis 40/50 (16 sorun). signals_lint −20: pubspec 0/10 (description çok kısa) + up-to-date deps 30/40 (analyzer 14 desteklenmiyor). Web etiketinin olmaması puan düşürmüyor. Kaynak: `pub.dev/api/packages/{riverpod_lint,signals_lint}/metrics` → `panaReport.report.sections` |
| "flutter_riverpod'un 140/160'ta kalmasının ve web uyumsuz sayılmasının sebebi bu: `flutter_test` normal bağımlılık…" | GM:55 | **KISMEN** | Web uyumsuzluğunun sebebi doğru (pana zinciri: `flutter_riverpod.dart → src/internals.dart → src/core.dart → flutter_test → … → dart:io`; `frp@pubspec.yaml:27-28`, `frp@lib/src/core.dart:4`). Ama **140 puanın sebebi değil**: Platform 20/20 ("5 of 6"), −20 tamamen **Static analysis 30/50** (5 sorun). R §11 de bunu söylüyor, yani GM kendi kaynağıyla çelişiyor. Kaynak: `pub.dev/api/packages/flutter_riverpod/metrics` |
| "flutter_riverpod'un 140/160'ta kalmasının ve web uyumsuz sayılmasının sebebi `flutter_test`'i normal bağımlılık olarak alması" | ADR-0002:14 | **KISMEN** | Yukarıdakiyle aynı. Web etiketi kaybı doğru, 140/160 statik analizden geliyor |
| Stabil "Flutter **3.50.0** (11.11.2026, Dart 3.14)" (29.11 itibarıyla güncel stabil olarak) | OB:6 | **KISMEN** | 3.50.0'ın tarihi doğru (2026-11-11T18:39Z) ve Dart 3.14.0 ile geliyor. Ama **Flutter 3.50.1 2026-11-20'de stable'a çıktı**, yani 29.11'deki güncel stabil 3.50.1'di. Kaynak: `storage.googleapis.com/flutter_infra_release/releases/releases_macos.json` |
| WASM bağlamında: "`TransferableTypedData` geçerli" | OB:8 | **KISMEN** (Wasm için okunursa yanlış) | dart2wasm'de `TransferableTypedData.fromList` **`UnsupportedError("TransferableTypedData.fromList")` fırlatıyor** (`dart-lang/sdk` main, `sdk/lib/_internal/wasm/common/isolate_patch.dart:158-162`). Yalnızca native'de geçerli. Aynı dosyada `Isolate.spawn` (:51) ve `ReceivePort` (:132) UnsupportedError, bu kısım doğru |
| riverpod "Olay kaydı / undo: ❌" | GM:30 | **KISMEN** | Uygulama düzeyinde undo API'si yok, doğru. Ama 3.5.0'da DevTools'ta opt-in frame geçmişi / time-travel var (`rp@lib/src/core/devtool.dart:28-46` `debugTrackProviderHistory`; CHANGELOG 3.5.0 "opt into time-travel history") ve `ProviderObserver` yaşam döngüsü olayları var. R §7 de bunu söylüyor. "❌" yerine "🟡 (yalnızca DevTools frame geçmişi, undo yok)" olmalı |
| "Riverpod'da `watch`/`read`/`listen` ayrımı en sık karışıklık kaynaklarından. Sadelik kaybı riverpod #4008'in ana konusu." | ADR-0006:6 | **KISMEN** | #4008 (açık, 215 tepki) gerçekten sadelikle ilgili ama ana konusu "Too many options / requires codegen": çok fazla provider tipi, codegen'siz family sözdizimi, `ref.read(provider.notifier).method()` karmaşası, codegen'siz mutation. watch/read/listen ayrımının "en sık karışıklık" olduğu iddiası issue'da geçmiyor → DOĞRULANAMADI. Kaynak: `gh api repos/rrousselGit/riverpod/issues/4008` gövdesi |
| riverpod_devtools 1.3.1 pub puanı "—" | R §0 tablo | **KISMEN** (eksik) | Score API: **160/160**, `platform:web`, `is:wasm-ready`, 5 like. publisherId null (resmi değil) ve yayın 2026-11-28 doğru |

## DOĞRULANAMADI

| İddia | Dosya | Hüküm | Not ve kaynak |
|---|---|---|---|
| riverpod 30 günlük indirme **4.72M** (29.11) | OB:10 | DOĞRULANAMADI | Geçmiş anlık görüntü yeniden üretilemiyor. Bugün `downloadCount30Days` = **4,663,170**. Like 4046 ve puan 160 DOĞRU |
| state_beacon 4.0.0 **6.58K**/49/160 | OB:10 | DOĞRULANAMADI (indirme) | Bugün 6,529. 49 like, 160 puan, 4.0.0 (2026-11-21) DOĞRU |
| "docs ChangeNotifier/ValueNotifier vurgusunu güçlendirdi" | OB:11 | DOĞRULANAMADI | Ölçülebilir bir kaynak verilmemiş. "3.50'de yeni yerleşik state primitive yok" kısmı tutarlı: ChangeNotifier/ValueNotifier/Listenable yeni değil, `package:listen`'e taşındı (yerel SDK `packages/flutter/lib/foundation.dart:14`) |
| Resmi DevTools uzantısında graf görünümü var mı | R §7, §4; GM:63; OB:22 ("graf yok"); GM:26 ("hiyerarşi yok") | DOĞRULANAMADI (güçlü dolaylı kanıt: yok) | `rp@extension/devtools/build/main.dart.js` içinde "Graph/Hierarchy" UI metni yok (yalnızca `AltGraph` tuş adı). Frame UI metinleri var ("Previous frame", "No frames with state changes"). #1039 hâlâ açık. "Timeline" geçişleri yalnızca vm_service API adları (`getVMTimeline` vb.), UI değil |
| flutter_riverpod gerçekten web/Wasm'da derleniyor mu | R §11 | DOĞRULANAMADI (derleme yapılmadı) | #4312'deki bakıcı alıntısı doğru: "In theory. It's possible that I made a mistake, but it seems to be working fine on my hand." (rrousselGit, 2025-09-18) |
| flutter_riverpod'un gösterilmeyen 3 statik analiz sorunu | R §11 | DOĞRULANAMADI | Pana raporu "Found 5 issues. Showing the first 2" diyor. Gösterilen iki sorun doğru: `provider_scope.dart:435:11` WARNING, `lib/misc.dart:21:9` INFO |
| Retry/keepAlive timer'ları `fake_async` ile kontrol edilebilir mi | R §8; GM:29 | DOĞRULANAMADI | Kod `dart:async` `Timer` kullanıyor (`rp@element.dart:827`). Test çalıştırılmadı |

## DOĞRU

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| riverpod 3.5.0, 2026-11-06, 160/160, android/ios/windows/linux/macos/web, wasm-ready, flutter-favorite | R §0 | DOĞRU | score API |
| flutter_riverpod 3.5.0, 140/160, web yok, wasm-ready yok | R §0, GM:33 | DOĞRU | score API |
| hooks_riverpod 3.5.0, 150/160, web yok; static analysis 40/50 (3 sorun), aynı zincir | R §0, §11 | DOĞRU | metrics pana raporu |
| riverpod_annotation 4.0.8, 130/160, web + wasm-ready | R §0 | DOĞRU | score API |
| riverpod_generator 4.0.10, 130/160, native | R §0 | DOĞRU | score API |
| riverpod_lint 3.2.0, 130/160, native, `analysis_server_plugin: ^0.3.0` | R §0 | DOĞRU | score API; `riverpod_lint@3.2.0:pubspec.yaml` |
| riverpod_sqflite 0.4.8, 150/160, android/ios/macos, wasm-ready | R §0 | DOĞRU | score API |
| riverpod_devtools 1.3.1, 2026-11-28, publisherId null | R §0 | DOĞRU | `/api/packages/riverpod_devtools/publisher` |
| 3.5.0 sonrası yayın yok; #4806 3.5.0'dan sonra (2026-11-15) kapandı, yayınlanmadı | R §0, §1, §4 sonu | DOĞRU | versions listesi (son: 3.5.0); issue timeline |
| Consumer TickerMode ile pause/resume; doküman satırı | R §1, `frp@consumer.dart:75` | DOĞRU | satır 75 "This is determined using [TickerMode.of], and will invoke [ProviderSubscription.pause]" |
| `_tickerModeNotifier`, `_updateTickerModeNotifier`, `_updateTickerMode` | R §1, `frp@consumer.dart:384-430` | DOĞRU | satırlar 384, 409, 420 |
| CHANGELOG 3.0.0-dev.16 "Use TickerMode instead of Visibility…" | R §1 | DOĞRU | rp CHANGELOG |
| `Ref.isPaused` `ref.dart:133` | R §1 | DOĞRU (±1) | aslında satır 132. 3.2.0'da eklendi |
| `onCancel` `ref.dart:488`, `onResume` `:510`, `onDispose` `:568`, `mounted` `:116` (`!_element._disposed && identical(_element.ref, this)`), `keepAlive` `:259`, `weak` `:772` | R §1, §3, §10 | DOĞRU | birebir satırlar |
| `ProviderSubscription.pause()/resume()` `provider_subscription.dart:30,35` | R §1 | DOĞRU | |
| Tüm dinleyiciler pause ise provider pause; StreamProvider subscription'ı pause eder (3.0.0-dev.12 Breaking) | R §1 | DOĞRU | CHANGELOG |
| riverpod/flutter_riverpod/hooks_riverpod lib'lerinde `AppLifecycle`/`WidgetsBindingObserver`/`Restoration` 0 sonuç | R §1, §2 | DOĞRU | grep = 0 |
| #1038 açık, 8 tepki, 2021-12-31, başlık uyuyor (issue) | R §1, GM:22 | DOĞRU | GitHub API |
| 3.2.1 "resuming a paused provider could cause it to never notify…" | R §1 | DOĞRU | CHANGELOG |
| #4838 kapalı 2026-07-29, ticker durumu geri yüklenmiyor (issue) | R §1 | DOĞRU | GitHub API |
| #4882 kapalı 2026-11-06, TickerMode resume + diamond → setState during build, 3.5.0'da düzeldi (issue) | R §1 | DOĞRU | GitHub API; CHANGELOG 3.5.0 |
| #4806 arka plan + navigasyon sonrası kapalı subscription yeniden kullanımı (issue) | R §1 | DOĞRU | GitHub API |
| #1313 kapalı 2024-09-21, 5 tepki, bakıcı alıntısı (issue) | R §2, GM:18, GM:39 | DOĞRU | yorum rrousselGit 2024-09-21 birebir |
| CHANGELOG 3.0.0-dev.12 "When a provider is rebuilt, a new `Ref` is now created"; 3.2.0 stale ref `mounted` düzeltmesi | R §3 | DOĞRU | CHANGELOG |
| #1253 kapalı, 13 tepki; async rebuild'de eski abonelikler tamamlanana kadar tutulur (issue) | R §3 | DOĞRU | GitHub API; CHANGELOG dev.12 |
| `Ref.onManualInvalidation` 3.3.2-dev.1; `invalidate(asReload:)` | R §3 | DOĞRU | CHANGELOG; `ref.dart:335` |
| `ProviderDisposedException` 3.5.0, `element.dart:63` | R §3 | DOĞRU | |
| riverpod.dev/docs/how_to/cancel: `didDispose`, `'Cancelled'`, `DebounceAndCancelExtension` | R §3 | DOĞRU | sayfa HTML |
| `mutations.dart:282` "Currently, mutations do not restrict concurrent calls in any capacity." | R §3, GM:20, R §3 sonu | DOĞRU | birebir |
| `MutationImpl.run` 406-438, `reset` 440-457 transaction rotasyonu; reset iptal etmiyor | R §3 | DOĞRU | satırlar ~405-457; CHANGELOG 3.3.2 |
| #5019 açık (issue), #4760 açık (issue) | R §3 | DOĞRU | GitHub API |
| `defaultRetry` 1057-1071: 10 deneme, 200ms, ×2, 6.4s, `Error`/`ProviderException` retry yok | R §4, GM:23 | DOĞRU | `provider_container.dart:1057-1071` |
| `typedef Retry` `provider_container.dart:325` | R §4 | DOĞRU | |
| `origin.retry ?? container.retry ?? defaultRetry` `element.dart:818-819`, `Timer` `:828`, `_retryCount=0` `:782` | R §4 | DOĞRU (±1) | 818-819, 827, 781 |
| `@Riverpod(retry:)` `riverpod_annotation.dart:26,49`; `keepAlive = false` `:24` | R §4, §10 | DOĞRU | |
| `AsyncValue` `retrying :63`, `isFromCache :68`, `isRefreshing :86`, `isReloading :97`, `progress :111`, `AsyncValueIsLoadingException :370`, sealed `:443`, `requireValue :600`, `AsyncResult :676` | R §4, §13 | DOĞRU | birebir |
| Jitter yok | R §4 | DOĞRU | `Random`/jitter grep 0 |
| `staleTime|cacheTime` yalnızca persist `StorageCacheTime` | R §4 | DOĞRU | grep |
| Doküman: "Currently, Riverpod does not offer a built-in way to keep state alive for a specific amount of time." + Timer/keepAlive tarifi | R §4 | DOĞRU | riverpod.dev/docs/concepts2/auto_dispose |
| #1664 açık, 31 tepki (issue); lucavenir/riverpod_swiss_knife yorumu 2025-12-04 | R §4, GM:21, OB:14, V:27 | DOĞRU | GitHub API |
| connectivity/reconnect grep 0 | R §4 | DOĞRU | |
| `requireValue` ile birleştirme 3.1.0 | R §4 | DOĞRU | CHANGELOG 3.1.0 |
| #4441 kapalı "Forever retry on second invalidate … asReload (3.0.3)" (issue) | R §4 | DOĞRU | |
| Sitemap'te pagination sayfası yok, yalnızca `how_to/pull_to_refresh` | R §5 | DOĞRU | riverpod.dev/sitemap.xml |
| #3602 açık, 2 tepki, documentation (issue) | R §5, GM:24 | DOĞRU | |
| #2648 kapalı, pagination dokümanı isteği (issue) | R §5 | DOĞRU | |
| `experimental/persist.dart` export'ları (6 sembol) | R §6 | DOĞRU | |
| "Anything imported with package:riverpod/experimental/....dart are not stable features" | R §6 | DOĞRU | CHANGELOG 3.0 notu |
| Doküman başlıkları "Offline persistence (experimental)", "Mutations (experimental)" | R §6 | DOĞRU | riverpod.dev `<h1>` |
| `NotifierPersistX.persist` `notifier_provider.dart:222-290`; `listenSelf` ile yazma; destroyKey/expireAt silme; `clock` `:279` | R §6, §8 | DOĞRU | extension 222'de başlıyor, `persist` ~240 |
| `StorageOptions` 17-44, varsayılan 2 gün; `Storage` `:96`; `Storage.inMemory` `:110`; `_InMemoryPersist` `:142` | R §6 | DOĞRU | `rp@lib/src/core/persist.dart` |
| AsyncLoading'de yazmaz, AsyncError'da siler (`_callEncode`) | R §6 | DOĞRU | notifier_provider.dart ~325-328 |
| `@JsonPersist()` `json_persist.dart:41` | R §6 | DOĞRU | |
| `riverpod_sqflite` `JsonSqFliteStorage` | R §6 | DOĞRU | `lib/src/riverpod_sqflite.dart:18` |
| "Currently, only "Notifiers" can be persisted." | R §6 | DOĞRU | riverpod.dev/docs/concepts2/offline |
| `experimental/mutation.dart` export'ları | R §6 | DOĞRU | |
| #4286 açık, 6 tepki (issue); dev.18'de `.future` persisted state'i atlıyor | R §6 | DOĞRU | GitHub API; CHANGELOG dev.18 |
| #4896 açık **PR** | R §6 | DOĞRU | |
| `extension/devtools/config.yaml` `name: riverpod`, `requiresConnection: true`; `build/` | R §7 | DOĞRU | |
| PR #4749 "Devtool" merged 2026-05-02, 8 tepki, "fixes #1033" | R §7 | DOĞRU | GitHub API; #1033 aynı gün kapandı |
| devtool.dart olay sınıfları :492, :504, :511, :524, :549, :600, `ConsumerMeta` :623, `openInIDE` :52 | R §7 | DOĞRU | birebir |
| `debugTrackProviderHistory` 33-46 varsayılan false; 3.5.0 opt-in; 30 sn oturum | R §7, §10 | DOĞRU | devtool.dart; CHANGELOG 3.5.0 |
| #4870 kapalı 2026-10-04, başlık uyuyor (issue) | R §7, §10 | DOĞRU | |
| `debugTrackProviderCreation` 3.3.2-dev.1 | R §7 | DOĞRU | |
| `DevtoolObserver` yalnızca container/provider add/update/unmount override ediyor, mutation yok; `mutationReset/Start/Error/Success` 1561-1596 | R §7, GM:26, OB:22 | DOĞRU | devtool.dart ~653-698; provider_container.dart 1561/1573/1584/1596 |
| #1039 açık, 66 tepki, devtool etiketi (issue), "5 yıl" | R §7, GM:26, OB:14, ADR-0015:6, V:28 | DOĞRU | 2021-12-31'de açıldı (~4 yıl 11 ay) |
| riverpod_devtools README: graf, inspector, perf, event log, MCP | R §7 | DOĞRU | `riverpod_devtools@1.3.1:README.md:12-17` |
| `ProviderContainer.test` 1037-1051, `addTearDown`; 3.4.3 `test_api`, 34 transitif paket | R §8 | DOĞRU | provider_container.dart; CHANGELOG 3.4.3; `framework.dart:14` |
| `overrideWith` `functional_provider.dart:69`, `notifier_provider.dart:432`; `overrideWithValue` `provider.dart:114`, `future_provider.dart:19`, `stream_provider.dart:20`; `overrideWithBuild` `notifier_provider.dart:448`, `family.dart:213`; `overrideWith2` `family.dart:197`, eski deprecated | R §8 | DOĞRU | birebir; `family.dart:182` @Deprecated |
| `RiverpodWidgetTesterX` `frp@provider_scope.dart:449` | R §8, §11 | DOĞRU | |
| #4381 açık (issue) | R §8 | DOĞRU | |
| `_performRefresh` 188-199 + yorum; `debugNotifyDidBuild` 176-185; `flutterVsyncs` `provider_scope.dart:427` | R §9 | DOĞRU | scheduler.dart |
| #4808 açık, 3 tepki (+1×3), bug + needs triage, 2026-07-13; `_task()` 156-174'te try/finally yok; bakıcı 2026-07-26; 2026-10-21 "one run in two" | R §9, GM:28, GM:59, OB:14, OB:22, ADR-0007:6 | DOĞRU | GitHub API + yorumlar; issue gövdesi "`ref.listen`/`listenManual` callbacks stop firing app-wide" |
| #4853 kapalı (issue); #4813 kapalı, merge edilmemiş PR | R §9 | DOĞRU | |
| 3.3.2-dev.1, 3.4.0, 3.4.2 ("Those are tricky!"), 3.5.0 markNeedsBuild düzeltmeleri; #4285 kapalı 18 tepki | R §9 | DOĞRU | CHANGELOG; GitHub API |
| `CircularDependencyError` `provider_container.dart:1619`; #4872 (issue) / #4873 (merged PR) 3.5.0 | R §9 | DOĞRU | |
| #4358 açık, #4739 açık (issue) | R §9 | DOĞRU | |
| `isAutoDispose = false` `provider.dart:24`, `future_provider.dart:107`; v3 `Provider(isAutoDispose: true)` | R §10 | DOĞRU | CHANGELOG dev.12 |
| Dispose 209-247 | R §10 | DOĞRU | scheduler.dart `scheduleProviderDispose`/`_performDispose` |
| `mutations.dart:270` dinlenmeyince MutationIdle | R §10 | DOĞRU | |
| 3.4.0 listener leak; 3.5.0 StreamProvider eski subscription | R §10 | DOĞRU | CHANGELOG |
| #4334 açık, 12 tepki, linter (issue) | R §10 | DOĞRU | |
| pana: "Package not compatible with platform Web … dart:io" zinciri | R §11 | DOĞRU | metrics pana raporu |
| `frp@pubspec.yaml:27` `flutter_test: sdk: flutter` normal bağımlılık; `core.dart:4` import | R §11, GM:55 | DOĞRU | |
| flutter_riverpod kırılımı 30/20/20/30/40 | R §11 | DOĞRU | metrics pana raporu |
| #4312 kapalı 2025-09-22 (issue); #4093 kapalı wasm (issue) | R §11 | DOĞRU | |
| `ProviderScope(overrides, observers, retry)` 73-79; `ProviderContainer(parent:…)` `:966`; `allProviders(family:)` `:1181`; `Override.origin` 3.1.0 | R §12 | DOĞRU | |
| `dependencies` doküman 62-110; `@Dependencies` `experimental/scope.dart:64`; lint'ler var | R §12 | DOĞRU | riverpod_lint lib/src/lints/ |
| FamilyNotifier kaldırıldı; çift override hata | R §12 | DOĞRU | CHANGELOG 3.0 dev |
| #4854 açık, #4447 açık (issue) | R §12 | DOĞRU | |
| `select` `select.dart:70`; `selectAsync` `future.dart:159`; `.listenable` 3.4.0; `CustomProviderListenable` | R §13 | DOĞRU | |
| v3'te tüm provider'lar `==` ile filtreler | R §13 | DOĞRU | CHANGELOG dev.12 Breaking |
| `ProviderException` `common/stack_trace.dart:40` | R §13 | DOĞRU | |
| #4172 açık 39; #67 açık 36; #4264 açık 16 (issue) | R §13, OB:14, ADR-0008:15, ADR-0009:6 | DOĞRU | GitHub API |
| #4008 açık, 215 tepki, 202 yorum; #4752 açık 57 (issue) | R §13, OB:14, V:25 | DOĞRU | GitHub API |
| Mutation'lar codegen'siz (3.0.0-dev.16) | R §13 | DOĞRU | CHANGELOG |
| 4.6M+ indirme/30 gün, 4046 like, 7432 yıldız, Flutter Favorite | R §14 | DOĞRU | score API (4,663,170); repo API |
| Açık issue etiketleri: 21 bug / 75 enhancement / 38 documentation / 15 linter | OB:14 | DOĞRU | search API `is:issue is:open label:X` |
| #4758 "Add coding agent skills for Riverpod" açık, 20 tepki (issue) | OB:14, V:30 | DOĞRU | |
| `ProviderPointerManager` O(1); graf `subscriptions`/`dependents`, ayrı `_dependency` alanı yok; `_mustRecomputeState`; Task dedupe (`Task._completed`); `pump`; `copyWithPrevious` `@internal` | OB:22 | DOĞRU | provider_container.dart:327-341, :1123; element.dart:470-483; scheduler.dart:4-17; async_value.dart:634 |
| `select` "eşik filtresi" | OB:22 | DOĞRU (belirsiz ifade) | `select.dart:113-116`: seçilen değer `!=` ise bildirir |
| Dart 3.14.1 stabil, 17.11.2026 | OB:6 | DOĞRU (29.11 itibarıyla) | dart-archive `3.14.1/VERSION` date 2026-11-17. Not: **3.14.2 bugün (2026-12-01) çıktı** |
| Primary constructors 3.13, private named params 3.12, records/sealed/patterns 3.0, extension types 3.3 | OB:6 | DOĞRU | dart-lang/sdk CHANGELOG (3.13.0 "adds primary constructors", 3.12.0 "Private named parameters") |
| `FutureRecord2..9` `dart:async`, `@Since("3.0")` | OB:6, ADR-0009:11 | DOĞRU | yerel SDK `lib/async/future_extensions.dart:79-80` vd.; 8 extension (2-9) |
| Makrolar Ocak 2025'te iptal | OB:7, ADR-0003:6 | DOĞRU | dart.dev: 29.01.2025, "we've made the difficult decision to stop our work on macros" |
| `dart-lang/language#4154` "Augmentations" açık, son güncelleme 25.02.2026; augmentations hâlâ yok | OB:7, ADR-0003:6 | DOĞRU | GitHub API `updated_at 2026-02-25`; SDK CHANGELOG'da augmentation girişi yok |
| build_runner 2.17.1; 2.13: 1.4–4×; 2.14: incremental 2× + AOT varsayılan + JIT fallback | OB:7 | DOĞRU | pub.dev (2026-10-14); build_runner CHANGELOG |
| Analyzer plugin sistemi 3.10+; `analysis_server_plugin` 0.3.26 | OB:7 | DOĞRU | SDK CHANGELOG 3.10.0; pub.dev (2026-10-29) |
| dart2wasm'de `dart.library.isolate == false`; `Isolate.spawn`/`ReceivePort` UnsupportedError; JS'de de isolate yok | OB:8, ADR-0016:8, ADR-0017:12 | DOĞRU | yerel `lib/libraries.json`: `wasm_common.isolate.support_conditional_import: false` (dart2js/ddc de false); wasm isolate_patch.dart:51,132 |
| Flutter `compute` web'de mevcut event loop'ta koşar | OB:8, ADR-0016:8 | DOĞRU | yerel `foundation/_isolates_web.dart`: `await null; return callback(message);` |
| `Isolate.run` Dart 2.19'dan beri | OB:8 | DOĞRU | yerel `lib/isolate/isolate.dart:252` `@Since("2.19")` |
| Record yapısal `==`; List/Set/Map referans `==` | OB:9 | DOĞRU | dil semantiği |
| Flutter Options sayfası tek topluluk paketi önermiyor | OB:11 | DOĞRU | docs.flutter.dev/data-and-backend/state-mgmt/options (pub.dev topic'ine yönlendiriyor) |
| Simple tutorial ve Architecture DI provider kullanıyor | OB:11 | DOĞRU | `.../state-mgmt/simple` ("we are going to be using the provider package"); `app-architecture/case-study/dependency-injection` |
| Flutter 3.50'de ChangeNotifier/ValueNotifier/Listenable `package:listen` 1.0.1'e taşındı, `foundation.dart:14` | GM:56 | DOĞRU | yerel SDK `foundation.dart:14`; flutter pubspec `listen: ^1.0.1` |
| state_beacon #194 açık; bakıcı "Dart Futures are not cancellable" | OB:19 | DOĞRU (not) | repo `zupat/dart_beacon`. Bakıcı (OWNER) issue sahibinin cümlesini alıntılayıp onaylıyor: "As you noted: 'Dart Futures are not cancellable'" |
| GM riverpod hücreleri: iptal 🟡 `ref.onDispose`; mutation ❌; staleTime ❌ (#1664); dönüşte tazeleme ❌ (#1038); retry ✅; sayfalama ❌ (#3602); persistence 🟡; scheduler ❌ (#4808); codegen opsiyonel; context'siz ✅; pub.dev 160+wasm / flutter_riverpod 140 web yok | GM:19-33 | DOĞRU | yukarıdaki satırlar |
| riverpod `ProviderScope` + `ref` context'siz erişim | ADR-0005:6 | DOĞRU | |
