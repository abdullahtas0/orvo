# Rakip Analizi: provider, signals, mobx, flutter_hooks ve Flutter SDK

Tarih: 2026-12-01. Bu rapor yalnızca kaynağa dayanıyor. Paketler pub.dev arşivlerinden indirilip okundu, Flutter SDK yerel kurulumdan okundu (read-only), issue verileri GitHub API'den `abdullahtas0` token'ı ile çekildi.

Gösterim: ✅ var (birinci sınıf) · 🟡 kısmi / elle kurulur / sorunlu · ❌ yok · **DOĞRULANAMADI** kaynaktan kanıtlanamadı.
Kanıt formatı: `paket@sürüm:lib/yol.dart:satır` + sembol, ya da `repo#no [durum] +tepki`.

---

## 0. İncelenen sürümler (pub.dev, `latest`)

| Paket | Sürüm | Yayın tarihi | Puan | Like | 30g indirme | Notlar |
|---|---|---|---|---|---|---|
| provider | 6.1.5+1 | 2025-08-19 | 150/160 | 11015 | 1 069 520 | Flutter Favorite; 10 puan "static analysis" kaybı |
| signals (şemsiye) | 7.1.0 | 2026-05-29 | 160/160 | 714 | 24 845 | signals_core + signals_flutter + signals_hooks'u export eder |
| signals_flutter | 7.1.0 | 2026-05-29 | 150/160 | 93 | 35 627 | |
| signals_core | 7.0.0 | 2026-05-26 | 150/160 | 12 | 39 246 | preact_signals 7.0.0 üzerine kurulu |
| preact_signals | 7.0.0 | 2026-05-26 | – | – | – | reaktif çekirdek |
| signals_hooks | 7.1.0 | 2026-05-29 | – | – | – | |
| mobx | 2.7.0 | 2026-09-11 | 160/160 | 1333 | 122 392 | Flutter Favorite |
| flutter_mobx | 2.4.0 | 2026-09-11 | 160/160 | 720 | 117 493 | `provider ^6.1.5+1`'e bağımlı |
| mobx_codegen | 2.8.0 | 2026-09-11 | – | – | – | |
| flutter_hooks | 0.21.4 | 2026-11-06 | 160/160 | 2431 | 449 613 | min Flutter 3.47.0 |

Yerel Flutter SDK: **3.50.0 stable**, framework `ab2912035e` (2026-11-09), Dart 3.14.0, DevTools 2.61.0 (`/Users/abdullahtas/Development/flutter/bin/cache/flutter.version.json`).

Repo sağlığı (GitHub API, 2026-12-01):

