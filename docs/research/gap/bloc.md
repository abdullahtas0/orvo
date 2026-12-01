# Rakip Analizi: Bloc ekosistemi (kaynak koduyla doğrulandı)

Tarih: 2026-12-01. Kanıtlar pub.dev tarball'larından (`scratchpad/src/<paket>/`), `felangel/bloc` GitHub API'sinden (abdullahtas0 token'ı ile) ve bloclibrary.dev'den alındı. Satır numaraları paketlerin pub.dev'deki hâlinin içindeki dosyalara aittir.

## İncelenen sürümler

| Paket | Sürüm | pub.dev yayın tarihi | Pub puanı | Beğeni | 30 günlük indirme |
|---|---|---|---|---|---|
| bloc | **9.2.2** | 2026-11-24 | 160/160 | 3228 | 2.49M |
| flutter_bloc | **9.1.2** (doğrulandı) | 2026-11-25 | 160/160 | 8089 | 2.35M |
| bloc_concurrency | **0.3.1** | 2026-11-25 | 160/160 | 596 | 751K |
| hydrated_bloc | **11.0.1** | 2026-11-30 | 160/160 | 974 | 229K |
| replay_bloc | **0.3.0** | 2025-01-12 | 160/160 | 190 | 30K |
| bloc_test | **10.0.1** | 2026-11-25 | 160/160 | 670 | 1.49M |
| bloc_lint | **0.4.4** (var) | 2026-11-23 | 160/160 | 28 | 210K |
| bloc_tools (ek) | 0.1.0-dev.26 | 2026-11-24 | – | – | – |

Kod boyutu küçük: bloc lib ≈1.0K satır, flutter_bloc ≈1.3K, bloc_concurrency 141, hydrated_bloc 867, replay_bloc 489, bloc_test 475. flutter_bloc'un DI/rebuild katmanı tamamen `provider: ^6.0.0` üzerine kurulu (`flutter_bloc@9.1.2:pubspec.yaml`).

GitHub: repoda toplam **65 açık issue** var (2026-12-01 itibarıyla `search/issues is:open`).

---

## Özet matris

| # | Boyut | Durum | Tek satırlık gerekçe |
|---|---|---|---|
| 1 | Uygulama yaşam döngüsü (arka plan/devam) | ❌ | Hiçbir pakette `WidgetsBindingObserver`/`AppLifecycle` yok |
| 2 | State restoration / Android process death | ❌ (RestorationScope) / 🟡 (hydrated_bloc ile disk) | Restoration API entegrasyonu yok; hydrated_bloc her zaman diske yazar, "sadece tombstoning'den dönüşte" modu yok (#2087 açık) |
| 3 | Async iptal ve eşzamanlılık | 🟡 | Transformer'lar `bloc_concurrency` ile geliyor; `restartable` Future'ı **iptal etmiyor**, sadece emit'leri yok sayıyor (#3069 açık, 73 tepki). Cubit'te hiç yok |
| 4 | Query/cache (staleTime, SWR, dedupe, retry, reconnect) | ❌ | Hiçbiri yok |
| 5 | Sayfalama / sonsuz liste | ❌ (yalnızca tutorial) | Primitive yok; elle `hasReachedMax` + `droppable`/throttle deseni |
| 6 | Kalıcılık / offline | 🟡 | hydrated_bloc: Hive CE, AES şifreleme, web/wasm var; şema versiyonlama/migrasyon yok (#4639 açık), senkron JSON jank (#2639 açık) |
| 7 | DevTools | ❌ (resmî eklenti yok) / ✅ BlocObserver | #2748 açık (21 tepki); `BlocObserver` + `MultiBlocObserver` var |
| 8 | Test ergonomisi | ✅ (bloc_test) / ❌ sahte zaman | `blocTest`, `MockBloc` (mocktail), `whenListen`; `wait` gerçek zaman kullanıyor, fake_async PR'ı #3796 2023'ten beri açık |
| 9 | Bloc'lar arası türetilmiş/computed state | ❌ | Resmî doküman bloc'ların birbirini dinlemesini yasaklıyor; computed/batch primitive yok |
| 10 | Disposal ve bellek | 🟡 | `BlocProvider(create:)` kapatır, `.value` kapatmaz; dinleyici sayısıyla autoDispose yok; sızıntı tespiti yok (#3172 açık) |
| 11 | Web/Wasm | ✅ | Tüm runtime paketlerinde `is:wasm-ready`, `platform:web` |
| 12 | DI / kapsam | 🟡 | provider tabanlı, `BuildContext` zorunlu; dialog/route için `BlocProvider.value` gerekiyor |
| 13 | Seçici rebuild, boilerplate, hata yönetimi, codegen | ✅ seçici rebuild / 🟡 diğerleri | `buildWhen`, `BlocSelector`, `context.select`; codegen gerekmiyor ama Equatable/copyWith boilerplate'i yoğun |
| 14 | `Cubit.emitForEach` (#3555) ve en çok istenenler | ❌ | #3555 açık (20 tepki); Top-10 listesi aşağıda |
| 15 | Bloc'un güçlü olduğu alanlar | ✅ | Event→Transition izlenebilirliği, `onDone`, undo/redo, olgun test aracı, lint + LSP |

---

## 1. Uygulama yaşam döngüsü farkındalığı — ❌

- `bloc`, `flutter_bloc`, `bloc_concurrency`, `hydrated_bloc`, `replay_bloc`, `bloc_test` `lib/` klasörlerinde `lifecycle|WidgetsBindingObserver|pause|resume|retry|stale` için grep: **eşleşme yok**. (Tek eşleşme `bloc@9.2.2:lib/src/bloc_observer.dart:93`, burada "lifecycle" bloc'un kendi create/close hook'ları anlamında geçiyor.)
- Arka planda stream'leri duraklatma, devam edince yeniden çekme gibi bir mekanizma yok. Geliştirici `WidgetsBindingObserver`'ı elle yazıp bloc'a event göndermek zorunda.
- `BlocListener`, route stack'te görünmeyen sayfalarda da tetiklenmeye devam ediyor. Bakımcı bunu "beklenen davranış" olarak niteledi: #4221 (kapalı/completed, 3 tepki).
- GitHub: "AppLifecycleState" başlıklı #2072 ve #1323 kapalı, 0 tepki. Bunlar soru niteliğinde, özellik eklenmedi.

**Fırsat:** Yerleşik `pauseWhenBackgrounded` / `refetchOnResume`.

## 2. State restoration / Android process death — ❌ / 🟡

- Hiçbir pakette `RestorationMixin`, `RestorableProperty`, `RestorationScope` kullanımı yok (grep boş).
- `hydrated_bloc` restoration değil **kalıcı disk persistansı**:
  - `hydrated_bloc@11.0.1:lib/src/hydrated_bloc.dart:177-208` `HydratedMixin.hydrate()` constructor'da storage'dan **senkron** okuyor (`__storage.read(storageToken)`, satır 183). Ardından mevcut state'i hemen geri yazıyor (satır 197-203).
  - `onChange` (satır 216-233) **her state değişiminde** `toJson` çağırıp yazıyor. Debounce/throttle yok.
  - Sonuç: state process death'ten sonra da, normal soğuk açılışta da, haftalar sonra da geri geliyor. Android'in "yalnızca process kill sonrası geri yükle" semantiğinden farklı.
- #2087 "Hydrated Bloc only if recovering from tombstoning" **açık**, 1 tepki, 2021'den beri yanıtsız (0 yorum).
- #3900 "HydratedBloc: make it work only on state restoration?" kapalı (completed). Bakımcının önerisi: enclosing widget'ı `RestorationMixin` ile elle yönet. Yani resmî bir çözüm yok.

| | RestorationScope (Flutter) | hydrated_bloc |
|---|---|---|
| Ne zaman geri yüklenir | Yalnızca OS process'i öldürüp geri getirdiğinde | Her açılışta |
| Depolama | OS'nin saved-instance bundle'ı (küçük) | Hive CE kutusu (`hydrated_box`), diskte |
| Bloc desteği | ❌ | ✅ `HydratedBloc` / `HydratedCubit` / `HydratedMixin` |
| Temizleme | Otomatik | Elle `clear()` (satır 385) |

## 3. Async iptal ve eşzamanlılık — 🟡

**Neler var:**
- Varsayılan transformer **concurrent** (flatMap): `bloc@9.2.2:lib/src/bloc.dart:61-65` `Bloc.transformer` → `_FlatMapStreamTransformer` (satır 334-377).
- Handler başına transformer: `on<E>(handler, {transformer})` (`bloc.dart:178-242`). Global override `Bloc.transformer` ile yapılıyor.
- `bloc_concurrency@0.3.1` dört transformer sunuyor:
  - `concurrent()` → `concurrentAsyncExpand` (`lib/src/concurrent.dart:15-17`)
  - `sequential()` → `asyncExpand` (`lib/src/sequential.dart:14-16`)
  - `droppable()` → özel `_ExhaustMapStreamTransformer` (`lib/src/droppable.dart:13-74`). 0.3.1'de hata yayılımı ve kapanma hataları düzeltildi (CHANGELOG).
  - `restartable()` → `switchMap` (`lib/src/restartable.dart:22-24`)
- Debounce/throttle yerleşik değil. `stream_transform`/rxdart ile özel `EventTransformer` yazmak gerekiyor.

**restartable gerçekten iptal ediyor mu? HAYIR. Sadece sonuçları yok sayıyor.**
- Mekanizma: switchMap önceki inner stream'e cancel gönderiyor → `controller.onCancel: emitter.cancel` (`bloc.dart:212-215`) → `_Emitter.cancel()` `_isCanceled = true` yapıyor (`bloc@9.2.2:lib/src/emitter.dart:141-145`) → `call()` içinde `if (!_isCanceled) _emit(state)` (satır 135). Yani emit sessizce düşüyor.
- `emit.onEach`/`forEach` abonelikleri iptal ediliyor (`emitter.dart:182-188` `_close()` → disposables).
- Bekleyen `Future`/HTTP isteği **çalışmaya devam ediyor**. Bu, paketin kendi doc yorumunda açıkça yazıyor: `bloc_concurrency@0.3.1:lib/src/restartable.dart:12-17`: "*any pending [Future] or I/O operations will continue running to completion. It is recommended to always check `emit.isDone` across any async gap*". Bu not 0.3.1'de eklendi ("docs: clarify `restartable` cancellation and resource use").
- İptal sinyali (CancelToken/AbortSignal) handler'a geçirilmiyor. Elde sadece `emit.isDone` polling'i var (`emitter.dart:139`).
- **#3069** "[proposal] feat(bloc): cancelable async operations": **açık**, 73 tepki (54 👍), 37 yorum, 2021-12-16'dan beri, etiketler `enhancement candidate, feedback wanted`. Bakımcı 2025-03-29'da `maybeEmit/safeEmit` yaklaşımını reddetti ("pahalı işlemleri boşuna çalıştırırsınız"). 2026-04-26'da ise lint tarafına (#4490) yönlendirdi.
- **Bilinen bug:** #3888 "`emit.forEach` with `restartable` transformer emits both events": **açık**, `bug, needs triage`, 2023-06-24'ten beri.
- **Cubit:** transformer kavramı yok (`bloc@9.2.2:lib/src/cubit.dart:21-24` sadece `BlocBase`'i extend ediyor). Kapanmış bir Cubit'e emit `StateError` fırlatıyor (`bloc_base.dart:99-100`). Bloc handler'larında ise `if (super.isClosed) return` koruması var (`bloc.dart:199`). Asimetrik davranış.
- Transformer'lar handler bazında. Farklı event tipleri arası koordinasyon yok (doc: `restartable.dart:19-21`). İlgili istek #2802 açık.

## 4. Query/cache semantiği — ❌

staleTime, stale-while-revalidate, istek dedupe, retry/backoff, reconnect'te refetch, cache invalidation: **hiçbiri yok**. Grep `retry|stale|cache` → `lib/` içinde eşleşme yok. Sadece `hydrated_bloc` pubspec'inde `topics: [... cache ...]` geçiyor, o da disk persistansı anlamında. Normalize state sorusu #2280 kapalı. Bu boyut tamamen kullanıcıya veya ayrı paketlere bırakılmış.

## 5. Sayfalama / sonsuz liste — ❌

- Pagination primitive yok.
- Resmî tutorial (https://bloclibrary.dev/tutorials/flutter-infinite-list/, HTTP 200): elle `PostState{status, posts, hasReachedMax}` + `copyWith` + Equatable, throttle'lı `droppable` transformer.
- #2785 "enhance your 'Infinite list' example" **açık** (1 tepki).
- PR #4839 "feat(github_search): add pagination, refresh, and race-safe concurrency" **açık** (2026-07-16). Bu da sadece bir example, kütüphane özelliği değil.

## 6. Persistans / offline — 🟡 (hydrated_bloc)

| Özellik | Durum | Kanıt |
|---|---|---|
| Storage motoru | ✅ Hive CE (`hive_ce: ^2.0.0`), tek kutu `hydrated_box` | `hydrated_bloc@11.0.1:lib/src/hydrated_storage.dart:94-120` |
| Özel storage | ✅ `abstract class Storage` (read senkron, write async) | `hydrated_storage.dart:13-29` |
| Yazma kilidi | ✅ `synchronized` Lock | `hydrated_storage.dart:127,137` |
| Şifreleme | ✅ `HydratedAesCipher` (Hive AES) / `HydratedCipher` | `lib/src/hydrated_cipher.dart:6-40`, `build(encryptionCipher:)` |
| Web/Wasm | ✅ `HydratedStorageDirectory.web` (10.0.0'da wasm desteği, BREAKING) | `hydrated_storage.dart:49,104-108`; CHANGELOG 10.0.0 (#4313) |
| Şema versiyonlama / migrasyon | ❌ `fromJson` içinde elle yapılıyor. `_migration_io.dart` sadece eski `.hydrated_bloc.json` dosyasından tek seferlik taşıma yapıyor | `lib/src/_migration/_migration_io.dart:7-23`; **#4639 "HydratedBloc migration API" açık** (3 tepki, 2025-10-14) |
| Hydration hatası politikası | ✅ `HydrationErrorBehavior.overwrite/retain` (varsayılan overwrite = veri kaybı riski) | `hydrated_bloc.dart:9-32` |
| Anahtar | `runtimeType.toString()` + `id`. Obfuscation/rename durumunda anahtar değişir (çıkarım) | `hydrated_bloc.dart:368-380` |
| Performans | ❌ Her `onChange`'de tüm state için senkron `toJson` + traverse, debounce yok | `hydrated_bloc.dart:216-233`; **#2639 "Synchronous fromJson and toJson causing jank" açık** (2 tepki, 2021) |
| Isolate'ler arası senkron | ❌ | #2633 açık (22 yorum) |
| Storage'ı ayrı pakete taşıma | ❌ | #3059 açık (4 tepki) |
| Offline mutation kuyruğu / sync | ❌ | yok |

## 7. DevTools — ❌ (resmî eklenti) / ✅ Observer

- Hiçbir pakette `extension/devtools/` klasörü, `dart:developer` `postEvent`/`registerExtension` kullanımı yok (grep boş).
- **#2748** "[Proposal] official bloc devtools": **açık**, 21 tepki, 17 yorum, 2021-09-18, etiket `pkg:bloc_tools`.
- **#3162** "Bloc visualisation tooling": **açık**, 14 tepki.
- #4198 "How to inspect bloc in Flutter Inspector?" kapalı. Resmî bir yanıt/araç yok.
- Var olanlar:
  - `BlocObserver` hook'ları: `onCreate`, `onEvent`, `onChange`, `onTransition`, `onError`, `onDone`, `onClose` (`bloc@9.2.2:lib/src/bloc_observer.dart:7-70`).
  - `MultiBlocObserver` (`bloc_observer.dart:88-153`, bloc 9.2.0 / #4714).
  - Instance seviyesinde `onEvent/onChange/onTransition/onDone/onError` override'ları.
  - `Bloc.observer` statik ve global (`bloc.dart:48`). Her `BlocBase` oluşturulurken yakalanıyor (`bloc_base.dart:64`).
- `bloc_tools@0.1.0-dev.26`: CLI (`new`, `lint`, `language_server` komutları, `lib/src/commands/`) + LSP. DevTools eklentisi değil.
- Dolaylı yol: flutter_bloc `provider`'ın `InheritedProvider`'ını kullanıyor ve `provider@6.1.5+1` bir DevTools eklentisi taşıyor (`provider/extension/devtools/config.yaml`). Bu eklentide Bloc state'inin anlamlı görünüp görünmediği **DOĞRULANAMADI**.

## 8. Test ergonomisi — ✅ / sahte zaman ❌

- `blocTest(build, setUp, seed, act, wait, skip, expect, verify, errors, tearDown, tags)`: `bloc_test@10.0.1:lib/src/bloc_test.dart:139-171`.
- Hatalar zone'da yakalanıyor ve `errors` ile doğrulanıyor (satır 246-255). Equality başarısız olunca renkli diff ve Equatable uyarısı basılıyor (satır 215-236, 315-349).
- `MockBloc`, `MockCubit` mocktail tabanlı (`lib/src/mock_bloc.dart:26,50`). `whenListen` ile stream stub'lanıyor (`lib/src/when_listen.dart`).
- **Zayıflıklar:**
  - `wait:` **gerçek** `Future.delayed` kullanıyor (`bloc_test.dart:210`). fake_async entegrasyonu yok. **PR #3796** "testBlocFakeAsync" **açık**, 24 tepki, 2023-04-18'den beri (son güncelleme 2026-03-14).
  - Test her çalışmada global `Bloc.observer`'ı değiştiriyor (`bloc_test.dart:190-195`). Global mutable state.
  - #3097 "Calling compute (isolate) breaks tests" açık. #4203 "Test support for BlocObservers" açık.
  - Widget testleri için ayrı yardımcı yok (MockBloc + `whenListen` + `BlocProvider.value` elle kuruluyor).

## 9. Türetilmiş / computed state — ❌

- Resmî doküman (https://bloclibrary.dev/architecture/, "Bloc-to-Bloc Communication"): "*it may be tempting to make a bloc which listens to another bloc. You should not do this… no bloc should know about any other bloc.*" Önerilen alternatifler: presentation katmanında `BlocListener`/`MultiBlocListener` ile event aktarmak, ya da domain katmanında paylaşılan repository stream'i.
- #3816 "Bloc-to-Bloc communication recommendations" (32 tepki) kapalı/completed. Sonuç doküman oldu, API değil.
- computed/derived/select-across-blocs, batch/transaction primitive'i yok.
- **Glitch riski (kaynaktan çıkarım):** state stream'i asenkron broadcast controller (`bloc_base.dart:66` `StreamController<State>.broadcast()`, `sync` yok). Her bloc bağımsız microtask'larda bildirim yapıyor. Atomik çoklu-bloc güncellemesi olmadığı için iki `BlocBuilder` ya da A→listener→B zinciri ara tutarsız kombinasyonları render edebilir. Bunu raporlayan spesifik bir issue **DOĞRULANAMADI**.
- "MultiBlocBuilder" isteği #538 (60 tepki) kapalı. Yerine `context.select`/`watch` önerildi (#1902 kapalı).

## 10. Disposal ve bellek — 🟡

- `BlocProvider(create:)` → `InheritedProvider(dispose: (_, bloc) => bloc.close())` (`flutter_bloc@9.1.2:lib/src/bloc_provider.dart:127-133`). `lazy` varsayılanı `true` (satır 41).
- `BlocProvider.value` dispose **etmiyor** (satır 121-126). Sahiplik yanlış kurulursa sızıntı ya da çift kapatma olabilir.
- `Bloc.close()` önce event controller'ı kapatıyor, aktif emitter'ları iptal ediyor, abonelikleri bekliyor (`bloc.dart:311-321`). Pending Future'lar yine çalışmaya devam ediyor (bkz. #3).
- Dinleyici sayısına bağlı autoDispose / keepAlive / cache süresi yok.
- Kapatılmamış bloc tespiti yok: **#3172** "investigate use of Finalizer to detect/auto-close unclosed bloc instances" **açık** (4 tepki).
- Kapanmış Cubit'e emit `StateError` fırlatıyor (`bloc_base.dart:99-100`). Async sonrası `if (isClosed) return` yazmak zorunlu, bu da yaygın bir crash kaynağı (#3069 tartışması). İlgili lint isteği #4490 `avoid_async_emit` açık (8 tepki).
- RepositoryProvider'a `dispose` callback'i ancak 9.1.0'da geldi (CHANGELOG, #4356).

## 11. Web / Wasm — ✅

Score API (`/api/packages/<n>/score`):
- bloc, bloc_concurrency, hydrated_bloc, replay_bloc, bloc_test: `platform:web`, `runtime:web`, `is:wasm-ready`, 160/160.
- flutter_bloc: `platform:web`, `is:wasm-ready`, `is:flutter-favorite`, 160/160.
- bloc ve flutter_bloc: `is:flutter-favorite`.
- bloc_lint: web/wasm etiketi yok. Analyzer/CLI aracı olduğu için beklenen durum.
- hydrated_bloc web'de `HydratedStorageDirectory.web` ile çalışıyor. Hive CE'nin web backend detayı bu çalışmada kod düzeyinde incelenmedi.

## 12. DI / kapsam — 🟡

- `BlocProvider`, `MultiBlocProvider`, `RepositoryProvider`, `MultiRepositoryProvider`. Tamamı `provider` üzerine (`bloc_provider.dart:4-5,97`; `repository_provider.dart:39`).
- `BuildContext` zorunlu: `BlocProvider.of<T>(context)` / `context.read/watch/select` (provider'dan re-export, `flutter_bloc.dart:8-9`).
- Ağaç dışından (servis, background isolate, router redirect) erişim için resmî bir container yok.
- Context tuzakları:
  - Provider'ın üstündeki context ile çağrı yapılınca `FlutterError` (`bloc_provider.dart:98-110`). Docs FAQ'de "BlocProvider.of() Fails to Find Bloc" bölümü var.
  - Yeni route/dialog'a taşımak için `BlocProvider.value(value: BlocProvider.of<BlocA>(context))` gerekiyor (docs flutter-bloc-concepts).
- Test/override: provider ağacında `.value` ile değiştirme dışında scope override mekanizması yok.
- Bloc'un `RepositoryProvider` ile yanlışlıkla sağlanmasını engelleme isteği #3067 açık (4 tepki).

## 13. Seçici rebuild, boilerplate, hata yönetimi, codegen

| Konu | Durum | Kanıt / not |
|---|---|---|
| `buildWhen(prev, curr)` | ✅ | `bloc_builder.dart:81,186` (BlocListener'a `listenWhen` olarak geçiyor) |
| `BlocSelector` | ✅ | `bloc_selector.dart:28-123`. Karşılaştırma sadece `!=` (satır 118), koleksiyonlar için derin eşitlik yok (#4374 açık). selector değişince yeniden hesaplama 9.1.1'de düzeltildi (#4415) |
| `context.select` | ✅ | provider re-export'u |
| Emit dedupe | ✅ `==` tabanlı | `bloc_base.dart:102` `if (state == _state && _emitted) return`. Equatable/`==` yanlışsa UI güncellenmiyor (docs FAQ "State Not Updating") |
| Codegen zorunluluğu | ❌ gerekmiyor | Ama docs Equatable + `copyWith` + sealed class öneriyor (modeling-state). Event sınıfları da ayrıca yazılıyor |
| freezed | 🟡 | bloclibrary.dev'in indirilen sayfalarında "freezed" 0 kez geçiyor. hydrated_bloc testleri freezed kullanıyor (dev_deps). Bloc IDE eklentisi freezed şablonu üretiyor (#4671 bug, açık). Topluluktaki yaygınlık **DOĞRULANAMADI** (nicel veri yok) |
| Hata yönetimi | 🟡 | `addError`/`onError` (`bloc_base.dart:144-166`). Handler hatası `onError` + `onDone(error)` sonrası **rethrow** ediliyor (`bloc.dart:228-231`), zone'a uncaught olarak düşüyor. State içinde `AsyncValue`/`AsyncError` benzeri yerleşik tip yok, loading/error durumları elle modelleniyor |
| Boilerplate | 🟡 | `BlocBuilder<B, S>` iki tip parametresi istiyor (#560 açık, 4 tepki). Bloc için Event sınıfları + `on<E>` kayıtları gerekiyor |

## 14. `Cubit.emitForEach` (#3555) ve en çok tepki alan açık istekler

- **#3555** "Add emitForEach / emitOnEach Methods to Cubit": **açık**, 20 tepki, 12 yorum, 2022-09-27, `enhancement, feedback wanted`. Bloc'ta `emit.forEach/onEach` var (`emitter.dart:28-54,75-109`). Cubit'te stream'e abone olmak için elle `StreamSubscription` + `close()` override'ı gerekiyor.

**Top-10 açık enhancement issue (tepki sayısına göre, `enhancement` veya `enhancement candidate` etiketli, 2026-12-01):**

| # | Issue | Tepki | Yorum | Etiketler |
|---|---|---|---|---|
| 1 | #3069 cancelable async operations | 73 | 37 | enhancement candidate, feedback wanted, pkg:bloc |
| 2 | #2748 official bloc devtools | 21 | 17 | enhancement, pkg:bloc_tools |
| 3 | #3555 emitForEach/emitOnEach for Cubit | 20 | 12 | enhancement, feedback wanted, pkg:bloc |
| 4 | #3162 Bloc visualisation tooling | 14 | 2 | enhancement candidate, discussion |
| 5 | #4490 bloc_lint: avoid_async_emit | 8 | 3 | enhancement, pkg:bloc_lint |
| 6 | #4008 Make bloc_effects part of this repo (side-effect/one-shot event) | 7 | 11 | enhancement candidate |
| 7 | #4431 bloc_lint: avoid `context.read` in build | 5 | 2 | enhancement, pkg:bloc_lint |
| 8 | #560 BlocBuilder shouldn't need explicit State type | 4 | 5 | enhancement, dependency |
| 9 | #3067 disallow providing a bloc via RepositoryProvider | 4 | 2 | enhancement, pkg:flutter_bloc |
| 10 | #3172 Finalizer to detect/auto-close unclosed blocs | 4 | 1 | enhancement candidate, pkg:bloc |

Sıralamaya girmeyen ama ilgili olanlar: #4639 HydratedBloc migration API (3), #2639 hydrated senkron JSON jank (2), #4217 `on` için "from state" tip argümanı (2), #2802 handler'lar arası transformer (2), #4374 BlocSelector koleksiyon desteği (2). Enhancement olmayan ama en çok tepki alanlar: #139 "Anyone using bloc in production?" (35, discussion), açık PR #3796 fake async (24).

## 15. Bloc'un iyi yaptığı ve eşleşmemiz/geçmemiz gerekenler

1. **İzlenebilirlik:** Her değişim `Transition{currentState, event, nextState}` olarak üretiliyor (`bloc.dart:201-207`). Global `BlocObserver` tüm uygulamanın event/state log'unu tek yerden veriyor. `onDone(event, error, stack)` (bloc 9.1.0) ile handler'ın tamamlanma/hata sinyali de var. Analitik ve crash raporlama entegrasyonu çok kolay.
2. **Undo/redo:** `replay_bloc@0.3.0`: `ReplayCubit`/`ReplayBloc`/`ReplayCubitMixin`, `undo/redo/canUndo/canRedo/clearHistory`, `limit`, `shouldReplay` filtresi (`lib/src/replay_cubit.dart:46-98`, `change_stack.dart:5-49`). Zayıf yanları: geçmiş dışarıya `List<State>` olarak açılmıyor (#3810), `onTransition` kullanıcı event'i yerine `_Undo` görüyor (#4028 bug, açık), son sürüm 2025-01. Paket bakımı yavaş.
3. **Event transformer modeli:** Handler başına deklaratif eşzamanlılık (droppable/restartable/sequential). Basit, test edilebilir.
4. **Test aracı olgunluğu:** `blocTest` deklaratif given/when/then, hata ve diff çıktısı, mocktail entegrasyonu. 1.49M aylık indirme.
5. **Ekosistem:** `bloc_lint` (9 kural: `avoid_flutter_imports`, `avoid_public_bloc_methods`, `avoid_public_fields`, `prefer_bloc`, `prefer_cubit`, `prefer_build_context_extensions`, `avoid_build_context_extensions`, `prefer_file_naming_conventions`, `prefer_void_public_cubit_methods`; `bloc_lint@0.4.4:lib/src/rules/rules.dart`), `bloc_tools` CLI + LSP, VS Code/IntelliJ eklentileri, çok kapsamlı docs/tutorial, Flutter Favorite rozeti.
6. **Basitlik ve kararlılık:** Çekirdek ≈1K satır, `bloc_base.dart` API'si 9.x boyunca stabil, tamamen wasm-ready.

---

## En büyük 5 boşluk (bizim için fırsat)

1. **Gerçek iptal yok.** `restartable` Future/I/O'yu durdurmuyor, sadece emit'i yutuyor. İptal token'ı yok. #3069 (73 tepki) 5 yıldır açık. Cubit'te hiç eşzamanlılık kontrolü yok.
2. **Query/cache katmanı yok.** staleTime, SWR, dedupe, retry/backoff, reconnect/resume'da refetch, pagination primitive'i bulunmuyor. Hepsi elle yazılıyor.
3. **Yaşam döngüsü ve process death entegrasyonu yok.** Lifecycle farkındalığı ve RestorationScope desteği yok. hydrated_bloc "her zaman diske yaz" semantiğinde, migrasyon API'si (#4639) ve performans (#2639) sorunları açık.
4. **Resmî DevTools eklentisi yok** (#2748, #3162 açık). Event log'u sadece kod içindeki `BlocObserver` ile alınabiliyor. Zaman yolculuğu ve görselleştirme yok.
5. **Türetilmiş state ve DI zayıf.** Bloc'lar arası computed/batch yok (docs açıkça yasaklıyor). DI `BuildContext`'e bağlı, dialog/route için `.value` dansı gerekiyor. Testte sahte zaman yok (PR #3796 açık).

## DOĞRULANAMADI listesi

- Provider'ın DevTools eklentisinin (provider 6.1.5+1) BlocProvider/Bloc state'ini anlamlı biçimde gösterip göstermediği.
- Hive CE'nin web'deki depolama backend'i (IndexedDB vb.). Kod düzeyinde incelenmedi.
- Topluluk projelerinde freezed kullanım oranı (nicel kaynak yok).
- Çoklu-bloc "glitch" (ara tutarsız state render'ı) için raporlanmış somut bir issue. Risk yalnızca koddan çıkarım.
- `restartable` iptalinin gerçek ağ isteklerini sonlandırmadığı kaynak kod ve paket doc'uyla doğrulandı, ancak çalışma zamanında test edilmedi (talimat gereği hiçbir kod çalıştırılmadı).
