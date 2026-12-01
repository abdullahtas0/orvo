# Rakip Analizi: Riverpod (kaynak doğrulamalı) — 2026-12-01

## 0. İncelenen sürümler ve yöntem

| Paket | Sürüm (pub.dev latest) | Yayın tarihi | pub puanı | Platform etiketleri (score API) |
|---|---|---|---|---|
| riverpod | **3.5.0** | 2026-11-06 | 160/160 | android, ios, windows, linux, macos, **web**, `is:wasm-ready`, `is:flutter-favorite` |
| flutter_riverpod | **3.5.0** | 2026-11-06 | **140/160** | android, ios, windows, linux, macos (**web yok, wasm-ready yok**) |
| hooks_riverpod | 3.5.0 | 2026-11-06 | 150/160 | web yok |
| riverpod_annotation | 4.0.8 | 2026-11-06 | 130/160 | web + wasm-ready |
| riverpod_generator | 4.0.10 | 2026-11-06 | 130/160 | native (build-time aracı) |
| riverpod_lint | 3.2.0 | 2026-11-06 | 130/160 | native; `analysis_server_plugin ^0.3.0` tabanlı |
| riverpod_sqflite (resmi Storage) | 0.4.8 | 2026-11-06 | 150/160 | android, ios, macos, wasm-ready |
| riverpod_devtools (3. parti, yutsuki3) | 1.3.1 | 2026-11-28 | — | Resmi değil (publisherId: null) |

Not: Görevde "3.5.0, 2026-11-29 itibarıyla" deniyor; doğrulandı: riverpod 3.5.0 hâlâ latest, yayın tarihi 2026-11-06. 3.5.0 sonrası yayın yok; master'da bazı düzeltmeler (ör. #4806) yayınlanmamış durumda.

Kanıt kaynakları: pub.dev tarball'ları (`scratchpad/src/<paket>/`), `https://pub.dev/api/packages/<n>/score`, `https://pub.dev/packages/flutter_riverpod/score` (HTML), riverpod.dev doküman sayfaları, GitHub API (rrousselGit/riverpod, abdullahtas0 token'ı). Hiçbir paket kodu çalıştırılmadı.

Gösterim: ✅ yerleşik · 🟡 kısmi / experimental / ek paket gerekir · ❌ yok

---

## 1. Özet matris