| Repo | Yıldız | Açık issue+PR | Son commit | Son pub sürümü |
|---|---|---|---|---|
| rrousselGit/provider | 5248 | 44 | 2026-09-29 (#924) | 2025-08-19, yani **15 aydır sürüm yok** |
| rodydavis/signals.dart | 826 | 37 | 2026-11-06 (#511) | 2026-05-29 |
| mobxjs/mobx.dart | 2464 | 71 | 2026-10-23 (#1095) | 2026-09-11 |

---

## 1. Özet matris

| # | Boyut | provider 6.1.5+1 | signals 7.1.0 | mobx 2.7.0 / flutter_mobx 2.4.0 | flutter_hooks 0.21.4 | Flutter SDK 3.50 |
|---|---|---|---|---|---|---|
| 1 | Uygulama yaşam döngüsü (arka plan/devam, duraklatma, devamda yeniden çekme) | ❌ | 🟡 sadece global bir sinyal; pause/refetch yok, kurulumda hata var | ❌ | 🟡 `useAppLifecycleState` | ✅ temel API var (`AppLifecycleListener`) |
| 2 | State restoration / process death | ❌ | ❌ | ❌ | ❌ | ✅ `RestorationMixin` ve `RestorableProperty` (yalnızca widget State'ine bağlı) |
| 3 | Async iptal ve eşzamanlılık | 🟡 unmount'ta sonuç yok sayılıyor | 🟡 son gelen kazanır, gerçek iptal yok, dispose hatası #507 | 🟡 `ObservableFuture`; iptal yok; reaction `delay`/`scheduler` var | 🟡 son gelen kazanır (`useFuture`) | ❌ (sadece `dart:async`) |
| 4 | Query/cache (stale time, SWR, dedupe, retry) | ❌ | 🟡 refresh/reload + `AsyncDataRefreshing` (SWR benzeri) + `SignalContainer` cache; stale time, retry ve dedupe yok | ❌ | ❌ | ❌ |
| 5 | Pagination / liste durumu | ❌ | 🟡 sadece `ListSignal` | 🟡 sadece `ObservableList` | ❌ | ❌ |
| 6 | Kalıcılık / offline | ❌ | 🟡 `PersistedSignal` + `SignalsKeyValueStore` (versiyon/migrasyon yok) | ❌ (#804 açık) | ❌ | ❌ |
| 7 | DevTools | 🟡 resmi extension var; web'de çalışmıyor (#905) | 🟡 resmi extension (graph) var; Flutter 3.44.7'de bozuk (#504) | ❌ (#215, 2019'dan beri açık, +15) | ❌ | – |
| 8 | Test ergonomisi | 🟡 widget testi gerekiyor, test yardımcısı yok | 🟡 saf Dart testi; `overrideWith` deprecated | ✅ saf Dart testi, izole `ReactiveContext`, `spy` | 🟡 widget testi gerekiyor | – |
| 9 | Glitch-free türetme / zamanlama | 🟡 graf yok; `ProxyProvider` ve `select` var | ✅ preact pull-based, versiyonlu | ✅ upToDate/possiblyStale/stale; özelleştirilebilir scheduler | ❌ (keys) | – |
| 10 | Dispose ve bellek | 🟡 `dispose:` callback var; `FutureProvider`'da yok (#912) | 🟡 `autoDispose` varsayılanı false; `.watch` GC Finalizer'a bağlı; #507 | ✅ Observer unmount'ta reaction'ı dispose ediyor | ✅ hook dispose | ✅ `ChangeNotifier.dispose` |
| 11 | Web/Wasm | ✅ is:wasm-ready | ✅ is:wasm-ready | ✅ is:wasm-ready + Wasm benchmark | ✅ is:wasm-ready | ✅ |
| 12 | DI / scope / context sorunları | 🟡 ağaca bağlı; dialog ve route'ta ProviderNotFound (#862) | 🟡 global sinyaller + `SignalProvider`; scope/override yok | ❌ DI yok (provider'a yaslanıyor) | ❌ | `InheritedWidget` |
| 13 | Seçici rebuild, codegen, bakım | 🟡 `select`/`Selector`; codegen yok; 15 aydır sürüm yok | ✅ ince taneli, codegen yok; ancak #363 (nested Builder) | 🟡 ince taneli; codegen pratikte şart (#753, #1064); README'de "maintainer aranıyor" | 🟡 | – |

---

## 2. Boyut boyut kanıtlar

### 2.1 Uygulama yaşam döngüsü

- **provider**: ❌. `grep -ri AppLifecycle provider/lib` sonucu 0. ChangeNotifier için init/lifecycle isteği rrousselGit/provider#799 [open] +1 (2023'ten beri) bekliyor.
- **signals**: 🟡.
  - `signals_flutter@7.1.0:lib/src/extended/widgets_binding.dart:9` içinde `final appLifecycleSignal = signal<AppLifecycleState>(AppLifecycleState.resumed);` var. Başlangıç değeri sabit olarak `resumed` yazılmış, `binding.lifecycleState` okunmuyor.
  - `:36-43` satırlarında `initWidgetsBindingSignals()` yer alıyor. `:41` `AppLifecycleListener(onStateChange: appLifecycleSignal.set)` oluşturuyor, ardından `:42` `widgetsBinding.addObserver(observer)` çağrılıyor. Ancak SDK `AppLifecycleListener` constructor'ı zaten `binding.addObserver(this)` çağırıyor (`flutter@3.50:widgets/app_lifecycle_listener.dart:81`). Sonuç olarak observer **iki kez kayıtlı** ve listener hiçbir zaman dispose edilmiyor. Pratik etkisi sınırlı: aynı state ikinci kez gelirse SDK `:216` no-op yapıyor, sinyal de eşit değerde tetiklenmiyor. Yine de kod hatası.
  - Bu API `extended.dart` altında, opt-in ve `// coverage:ignore`. Async sinyallerde "pause when hidden" veya "refetch on resume" yok: `grep -ri lifecycle signals_core/lib` sonucu 0.
  - İlgili PR: rodydavis/signals.dart#102 [closed/merged] +1 "add AppLifecycleSignal".
- **mobx / flutter_mobx**: ❌ (grep 0).
- **flutter_hooks**: 🟡. `flutter_hooks@0.21.4:lib/src/widgets_binding_observer.dart:10` `useAppLifecycleState()` ve `:15` `useOnAppLifecycleStateChange()` var. Uygulamada (`:32-56`) `AppLifecycleListener` yerine ham `WidgetsBindingObserver` kullanılıyor. Widget kapsamlı; refetch veya pause semantiği yok.

### 2.2 State restoration / process death

- provider, signals (core, flutter, hooks, preact), mobx, flutter_mobx ve flutter_hooks'ta `grep -ri "Restor(ation|able)"` ile gerçek kullanım **0**. Signals'taki eşleşmeler `canvas.restore()` ve yorumlardan ibaret, yanlış pozitif.
- rrousselGit/provider#564 [open] +0 "Restoration Framework" (2020'den beri açık). rrousselGit/provider#568 [closed] "Add support restoration api" merge edilmedi.
- mobx.dart ve signals.dart'ta "restoration" araması ilgili issue döndürmedi.
- **Sonuç**: Hiçbir rakip restoration'ı desteklemiyor. Bu açık en net fırsatımız.

### 2.3 Async iptal ve eşzamanlılık

- **provider** 🟡: `provider@6.1.5+1:lib/src/async_provider.dart:134` `var canceled = false;` ve `:166` `return () => canceled = true;`. Unmount olunca sonuç yok sayılıyor ama Future iptal edilmiyor. Concurrency politikası yok.
- **signals** 🟡:
  - `signals_core@7.0.0:lib/src/async/future.dart:190` `_executeFuture` ve `:200-201` `if (_currentFuture == future)` yalnızca "son gelen kazanır" mantığıyla eski sonucu atıyor. Abort veya CancelToken yok (`grep -ri "CancelToken|cancellation"` sonucu 0).
  - Dispose hatası: `:184-188` `dispose()` içinde `_currentFuture` sıfırlanmıyor, yani bekleyen future tamamlanınca `setValue` çağrılıyor ve `SignalsWriteAfterDisposeError` atılıyor (`signals_core@7.0.0:lib/src/core/signals.dart:55-61`). Bu davranış rodydavis/signals.dart#507 [open] +1 (2026-09-17) ile **kaynakta doğrulandı**.
  - Debounce/throttle signals_core'da yok. `TimerSignal` (`lib/src/utils/timer.dart:7`) sadece periyodik.
  - MutationSignal PR'ı rodydavis/signals.dart#441 [open] +3 hâlâ merge edilmedi; 7.0.0'da `MutationSignal` yok (grep 0).
- **mobx** 🟡:
  - `mobx@2.7.0:lib/src/api/async/observable_future.dart:3` `enum FutureStatus { pending, rejected, fulfilled }`, `:156` `replace()`, `lib/src/api/async/async_action.dart:17` `AsyncAction.run`.
  - İptal yok. Reaction tarafında `lib/src/core/reaction_helper.dart:29` `scheduler` parametresi, `:50` `createDelayedScheduler(delay)` (throttle) var.
  - 2.7.0 CHANGELOG: "Cancel scheduled reaction and when-timeout timers on disposal".
- **flutter_hooks** 🟡: `lib/src/async.dart:58` `_activeCallbackIdentity`, `:97/:104` son gelen kazanır. `lib/src/debounced.dart:21` `useDebounced`.

### 2.4 Query / cache semantiği

Tüm paketlerde `grep -riE "retry|staleTime|isStale"` sonucu 0. signals_hooks'taki tek eşleşme bir örnek butonun "Retry" metni.

- **signals** 🟡, rakipler arasında en yakın olanı:
  - `signals_core@7.0.0:lib/src/async/state.dart:218` `AsyncDataReloading`, `:237` `AsyncDataRefreshing`. Eski veriyi koruyarak yenileme yapılıyor, yani SWR benzeri bir durum modeli var.
  - `future.dart:274` `reload()`, `:282` `refresh()`.
  - `lib/src/core/container.dart:64` `SignalContainer`, `:66` `cache`, `:84` `call(arg)` key'e göre memoize ediyor. `:91` `onDispose(() => remove(arg))` ile eviction yapılıyor.
  - Eksikler: stale time, otomatik refetch tetikleyicileri (focus, resume, reconnect), retry/backoff, aynı key için uçuştaki isteği tekilleştirme (container instance'ı paylaşıyor ama cache varsayılan olarak `false`).
- **provider, mobx, flutter_hooks**: ❌.

### 2.5 Pagination / liste durumu

Hiçbirinde pagination primitifi yok (`paginat|nextPage` grep sonucu 0; signals'taki eşleşmeler "infinite loop" yorumları).
- signals: `ListSignal` (`signals_core@7.0.0:lib/src/value/list.dart`). rodydavis/signals.dart#212 [closed] "How to implement list pagination via signals?" bir soru olarak kapatıldı, özellik eklenmedi.
- mobx: `ObservableList` (`mobx@2.7.0:lib/src/api/observable_collections/observable_list.dart`).

### 2.6 Kalıcılık / offline

- **signals** 🟡:
  - `signals_core@7.0.0:lib/src/persisted/signal.dart:115` `mixin PersistedSignalMixin`. `:127` `init()` diskten okuyor. Değer getter'ı ilk okumada `init().ignore()` çağırıyor, yani **ilk okuma eski veya varsayılan değeri döndürüyor ve yükleme yarışı oluşuyor**. Setter `save(value).ignore()` çağırıyor ve hata yutuluyor.
  - `lib/src/persisted/store.dart:35` `abstract class SignalsKeyValueStore` (getItem/setItem/removeItem, String tabanlı), `:54` `SignalsInMemoryKeyValueStore`.
  - Şema versiyonu, migrasyon, throttle'lı yazma ve şifreleme yok.
- **mobx** ❌: mobxjs/mobx.dart#804 [open] +3 "mobx-persist in Flutter" (2022'den beri).
- **provider, flutter_hooks** ❌.

### 2.7 DevTools

- **provider** 🟡:
  - `provider@6.1.5+1/extension/devtools/config.yaml` (name: provider, version 0.0.1) resmi DevTools extension.
  - Mekanizma: `lib/src/devtool.dart:75` `ProviderBinding`, `:85` `provider:provider_list_changed`, `:90` `provider:provider_changed` postEvent; `ProviderNode.value` (`:71`). Provider ağacını ve değerleri gösteriyor.
  - Sorunlar: #905 [open] +7 (Flutter web'de bağlanmıyor), #909 [open] (record tipleri görünmüyor), #883 [open] (DevTools meta takip issue'su), #932 [open PR, 2026-11-09] (inceleme lazy provider'ı erken oluşturuyor), #930 [open PR] (debug registry'de kuadratik kopya). Bu düzeltmeler henüz yayınlanmadı.
- **signals** 🟡:
  - `signals@7.1.0/extension/devtools/config.yaml` (version 0.0.7). Build edilmiş `main.dart.js` içinde "Graph" görünümü ve `ext.signals.getAllNodes/signalCreate/signalUpdate/computedCreate/computedUpdate/effectCreate/effectCalled/*Remove` olayları var.
  - Kaynak tarafı: `signals_core@7.0.0:lib/src/devtool.dart:47` `DevToolsSignalsObserver`, `:95` `registerExtension('ext.signals.getAllNodes')`.
  - Gizlilik sorunu: `lib/src/core/observer.dart:53-54` `instance = kDebugMode ? DevToolsSignalsObserver() : null`, yani debug modda varsayılan açık. `devtool.dart:191` her güncellemede `log('signal updated: ... => $value')` çalışıyor ve `:200` `value?.toString()` postEvent ediliyor. Sinyal değerleri (token vb.) konsola ve VM service'e düşüyor: rodydavis/signals.dart#512 [open] (2026-11-19).
  - Bozukluk: #504 [open] (2026-09-01), Flutter 3.44.7'de detay paneli ve graph görüntülenmiyor.
- **mobx** ❌: `mobx@2.7.0` ve `flutter_mobx@2.4.0` içinde `extension/devtools` yok. mobxjs/mobx.dart#215 [open] +15, 18 yorum, 2019-07-10'dan beri açık. Son yorumlar 2022-09'da, kimse sahiplenmemiş. Alternatif olarak `ReactiveContext.spy` (`lib/src/core/context.dart:135`) ile spy olayları var, ancak UI yok.
- **flutter_hooks** ❌.

### 2.8 Test ergonomisi

- **provider** 🟡: Değer okumak için widget ağacı (`pumpWidget`) gerekiyor. Override veya container API'si yok. `spyPostEvent` (`lib/src/devtool.dart:21`) yalnızca devtools içindir.
- **signals** 🟡: Saf Dart `test` ile çalışıyor. Ancak `computed().overrideWith` deprecated: `signals_core@7.0.0:lib/src/core/computed.dart:345` "Wrap signals/computeds in Ref from lite_ref and use Ref.overrideWith instead". Top-level global sinyaller ve global `SignalsObserver.instance` testler arası izolasyonu zorlaştırıyor.
- **mobx** ✅: Saf Dart test. İzole bağlam `ReactiveContext({ReactiveConfig? config})` (`lib/src/core/context.dart:106`), global `mainContext` (`lib/src/api/context.dart:8`), `spy` (`context.dart:135`). 2.7.0 CHANGELOG'unda regression ve Wasm test suite'leri var.
- **flutter_hooks** 🟡: Hook'lar yalnızca `HookWidget` içinde çalıştığı için widget testi gerekiyor.

### 2.9 Glitch-free türetme ve zamanlama modeli

- **signals** ✅ (çekirdek):
  - preact algoritması: `preact_signals@7.0.0:lib/src/computed.dart:142` `(flags & (OUTDATED | TRACKING)) == TRACKING` kısa devresi, `:147` `internalGlobalVersion == globalVersion` versiyon kontrolü. Lazy pull.
  - Effect'ler batch sonunda flush ediliyor: `lib/src/batch.dart:43` `startBatch`, `:51` `endBatch`, `:61-72` `batchedEffect` kuyruğu.
  - Flutter rebuild: `signals_flutter@7.1.0:lib/src/mixins/signals.dart:122-131`, scheduler idle değilse `await endOfFrame` ve ardından `setState`.
  - Takip boşluğu: rodydavis/signals.dart#363 [open] +0, 8 yorum. `Watch.builder` içinde bir alt `Builder` veya ListView builder closure'ında okunan sinyal takip edilmiyor. Maintainer yanıtı: "This is expected... .watch has to be called in the scope of the nearest builder element" (2025-03-04).
  - Çekirdeği alien_signals'a taşıma önerisi: #499 [open].
- **mobx** ✅:
  - `mobx@2.7.0:lib/src/core/derivation.dart:11-23` `DerivationState { upToDate, possiblyStale, stale }`, klasik MobX glitch-free algoritması.
  - Reaction kuyruğu: `lib/src/core/context.dart:362` `runReactions`, batch varsa ertelemiyor. `:380` "Reaction doesn't converge... after maxIterations" (`:63` varsayılan 100).
  - Özelleştirilebilir scheduler: `lib/src/core/reaction_helper.dart:29/:35/:50`.
  - Flutter tarafı: `flutter_mobx@2.4.0:lib/src/observer_widget_mixin.dart:81` `invalidate()`, `:83` `_markNeedsBuildImmediatelyOrDelayed` (faz idle değilse endOfFrame).
  - Performans notu: `Observer` her constructor'da `debugFindConstructingStackFrame()` çağırıyor (`lib/src/observer.dart:26`, assert içinde). mobxjs/mobx.dart#705 [open] bu konudaki performans şikâyeti.
- **provider** 🟡: Türetme grafı yok. `context.select` için `lib/src/inherited_provider.dart:250` `select` ve `:442` `updateDependencies` (aspect tabanlı).
- **flutter_hooks** ❌: Yalnızca `keys` karşılaştırması var (`useMemoized`, `useEffect`).

### 2.10 Dispose ve bellek

- **provider** 🟡:
  - `Provider(dispose:)` var (`lib/src/provider.dart:245`).
  - `FutureProvider` constructor'ında dispose parametresi **yok** (`lib/src/async_provider.dart:184-193`). Çözüm PR'ı rrousselGit/provider#912 [open, PR] +0 (2025-06-13) merge edilmedi.
  - #928 [open PR, 2026-11-09]: "Fix subscription and disposal ownership for equal provider instances".
- **signals** 🟡:
  - `autoDispose` varsayılanı `false` (`signals_core@7.0.0:lib/src/core/options.dart:14`).
  - `.watch(context)` düz Element'te `WeakReference` ve `Finalizer` kullanıyor (`signals_flutter@7.1.0:lib/src/extensions/signal.dart:62-73`). Abonelik deterministik unmount yerine **GC anında** kapanıyor; arada `el.mounted` kontrolü yapılıyor.
  - `SignalProvider` unmount'ta dispose ediyor (`lib/src/inherited_widget/signal.dart:201-212`).
  - #507 (bkz. 2.3).
- **mobx** ✅: `flutter_mobx@2.4.0:lib/src/observer_widget_mixin.dart:140` `unmount()` içinde `_reaction!.dispose()`. `Computed(keepAlive:)` mevcut (`mobx@2.7.0:lib/src/core/computed.dart:58`).
- **flutter_hooks** ✅: hook state dispose ediliyor.

### 2.11 Web / Wasm

`https://pub.dev/api/packages/<n>/score` etiketlerine göre provider, signals, signals_flutter, signals_core, mobx, flutter_mobx ve flutter_hooks'un hepsi `is:wasm-ready` ve `platform:web`. signals_core ve mobx ayrıca `runtime:web` ve `runtime:native-aot` taşıyor.
- mobx 2.7.0 CHANGELOG'unda "native and release-Wasm performance suites with 35 workloads" var. flutter_mobx 2.4.0 CHANGELOG'u: "Fix Observer debug caller names for Dart Wasm stack traces".
- Wasm açısından fark yok, bu artık temel beklenti. provider'ın web'deki DevTools sorunu: #905.

### 2.12 DI / scope / context sorunları

- **provider** 🟡:
  - `lib/src/provider.dart:479` `ProviderNotFoundException`. Dialog, modal veya push edilen route ayrı bir alt ağaçta kalınca provider'a erişilemiyor: rrousselGit/provider#862 [open] +5, 7 yorum (2024-02-23). Önerilen geçici çözüm iç içe Navigator veya go_router.
  - #916 [open, bug, question]: "context.select uses exceptions in Flutter 3.32.8". İnceleme sonucu: maintainer bunu reddetti ("I doubt that"). Yorumlara göre neden yardımcı metotların aynı Element'te olması, yani `select`'in element granülerliğinde çalışması. Bir regresyon değil, kullanım tuzağı. 2026-01'de yeni kullanıcılar aynı şikâyeti tekrarlıyor.
- **signals** 🟡: Global top-level sinyaller ile `SignalProvider` (`lib/src/inherited_widget/signal.dart:46`) arasında bir ara çözüm. Hiyerarşik scope ve test override'ı yok; `overrideWith` lite_ref'e yönlendiriliyor.
- **mobx** ❌: DI yok. flutter_mobx, provider'a bağımlı (pubspec: `provider ^6.1.5+1`).
- **flutter_hooks** ❌.

### 2.13 Seçici rebuild, codegen, bakım sağlığı

- **provider**: `select` ve `Selector` var, codegen yok. 2025-08-19'dan beri pub sürümü yok. Main'de DevTools düzeltme PR'ları (#928, #930, #932) açık.
- **signals**: Okunan sinyale göre ince taneli rebuild, codegen yok. 7.0.0 kırıcı değişiklikler içeriyor (options nesnesi, `SignalBuilder(builder:)`). Yenilikler: `linkedSignal` (`lib/src/core/linked_signal.dart`), `SignalCustomPaint` (`signals_flutter@7.1.0:lib/src/render/paint.dart`), undo/redo için `ChangeStackSignal` (`signals_core@7.0.0:lib/src/value/change_stack.dart:3`).
- **mobx**:
  - Codegen olmadan `Observable`/`Computed`/`Action` sınıfları kullanılabiliyor (`mobx@2.7.0:lib/src/core/observable.dart:3`, `lib/src/core/action.dart:3`). Ancak idiomatic Store yaklaşımı `@observable` ve `@action` annotation'ları ile build_runner gerektiriyor (`lib/src/api/annotations.dart:28` `MakeObservable`).
  - Codegen sorunları: mobxjs/mobx.dart#1064 [open, PR] (`useDeepEquality` codegen'e geçirilmiyor; annotation varsayılanı `true`, `annotations.dart:32`). mobxjs/mobx.dart#753 [open] +4 (codegen tüm dosyalarda çalışıyor, yavaş; 2022'den beri).
  - Bakım: GitHub README satır 29'da "**We are looking for maintainers. Reach out on Discord or GitHub Issues!**" yazıyor (pub.dev README'sinde bu satır yok). Buna karşın 2026-09'da 2.7.0 çıktı ve CHANGELOG yoğun.
- **flutter_hooks**: 2026-11-06'da 0.21.4 çıktı. SDK'nın Material/Cupertino'yu `package:material_ui` ve `package:cupertino_ui`'ye taşımasına uyum sağlandı. `useSingleTickerProvider` artık `TickerMode.getValuesNotifier` kullanıyor.

---

## 3. Flutter SDK 3.50: bir state paketinin üzerine kurabileceği primitifler

Kaynak dizini: `/Users/abdullahtas/Development/flutter/packages/flutter/lib/src/`.

### 3.1 Yaşam döngüsü

| API | Konum | Not |
|---|---|---|
| `enum AppLifecycleState { detached, resumed, inactive, hidden, paused }` | `bin/cache/pkg/sky_engine/lib/ui/platform_dispatcher.dart:2376` (detached :2389, resumed :2409, inactive :2440, hidden :2453, paused :2463) | 5 durum; `hidden` var |
| `class AppLifecycleListener with WidgetsBindingObserver` | `widgets/app_lifecycle_listener.dart:65` | constructor `:79-81` `lifecycleState`'i okuyup `addObserver(this)` çağırıyor |
| callback'ler `onInactive/onResume/onHide/onShow/onPause/onRestart/onDetach/onStateChange` | `:106-170` | geçiş tablosu `:213-272` (debug'da assert'li geçerli geçişler) |
| `onExitRequested` → `AppExitResponse` | `:164`, `didRequestAppExit` `:205` | masaüstünde çıkışı iptal edebilir |
| `dispose()` | `:180` | |
| `SchedulerBinding.lifecycleState` | `scheduler/binding.dart:397` | anlık okuma için |
| hidden/paused/detached durumunda frame'ler kapanıyor | `scheduler/binding.dart:416-429` `_setFramesEnabledState(false)` | arka planda `markNeedsBuild` render'a dönüşmüyor, ancak timer ve future'lar çalışmaya devam ediyor. Pause'u paketin kendisi yapmalı |
| `WidgetsBindingObserver.didChangeAppLifecycleState` | `widgets/binding.dart:371` | |
| `didChangeViewFocus(ViewFocusEvent)` | `widgets/binding.dart:383` | çoklu pencere/görünüm odağı |
| `didRequestAppExit` | `widgets/binding.dart:396` | |
| `didHaveMemoryPressure` | `widgets/binding.dart:404` (dispatch `:1386`) | cache eviction için kanca |

### 3.2 State restoration

| API | Konum | Not |
|---|---|---|
| `RestorationManager extends ChangeNotifier` | `services/restoration.dart:158` | `rootBucket` `:210`, `isReplacing` `:233`, `handleRestorationUpdateFromEngine` `:271`, `scheduleSerializationFor` `:352`, `flushData` `:421` |
| `RestorationBucket` | `services/restoration.dart:504` | değerler **StandardMessageCodec** ile serileştirilebilir olmalı (`:45`, `:653`) |
| Boyut sınırı | `services/restoration.dart:68-75` | yalnızca "Some platforms restrict the size of the restoration data... should be as small as possible", büyük veri yerine ID saklanması öneriliyor. **SDK'da sayısal limit yok, platform limiti için DOĞRULANAMADI** |
| Veri frame sonunda engine'e gidiyor | `services/restoration.dart:76-80` (yorum) | |
| Web geri/ileri ile yeni root bucket | `services/restoration.dart:60-66` | listener eski bucket'ı bırakmak zorunda |
| `RestorationScope` / `UnmanagedRestorationScope` / `RootRestorationScope` | `widgets/restoration.dart:56`, `:194`, `:262` | |
| `abstract class RestorableProperty<T> extends ChangeNotifier` | `widgets/restoration.dart:438` | |
| `mixin RestorationMixin<S> on State<S>` | `widgets/restoration.dart:647` | `restorationId` `:669`, `restoreState` `:721`, `didToggleBucket` `:741`, `registerForRestoration` `:772`, `restorePending` `:884`. **Yalnızca State'e bağlı; widget dışı bir store için doğrudan API yok, bucket elle claim edilmeli** |
| `RestorableValue<T>` | `widgets/restoration_properties.dart:74` | |
| `RestorableNum/Double/Int/String/Bool(+N)`, `RestorableDateTime(N)` | `:182-358` | |
| `RestorableListenable<T>`, `RestorableChangeNotifier<T>` | `:394`, `:441` | ChangeNotifier tabanlı bir store'u restore etmek için doğal giriş noktası |
| `RestorableTextEditingController`, `RestorableEnum(N)` | `:470`, `:615`, `:521` | |

### 3.3 Görünürlük / aktiflik

| API | Konum | Not |
|---|---|---|
| `TickerMode` | `widgets/ticker_provider.dart:25` | `forceFrames` `:53` |
| `TickerMode.valuesOf(context)` → `TickerModeData` | `:139` | `of()` `:78` deprecated |
| `TickerMode.getValuesNotifier(context)` → `ValueListenable<TickerModeData>` | `:175` | `getNotifier` `:118` deprecated. Offstage veya arka plandaki route'ta "duraklat" sinyali olarak kullanılabilir |
| `TickerMode.merge` | `:194` | |
| `Visibility` (`maintainState`, `maintainAnimation`) | `widgets/indexed_stack.dart:236` (3.50'de bu dosyada) | |
| `RouteObserver` / `RouteAware` (`didPush/didPop/didPushNext/didPopNext`) | `widgets/routes.dart:2433`, `:2517-2546` | ekran görünürlüğüne göre refetch veya pause |
| `ModalRoute.offstage`, `Route.isCurrent`, `isActive` | `widgets/routes.dart:1949`; `widgets/navigator.dart:585`, `:641` | |
| "Visibility notification" (görünürlük bildirimi widget'ı) | `grep` sonucu yok | **SDK'da hazır bir viewport görünürlük bildirimi yok** (visibility_detector harici bir paket) |

### 3.4 Gözlemlenebilir temel tipler (3.50'deki önemli değişiklik)

- 3.50'de `ChangeNotifier`, `ValueNotifier`, `Listenable` ve `ValueListenable` **saf Dart `package:listen` 1.0.1**'e taşınmış. `flutter/lib/foundation.dart:14` `export 'package:listen/listen.dart' show ChangeNotifier, Listenable, ValueListenable, ValueNotifier;`. Flutter pubspec'inde `listen: ^1.0.1` var.
  - `~/.pub-cache/hosted/pub.dev/listen-1.0.1/lib/src/listen.dart:145` `mixin class ChangeNotifier`, `:384` `dispose`, `:421` `notifyListeners`, `:538` `ValueNotifier`, `:88` `debugMaybeDispatchCreated` (leak tracking kancası).
  - Sonuç: Çekirdeği Flutter'sız saf Dart olarak yazıp `Listenable` uyumluluğunu korumak artık mümkün.
- `ListenableBuilder`: `widgets/transitions.dart:1131`. `ValueListenableBuilder`: `widgets/value_listenable_builder.dart:71`.

---

## 4. Her rakibin iyi yaptığı ve eşlememiz veya geçmemiz gereken şeyler

| Rakip | Güçlü yan | Kanıt |
|---|---|---|
| provider | Yaygınlık ve öğrenme eğrisi (1.07M indirme/30g, Flutter Favorite); `ChangeNotifier`/`Listenable` ile sıfır sürtünme; resmi DevTools extension | score API; `extension/devtools/config.yaml` |
| provider | `lazy` oluşturma ve `dispose:` sözleşmesi; `ProxyProvider` ile bağımlılık zinciri | `lib/src/provider.dart:245`; `lib/src/proxy_provider.dart` |
| signals | Codegen'siz ince taneli reaktivite; versiyonlu, glitch-free çekirdek; Flutter'sız saf Dart çekirdek | `preact_signals@7.0.0:lib/src/computed.dart:142-150` |
| signals | Async durum modeli: eski veriyi koruyan `AsyncDataRefreshing`/`Reloading`; `refresh()` ve `reload()` ayrımı | `signals_core@7.0.0:lib/src/async/state.dart:218,237` |
| signals | Zengin ekstralar: `linkedSignal`, undo/redo için `ChangeStackSignal`, `PersistedSignal`, `SignalContainer` (family/cache), rebuild'siz repaint için `SignalCustomPaint`, dependency graph'lı DevTools | ilgili dosyalar yukarıda |
| mobx | Olgun reaction API'si (`reaction`/`when`/`autorun` + `delay`, `scheduler`, `fireImmediately`, `equals`); `maxIterations` ile döngü koruması; spy | `lib/src/api/reaction.dart:11-76`; `lib/src/core/context.dart:63,135,380` |
| mobx | Gözlemlenebilir koleksiyonlar (List/Map/Set) ile `ObservableFuture`/`ObservableStream`; izole `ReactiveContext` ile test | `lib/src/api/observable_collections/*`; `context.dart:106` |
| mobx | Performans disiplini: 35 iş yükü, native ve release-Wasm benchmark suite'leri | mobx 2.7.0 CHANGELOG |
| flutter_hooks | SDK controller'larının otomatik yaşam döngüsü; `useAppLifecycleState`; `useDebounced`; `useFuture(preserveState)` | `lib/src/widgets_binding_observer.dart:10`; `debounced.dart:21`; `async.dart:25` |

---

## 5. En büyük 5 boşluk (fırsat)

1. **Restoration ve process death**: Hiçbir rakipte yok (grep 0; provider#564 2020'den beri açık). SDK, `RestorableChangeNotifier`/`RestorationBucket` ile altyapıyı veriyor ama yalnızca `State`'e bağlı. Store seviyesinde restoration boşta.
2. **Lifecycle farkındalığı olan async**: Arka planda pause, resume veya odakta refetch, `didHaveMemoryPressure` ile eviction. Rakiplerde ya hiç yok ya da (signals) hatalı kurulmuş global bir sinyal var (`widgets_binding.dart:9,41-42`).
3. **Query/cache semantiği**: Stale time, dedupe, retry/backoff ve gerçek iptal (CancelToken veya abort) hiçbirinde yok. signals'ın SWR durum modeli en yakın örnek ama dispose yarışı var (#507).
4. **Güvenilir DevTools**: mobx'te hiç yok (#215 +15, 7 yıldır); provider web'de bozuk (#905) ve düzeltmeler yayınlanmamış; signals 3.44.7'de bozuk (#504) ve debug modda değerleri sızdırıyor (#512).
5. **Pagination ve offline kalıcılık**: Hazır pagination primitifi yok. Kalıcılık yalnızca signals'ta ve orada da versiyonsuz, migrasyonsuz, ilk okumada yarışlı (`persisted/signal.dart:127` ve getter'daki `init().ignore()`). mobx-persist isteği (#804) 2022'den beri açık.

Ek olarak: test override ve scope (signals `overrideWith` deprecated, provider widget ağacına bağlı) ile context dışı erişim (provider#862 +5).

---

## 6. Doğrulanamayanlar

- **DOĞRULANAMADI**: Platformların restoration verisi için sayısal boyut limiti (ör. Android Binder ~1MB). SDK yalnızca "Some platforms restrict the size" diyor (`services/restoration.dart:68`).
- **DOĞRULANAMADI**: signals ve provider DevTools extension'larının ekranda tam olarak ne gösterdiği. Yalnızca olay adları, config ve derlenmiş JS'teki string'ler (ör. "Graph") incelendi; extension çalıştırılmadı. #504'ün 3.50'de de geçerli olup olmadığı test edilmedi.
- **DOĞRULANAMADI**: provider#916'nın gerçek bir regresyon olup olmadığı. Yorumlara göre kullanım hatası, kod çalıştırılmadı.
- **DOĞRULANAMADI**: pub.dev "static analysis" puan kaybının (provider, signals_flutter, signals_core: 40/50) ayrıntılı nedeni. Yalnızca bölüm puanı görüldü.
- signals#363'ün 7.1.0'daki yeni `SignalWidget`/`SignalElement` ile kapanıp kapanmadığı çalıştırılarak doğrulanmadı. Issue hâlâ açık.
- Hiçbir paket kodu çalıştırılmadı. Tüm bulgular statik okumaya dayanıyor.