| # | Boyut | Durum | Tek satır özet |
|---|---|---|---|
| 1 | App lifecycle (arka plan/ön plan, görünmezlik) | 🟡 | TickerMode ile görünmeyen widget'ların abonelikleri pause edilir; **AppLifecycleState entegrasyonu ve resume'da refetch yok** (#1038 açık, 2021'den beri) |
| 2 | State restoration / process death | ❌ | RestorationMixin/RestorationScope entegrasyonu yok; maintainer reddetti (#1313) |
| 3 | Async iptal & eşzamanlılık | 🟡 | `ref.onDispose`, `ref.mounted`, rebuild'de yeni `Ref`; ama mutation'larda **hiç concurrency politikası yok** (drop/restart/queue/debounce yok) |
| 4 | Query/cache semantiği | 🟡 | Otomatik retry + exponential backoff ✅, SWR benzeri `isRefreshing` ✅, provider-anahtarı bazlı dedupe ✅; **staleTime/cacheTime yok** (#1664 açık, 31 tepki), reconnect refetch yok |
| 5 | Pagination / infinite list | ❌ | Yerleşik API yok; sadece family/örnek pattern |
| 6 | Persistence / offline | 🟡 | `experimental/persist.dart` (`Notifier.persist`, `Storage`, `StorageCacheTime`), `riverpod_sqflite`; experimental, sadece Notifier'lar; offline mutation kuyruğu yok |
| 7 | DevTools | 🟡 | Resmi extension (riverpod paketinde gömülü): provider listesi, değerler, bağımlılıklar, frame/time-travel (opt-in), jump-to-source; **mutation olayları DevTools'a gitmiyor**; resmi grafik görünümü için #1039 hâlâ açık |
| 8 | Test ergonomisi | ✅ | `ProviderContainer.test`, `overrideWith/overrideWithValue/overrideWithBuild`, `tester.container()`, `Storage.inMemory()`; yerleşik fake-time API yok |
| 9 | Diamond / scheduling / deadlock | 🟡 | Pull-tabanlı flush ile glitch-free; ama scheduler exception'da kalıcı kilitleniyor (#4808 **açık**, 3.5.0 kodunda hâlâ try/finally yok); TickerMode+diamond hataları ancak 3.5.0'da düzeldi |
| 10 | Disposal & bellek | ✅/🟡 | Codegen'de autoDispose varsayılan, manuel provider'larda `isAutoDispose = false` varsayılan; son sürümlerde birkaç sızıntı düzeltildi (DevTools RAM #4870) |
| 11 | Web/Wasm | 🟡 | Saf `riverpod` web+wasm-ready; `flutter_riverpod`/`hooks_riverpod` pana tarafından **web uyumsuz** işaretli (lib içinde `flutter_test` import'u) |
| 12 | DI / scoping | ✅ | Overrides, iç içe `ProviderScope`/`ProviderContainer(parent:)`, `dependencies`, family; scoped family hataları var (#4854 açık) |
| 13 | select / hata / codegen | ✅ | `select`, `selectAsync`, `AsyncValue` (sealed, `progress`, `retrying`, `isFromCache`), `ProviderException`; hata kodu taksonomisi yok; codegen opsiyonel |
| 14 | Güçlü yanlar | — | Bkz. §14 |

---

## 2. Boyut boyut kanıtlar

### 1) App lifecycle farkındalığı — 🟡

**Var olan:**
- `Consumer`/`ConsumerStatefulElement`, `TickerMode.getNotifier(context)` dinleyip görünmez olduğunda tüm abonelikleri `pause()`, görünür olunca `resume()` ediyor.
  - `flutter_riverpod@3.5.0:lib/src/core/consumer.dart:75` (doküman: "This is determined using [TickerMode.of], and will invoke [ProviderSubscription.pause]")
  - `flutter_riverpod@3.5.0:lib/src/core/consumer.dart:384-430` (`_tickerModeNotifier`, `_updateTickerModeNotifier`, `_updateTickerMode`)
  - CHANGELOG 3.0.0-dev.16: "Use TickerMode instead of Visibility for pausing out-of-view widgets".
- Provider tarafı yaşam döngüsü: `Ref.isPaused` (`riverpod@3.5.0:lib/src/core/ref.dart:133`), `onCancel` (`ref.dart:488`), `onResume` (`ref.dart:510`), `ProviderSubscription.pause()/resume()` (`lib/src/core/provider_subscription.dart:30,35`).
- Bir provider'ın tüm dinleyicileri pause ise provider da pause olur; `StreamProvider` pause'da `StreamSubscription`'ı da pause eder (CHANGELOG 3.0.0-dev.12 "Breaking").

**Olmayan:**
- `WidgetsBindingObserver` / `AppLifecycleState` kullanımı yok: `grep -i 'AppLifecycle|WidgetsBindingObserver'` → flutter_riverpod/hooks_riverpod/riverpod lib'lerinde 0 sonuç.
- Resume'da refetch: issue **#1038** "Add support for refreshing providers when a Flutter app goes from background to foreground" — **açık**, 8 tepki, 2021-12-31'den beri.
- Uygulama arka plana geçince provider'ları pause etme otomatik değil (TickerMode route/tab görünürlüğüyle ilgili; app background'u kapsamaz).

**Zayıflık/bug geçmişi:** Pause/resume mekanizması son 12 ayda çok sayıda hata üretti:
- 3.2.1: "resuming a paused provider could cause it to never notify its listener ever again".
- #4838 (kapalı 2026-07-29): ticker durumu geri yüklenmeyip abonelik sonsuza dek paused kalıyor (sessiz eski UI).
- #4882 (kapalı 2026-11-06, 3.5.0'da düzeldi): TickerMode resume + diamond bağımlılık → `setState() during build`.
- #4806 (kapalı 2026-11-15, 3.5.0'dan **sonra**, yayınlanmamış): arka plan + navigasyon sonrası kapalı aboneliğin yeniden kullanılması.

### 2) State restoration / Android process death — ❌

- `grep -i 'Restoration|restorationId'` → tüm paketlerde 0 sonuç.
- Issue **#1313** "Integrate with Flutter's restoration API" — kapalı (2024-09-21, 5 tepki). Maintainer yorumu (rrousselGit, 2024-09-21): *"I have no plan to use Flutter's restoration API after-all. Riverpod is not really for Transient UI state … Offline support should be enough."*
- Tek alternatif: experimental persist (bkz. §6) — bu disk kalıcılığıdır, restoration bundle değil (app güncellemesi/elle kapatma sonrası da veri kalır; şema migrasyonu kullanıcıya düşer).

**Fırsat:** Riverpod'un bilinçli olarak bıraktığı boşluk.

### 3) Async iptal ve eşzamanlılık — 🟡

**Var olan:**
- `Ref.onDispose` (`riverpod@3.5.0:lib/src/core/ref.dart:568`), `Ref.mounted` (`ref.dart:116`: `!_element._disposed && identical(_element.ref, this)` → eski build'in ref'i otomatik "unmounted" olur).
- Her rebuild'de yeni `Ref` (CHANGELOG 3.0.0-dev.12: "When a provider is rebuilt, a new Ref is now created"). 3.2.0'da `ref.mounted`'ın eski ref'lerde yanlışlıkla `true` döndüğü yarış durumu düzeltildi.
- Async rebuild sırasında eski bağımlılık abonelikleri yeni future tamamlanana kadar tutulur (#1253 kapalı, 13 tepki).
- `Ref.onManualInvalidation` (3.3.2-dev.1), `invalidate(asReload: true)`.
- `ProviderDisposedException` (3.5.0): `provider.future`, provider dispose olursa bununla tamamlanır (`lib/src/core/element.dart:63`).
- Debounce/iptal **yerleşik değil**, doküman tarifi: riverpod.dev/docs/how_to/cancel — `ref.onDispose(client.close)` + `Future.delayed` + `if (didDispose) throw Exception('Cancelled')` ile elle; `extension DebounceAndCancelExtension on Ref` örneği.

**Mutation eşzamanlılığı — ❌:**
- `riverpod@3.5.0:lib/src/core/mutations.dart:282`: *"Currently, mutations do not restrict concurrent calls in any capacity."*
- `MutationImpl.run` (`mutations.dart:406-438`): her çağrı bağımsız çalışır; drop/restart/queue/debounce/throttle yok.
- `Mutation.reset` uçuştaki run'ı mantıksal olarak geçersiz kılar (transaction rotasyonu, `mutations.dart:440-457`) ama işlemi iptal etmez (3.3.2 düzeltmesi).
- `MutationTransaction` üzerinde lifecycle hook isteği: #5019 açık.
- Debounce sonrası atılan exception'ların observer'a raporlanması: #4760 açık.

### 4) Query/cache semantiği — 🟡

| Özellik | Durum | Kanıt |
|---|---|---|
| Otomatik retry + exponential backoff | ✅ | `ProviderContainer.defaultRetry` — `riverpod@3.5.0:lib/src/core/provider_container.dart:1057-1071`: maxRetries=10, minDelay=200ms, ×2, maxDelay=6.4s; `Error` ve `ProviderException` retry edilmez. `typedef Retry = Duration? Function(int retryCount, Object error)` (`provider_container.dart:325`). Sıralama: `origin.retry ?? container.retry ?? defaultRetry` (`element.dart:818-819`), `Timer` ile (`element.dart:828`). Provider başına `retry:` ve `@Riverpod(retry:)` (`riverpod_annotation@4.0.8:lib/src/riverpod_annotation.dart:26,49`). `AsyncValue.retrying` (`async_value.dart:63`). |
| Retry jitter / iptal politikası / ağ-farkında retry | ❌ | Kodda jitter yok; bağımlılık değişince `_retryCount=0` (`element.dart:782`). |
| staleTime / cacheTime (keepAlive süreleri) | ❌ | `grep staleTime|cacheTime` sadece persist'te `StorageCacheTime` buluyor. Doküman (concepts2/auto_dispose): *"Currently, Riverpod does not offer a built-in way to keep state alive for a specific amount of time."* + elle `cacheFor` extension tarifi (`keepAlive()` + `Timer`). Issue **#1664** "Implement cacheTime/staleTime" — **açık**, 31 tepki; topluluk ayrı paket çıkardı (lucavenir/riverpod_swiss_knife, yorum 2025-12-04). |
| Stale-while-revalidate | 🟡 | Refresh sırasında önceki değer korunur: `AsyncValue.isRefreshing` (`async_value.dart:86`), `isReloading` (`:97`); persist'ten gelen veri `isFromCache` (`:68`). "Stale" zaman kavramı yok, sadece invalidate/refresh tetiklenince yeniden çekme. |
| Request dedupe | ✅ (yapısal) | Her provider (veya family+arg, `==` ile) tek element/tek future → aynı anahtara eşzamanlı okumalar tek isteği paylaşır. Ayrı bir "in-flight dedupe" API'si yok. |
| Refetch on reconnect / on focus / on resume | ❌ | `grep connectivity|reconnect` → 0. #1038 (resume) açık. |
| Polling / refetchInterval | ❌ | Yerleşik yok (elle `Timer` + `ref.invalidateSelf`). |
| `requireValue` ile senkron async birleştirme | ✅ | 3.1.0, `async_value.dart:600`. |

Retry bilinen hatalar: #4441 (kapalı) "Forever retry on second invalidate … asReload (3.0.3)".

### 5) Pagination / infinite list — ❌

- Kütüphanede pagination/infinite query sembolü yok; riverpod.dev sitemap'inde pagination sayfası yok (sadece `how_to/pull_to_refresh`).
- Önerilen yaklaşım family ile sayfa başına provider; bunun bile sorunu var: **#3602** "Pagination approach at pub example won't dispose fetchPackagesProvider of a page even if it's out of screen" — açık, 2 tepki (documentation).
- #2648 (kapalı) daha fazla gerçek dünya pagination dokümanı istiyordu.

**Fırsat:** TanStack `useInfiniteQuery` benzeri birinci sınıf API'nin tamamen boş olduğu alan.

### 6) Persistence / offline — 🟡 (experimental)

- Import yolu: `package:riverpod/experimental/persist.dart` / `package:flutter_riverpod/experimental/persist.dart`. Export'lar: `StorageOptions, PersistedData, Storage, StorageCacheTime, NotifierPersistX, PersistResult` (`riverpod@3.5.0:lib/experimental/persist.dart`).
- CHANGELOG 3.0.0-dev.12: *"Anything imported with package:riverpod/experimental/....dart are not stable features. They may be modified in breaking ways without a major version."* Doküman başlığı: "Offline persistence (experimental)".
- API: `NotifierPersistX.persist(storage, key:, encode:, decode:, options:)` — `riverpod@3.5.0:lib/src/core/provider/notifier_provider.dart:222-290`. İlk build'de okur, `listenSelf` ile her değişimde yazar; `destroyKey` farklıysa veya `expireAt` geçmişse siler.
- `StorageOptions(destroyKey, cacheTime = StorageCacheTime(Duration(days: 2)))` — `lib/src/core/persist.dart:17-44` (varsayılan **2 gün** TTL).
- `abstract base class Storage<KeyT, EncodedT>` (`persist.dart:96`), `Storage.inMemory()` test için (`persist.dart:110`, `_InMemoryPersist` `:142`).
- AsyncNotifier'da: `AsyncLoading` iken yazmaz, `AsyncError`'da **siler** (`notifier_provider.dart` `$AsyncNotifierBase._callEncode`).
- Codegen kısayolu: `@JsonPersist()` (`riverpod_annotation@4.0.8:lib/experimental/json_persist.dart:41`).
- Resmi depolama: `riverpod_sqflite 0.4.8` (`JsonSqFliteStorage`), sadece android/ios/macos.
- Sadece Notifier'lar persist edilebilir (doküman: *"Currently, only 'Notifiers' can be persisted."*).
- Mutations: `package:riverpod/experimental/mutation.dart` (`Mutation, MutationState{Idle,Pending,Success,Error}, MutationTransaction, MutationTarget`), doküman "Mutations (experimental)". **Offline mutation kuyruğu / replay / optimistic rollback yerleşik değil.**

Açık sorunlar: #4286 "`ref.watch(provider.future)` should rebuild with persisted state" (açık, 6 tepki; 3.0.0-dev.18'den beri `.future` persisted state'i varsayılan atlıyor); #4896 açık PR "skip persist decoding when the provider was disposed during the storage read".

### 7) DevTools — 🟡

**Resmi extension** riverpod paketinin içinde gömülü: `riverpod@3.5.0:extension/devtools/config.yaml` (`name: riverpod`, `requiresConnection: true`), derlenmiş web build `extension/devtools/build/`. PR **#4749** "Devtool" (merged 2026-05-02, 8 tepki; #1033'ü kapatır). PR özeti: provider'lar, frame'ler, state/notifier değerleri, bağımlılıklar, stack trace, fuzzy search, frame navigasyonu.

- Olay türleri (`riverpod@3.5.0:lib/src/core/devtool.dart`): `ProviderContainerAddEvent` (:492), `ProviderContainerDisposeEvent` (:504), `ProviderElementAddEvent` (:511), `ProviderElementDisposeEvent` (:524), `ProviderElementUpdateEvent` (:549), `ProviderDependencyChangeEvent` (:600); `ConsumerMeta` (:623).
- Time-travel: 3.5.0'dan itibaren **opt-in** — `debugTrackProviderHistory` (`devtool.dart:33-46`, varsayılan `false`). Neden: #4870 "Since v3.3.2: DevtoolObserver stores infinite events and fills up my RAM" (kapalı 2026-10-04).
- Jump-to-source: `debugTrackProviderCreation` (3.3.2-dev.1), `openInIDE` (`devtool.dart:52`).
- **Mutation olayları DevTools'a gitmiyor:** `DevtoolObserver` (`devtool.dart:653-698`) sadece container/provider add/update/unmount override ediyor; `ProviderObserver.mutationStart/Error/Success/Reset` (`provider_container.dart:1561-1596`) DevTools'ta kullanılmıyor.
- Grafik: resmi "Provider Hierarchy inspector" issue **#1039** hâlâ **açık** (66 tepki, devtool etiketi). Resmi extension'ın grafik görünümü olup olmadığını derlenmiş JS'den güvenilir şekilde çıkaramadım → **DOĞRULANAMADI** (sadece provider başına bağımlılık listesi doğrulandı).
- Timeline (Flutter Timeline/performance) entegrasyonu: **DOĞRULANAMADI**.
- 3. parti `riverpod_devtools 1.3.1` (yutsuki3, resmi değil): etkileşimli bağımlılık grafiği (watch/read/listen kenarları, statik analizle), state inspector + invalidate/refresh, event log, provider başına performans istatistikleri, **MCP sunucusu** (AI araçlarının canlı state okuması/değiştirmesi). Kaynak: `riverpod_devtools@1.3.1:README.md`, `pubspec.yaml`.

### 8) Test ergonomisi — ✅

- `ProviderContainer.test({parent, overrides, observers, retry})` — `riverpod@3.5.0:lib/src/core/provider_container.dart:1037-1051`; `addTearDown(container.dispose)` otomatik. 3.4.3'te `test` yerine `test_api`'ye geçildi (34 transitif paket azaldı).
- Override'lar: `overrideWith` (`functional_provider.dart:69`, `notifier_provider.dart:432`), `overrideWithValue` (`provider.dart:114`, `future_provider.dart:19`, `stream_provider.dart:20`), `overrideWithBuild` (Notifier.build'i tek başına mock'lamak: `notifier_provider.dart:448`, family: `family.dart:213`), `family.overrideWith2` (`family.dart:197`; eski `overrideWith` deprecated).
- Widget testi: `extension RiverpodWidgetTesterX on WidgetTester { container({of}) }` — `flutter_riverpod@3.5.0:lib/src/core/provider_scope.dart:449`.
- Testte retry kapatma: `ProviderContainer.test(retry: (_, _) => null)`.
- Persist için `Storage.inMemory()`.
- **Fake time:** Yerleşik saat/zamanlayıcı soyutlaması yok (persist hariç `package:clock` kullanımı: `notifier_provider.dart:279`). Retry `dart:async Timer` kullandığı için `fake_async` ile kontrol edilebilir olması beklenir ama test etmedim → yerleşik API ❌, fake_async uyumluluğu **DOĞRULANAMADI**.
- Bilinen: #4381 açık "Exception in tests: setState() or markNeedsBuild() called during build".

### 9) Glitch-free diamond, scheduling, deadlock — 🟡

- Model: dirty işaretleme + pull-tabanlı flush. `ProviderScheduler._performRefresh` (`riverpod@3.5.0:lib/src/core/scheduler.dart:188-199`): "refreshing a child will automatically refresh its parent when it will try to read it" → okunan provider önce bağımlılıklarını flush eder; bu diamond'da glitch'i önler. Flutter'da vsync/frame ile hizalanmış (`flutterVsyncs`, `provider_scope.dart:427`).
- Debug koruması: `debugNotifyDidBuild` — "Tried to rebuild … multiple times in the same frame" (`scheduler.dart:176-185`).
- **#4808** "Exception during ProviderScheduler._performRefresh permanently wedges the scheduler" — **açık**, 3 tepki (+1 ×3), bug + needs triage, 2026-07-13. 3.5.0 kaynağında doğrulandı: `_task()` (`scheduler.dart:156-174`) `_performRefresh()` çağrısını try/finally ile sarmıyor; exception sonrası `_pendingTask` null'lanmıyor → tüm `ref.listen` callback'leri uygulama genelinde duruyor. Maintainer (2026-07-26) bu StateError'ın "internal error" olduğunu, nedeninin ayrıca düzeltilmesi gerektiğini söylüyor; 2026-10-21'de entegrasyon testinde "iki koşudan birinde" yeniden görüldüğü raporlandı.
- İlgili: #4853 (kapalı) "Same-frame double-rebuild guard escape permanently poisons the element and breaks ProviderContainer.dispose()"; #4813 (kapalı PR) "defer duplicate scheduler refreshes".
- `markNeedsBuild called during build` ailesi: 3.3.2-dev.1, 3.4.0, 3.4.2 ("Those are tricky!"), 3.5.0'da ardışık düzeltmeler; #4285 (kapalı, 18 tepki) mutation'ı watch etmekle bu hata.
- Döngüsel bağımlılık: `CircularDependencyError` (`provider_container.dart:1619`); 3.5.0'da debug'da sonsuz döngüye giren kontrol düzeltildi (#4872/#4873).
- #4358 açık "Potential race condition"; #4739 açık "StreamProvider.future hangs indefinitely on cold providers …".

### 10) Disposal ve bellek — ✅/🟡

- v3'te `AutoDisposeX` tipleri birleşti: `Provider(isAutoDispose: true)` (CHANGELOG 3.0.0-dev.12).
- **Varsayılan:** manuel provider'larda `isAutoDispose = false` (`riverpod@3.5.0:lib/src/providers/provider.dart:24`, `future_provider.dart:107`); codegen'de `@riverpod` → `keepAlive = false` yani **autoDispose varsayılan** (`riverpod_annotation@4.0.8:lib/src/riverpod_annotation.dart:24`). Yani "v3'te autoDispose varsayılan" ifadesi sadece codegen için doğru.
- `ref.keepAlive()` → `KeepAliveLink` (`ref.dart:259`); weak listener (`ref.listen(..., weak: true)`, `ref.dart:772`) provider'ı başlatmaz/canlı tutmaz.
- Dispose zamanlaması: scheduler'ın bir sonraki task'ında (`scheduler.dart:209-247`).
- Mutation'lar dinlenmediğinde otomatik `MutationIdle`'a döner (`mutations.dart:270`).
- Son sızıntı düzeltmeleri: 3.4.0 "listener leak if ConsumerState.dispose threw"; 3.5.0 "StreamProvider retaining obsolete dependency subscriptions"; #4870 DevTools RAM (3.5.0'da history opt-in + 30 sn oturum düşürme).
- Lint: `only_use_keep_alive_inside_keep_alive` (riverpod_lint) — tartışmalı, #4334 açık, 12 tepki.

### 11) Web / Wasm — 🟡

- `riverpod` (saf Dart): `platform:web`, `runtime:web`, `is:wasm-ready` ✅.
- `flutter_riverpod 3.5.0`: etiketlerde **web yok, wasm-ready yok**. pub.dev score sayfası: *"Package not compatible with platform Web. Because: package:flutter_riverpod/flutter_riverpod.dart → src/internals.dart → src/core.dart → package:flutter_test/flutter_test.dart → … → flutter_test/src/platform.dart → dart:io"*.
  - Kök neden doğrulandı: `flutter_riverpod@3.5.0:pubspec.yaml:27` `flutter_test: sdk: flutter` **normal dependency**; `lib/src/core.dart:4` `import 'package:flutter_test/flutter_test.dart' as flutter_test;` — `RiverpodWidgetTesterX` (`provider_scope.dart:449`) için.
  - Pratikte web derlemesi: maintainer #4312'de (kapalı 2025-09-22) "In theory … it seems to be working fine on my hand" dedi; #4093 (kapalı) wasm şikayeti. Gerçek web/wasm derlemesini **çalıştırmadım → DOĞRULANAMADI**.
- **flutter_riverpod neden 140/160:** score sayfası kırılımı: Dart conventions 30/30, documentation 20/20, **platform 20/20** (6'nın 5'i yeterli), **static analysis 30/50** (5 sorun; ilk ikisi: `provider_scope.dart:435:11` "A value for optional parameter 'key' isn't ever given" (WARNING, `_UncontrolledProviderScope`), `lib/misc.dart:21:9` deprecated `ProviderTransformerContext` export'u (INFO)), dependencies 40/40. Yani −20 puanın tamamı statik analizden; web uyumsuzluğu puan düşürmüyor ama etiket kaybettiriyor. Kalan 3 analiz bulgusu sayfada gösterilmiyor → **DOĞRULANAMADI**.
- hooks_riverpod 150/160: static analysis 40/50 (3 sorun), web uyumsuz (aynı zincir).

### 12) DI / scoping — ✅

- `ProviderScope(overrides:, observers:, retry:)` (`flutter_riverpod@3.5.0:lib/src/core/provider_scope.dart:73-79`), `ProviderContainer(parent:, overrides:, …)` (`provider_container.dart:966`).
- İç içe scope ile override; scoped provider'lar `dependencies:` belirtmeli (`riverpod_annotation.dart:62-110`; `@Dependencies` `experimental/scope.dart:64`; lint `scoped_providers_should_specify_dependencies`, `provider_dependencies`).
- Family: `Provider.family`, arg `==` ile; 3.0'da `FamilyNotifier` kaldırıldı, Notifier constructor arg alır. `ProviderContainer.allProviders(family:)` (`provider_container.dart:1181`), `Override.origin` (3.1.0).
- Aynı container'da çift override hata (3.0).
- Bilinen sorunlar: #4854 açık "Family providers with dependencies don't re-scope in a child container if read through the root first"; #4447 açık `@Dependencies` lint iç override'ları görmüyor; 3.4.0/3.5.0'da scoped container'da `invalidate`/`exists` hataları düzeltildi.
- Context'siz okuma: global provider tanımı + `ProviderContainer` → Flutter dışı (Dart CLI/server) kullanım ✅.

### 13) Selective rebuild, hata yönetimi, codegen — ✅

- `select` (`riverpod@3.5.0:lib/src/core/modifiers/select.dart:70`), `selectAsync` (`modifiers/future.dart:159`); `provider.listenable` → `ValueListenable` (3.4.0); `CustomProviderListenable` ile özel modifier.
- v3'te tüm provider'lar `==` ile filtreler (`updateShouldNotify` override edilebilir).
- `AsyncValue` sealed (`async_value.dart:443`), `AsyncResult` (`:676`, Data|Error), `progress` (`:111`), `retrying`, `isFromCache`, `isRefreshing/isReloading`, `requireValue`. `AsyncValueIsLoadingException` (`:370`).
- Hatalar: `ref.watch/read` yeniden fırlatılan hatayı `ProviderException` ile sarar (`common/stack_trace.dart:40`); hatalar container'ın `Zone`'una raporlanır; `ProviderObserver.providerDidFail`. **Yapısal hata kodu / hata sınıflandırması (network/auth/validation) yok** — `Object error + StackTrace`.
- AsyncValue tasarımı tartışmalı: #4172 açık (39 tepki) "Reworking AsyncValue to be better suited for pattern matching"; #67 açık (36) AsyncValue birleştirme; #4264 açık (16) `copyWithPrevious` yerine ne kullanılacağı.
- Codegen: **opsiyonel**. 3.0'da mutation'lar codegen'siz çalışacak şekilde yeniden yazıldı (3.0.0-dev.16). Ancak sözdizimi ikiliği en çok istenen konu: **#4008** "[RFC]: Unified syntax for providers, without code-generation" açık, **215 tepki**; #4752 açık (57). Codegen generic provider'lar ve `@JsonPersist` gibi kısayollar veriyor.

### 14) Riverpod'un iyi yaptığı ve eşleşmemiz/geçmemiz gerekenler

1. **Compile-time güvenli global provider'lar + context'siz DI**, saf Dart çekirdek (CLI/server/test'te Flutter'sız).
2. **Otomatik retry + exponential backoff** varsayılan açık, container/provider bazında özelleştirilebilir; `AsyncValue.retrying`.
3. **Görünürlüğe göre otomatik pause** (TickerMode) — kullanıcı kodu gerektirmeden tab/route dışı widget'lar ağ/stream tüketmiyor.
4. **Test ergonomisi**: `ProviderContainer.test`, `overrideWithBuild`, tüm provider'lar ek kurulum olmadan mock'lanabilir, `tester.container()`.
5. **AsyncValue zenginliği**: refresh sırasında önceki veri, `progress`, cache kaynağı (`isFromCache`), sealed pattern matching.
6. **Lint + assist ekosistemi** (`riverpod_lint`, analysis_server_plugin tabanlı): dependency/scoping hatalarını derleme öncesi yakalıyor.
7. **Resmi DevTools extension** (paket içinde, ek kurulum yok) + jump-to-source + opt-in time-travel.
8. **Dağıtım/ekosistem**: Flutter Favorite, 4.6M+ indirme/30 gün (riverpod), 4046 like, 7432 GitHub yıldız, çok dilli doküman.
9. Weak listener, `ref.mounted`, `onManualInvalidation` gibi ince yaşam döngüsü kontrolleri.

---

## 3. En büyük 5 boşluk (yeni paket için fırsat)

1. **staleTime / cacheTime / refetch politikaları** (#1664 açık, 31 tepki; doküman "built-in yok" diyor) + reconnect/resume/polling refetch (#1038 açık).
2. **Mutation eşzamanlılık politikaları** (drop/restart/queue/debounce/throttle) — kaynakta açıkça "hiç kısıtlama yok" (`mutations.dart:282`); offline mutation kuyruğu/optimistic rollback yok; mutation'lar hâlâ experimental.
3. **App lifecycle + state restoration**: `AppLifecycleState` entegrasyonu yok; Flutter Restoration API'si maintainer tarafından reddedildi (#1313).
4. **Pagination / infinite list** birinci sınıf API'si yok (#3602 örnek bile dispose sorunlu).
5. **Scheduler sağlamlığı ve teşhis edilebilirlik**: #4808 (scheduler kalıcı kilitlenme, 3.5.0'da hâlâ var), art arda `markNeedsBuild during build` düzeltmeleri; DevTools'ta mutation olayları ve resmi grafik görünümü yok (#1039 açık, 66 tepki). Ek olarak flutter_riverpod'un `flutter_test` bağımlılığı yüzünden pana'da web uyumsuz görünmesi.

---

## 4. DOĞRULANAMADI listesi

- Resmi DevTools extension'ında bağımlılık **grafiği** görünümü olup olmadığı (derlenmiş JS; sadece provider başına bağımlılık verisi doğrulandı) ve Flutter Timeline entegrasyonu.
- `flutter_riverpod`'un gerçekten web/wasm'a derlenip çalıştığı (pana uyumsuz diyor; maintainer "teoride çalışıyor" diyor; derleme yapılmadı).
- flutter_riverpod static analysis'teki 5 sorundan gösterilmeyen 3'ü.
- Retry/keepAlive zamanlayıcılarının `fake_async` ile sorunsuz kontrolü (kod `Timer` kullanıyor, test edilmedi).
- #4806 düzeltmesinin hangi sürümde yayınlanacağı (3.5.0'dan sonra kapandı; yeni sürüm yok).
