# Bağımsız denetim: bloc, provider, signals, mobx, flutter_hooks ve Flutter SDK iddiaları (01.12.2026)

Yöntem: pub.dev'den yeni indirilen tarball'lar (`scratchpad/audit-src/<paket>/`, hiçbiri çalıştırılmadı), `pub.dev/api/packages/<n>/score` ve `pub.dev/packages/<n>/score` sayfası, GitHub API (yalnızca `abdullahtas0` token'ı), yerel Flutter SDK `/Users/abdullahtas/Development/flutter` (3.50.0, `ab2912035e`; git tag'leri dahil), bloclibrary.dev (HTTP 200).

Kısaltmalar: **B** = `docs/research/gap/bloc.md`, **P** = `docs/research/gap/provider-signals-mobx-flutter.md`, **M** = `docs/research/gap-matrix.md`, **O** = `docs/research/2026-11-29-ortak-baglam.md`. Satır numaraları denetlenen dosyadaki satırlardır.

Satır numarası ±1 kayan ama doğru sembolü gösteren atıflar DOĞRU sayıldı, kayma notta belirtildi.

## A. YANLIŞ ve KISMEN

| İddia | Dosya | Hüküm | Doğru değer ve kaynak |
|---|---|---|---|
| flutter_bloc lib ≈1.3K satır | B:18 | YANLIŞ | 1128 satır (10 dosya, `flutter_bloc-9.1.2/lib` toplamı) |
| hydrated_bloc lib 867 satır | B:18 | YANLIŞ | 726 satır (6 dosya) |
| replay_bloc lib 489 satır | B:18 | YANLIŞ | 326 satır (4 dosya). bloc 1002, bloc_concurrency 141, bloc_test 475 doğru |
| MobX `runReactions` "batch varsa ertelemiyor" | P:148 | YANLIŞ | Tersi. Batch varken erteliyor: `mobx@2.7.0:lib/src/core/context.dart:363-364` `if (_state.batch > 0 \|\| _state.isRunningReactions) return;` |
| signals pub puanı "150, wasm-ready" | M:33 | YANLIŞ | `signals` 7.1.0: **160/160**, wasm-ready. 150 alanlar signals_flutter ve signals_core (score API) |
| signals'ta olay kaydı / undo ❌ | M:30 | YANLIŞ | `ChangeStackSignal` undo/redo veriyor: `signals_core@7.0.0:lib/src/value/change_stack.dart:46`. P:187 ve P:263 de bunu söylüyor, matris kendi raporuyla çelişiyor |
| "Analyzer'a bağlı paketler web/Wasm puanı alamıyor (… signals_lint 140/160). Ana pakete girerse ana paket de 160'ı kaybeder" | ADR-0002:19 | YANLIŞ (signals_lint kısmı) | signals_lint 140'ın sebebi web değil: "Provide a valid pubspec" 0/10 ve "dependencies up-to-date" 0/10. Platform puanı web olmadan da 20/20 ("5 of 6 platforms"). Kanıt: bloc_lint web desteklemiyor ama 160/160 (pub.dev/packages/{signals_lint,bloc_lint}/score). Web desteği kaybolursa `is:wasm-ready` etiketi gider, puan gitmez. riverpod_lint kısmı bu denetimin kapsamı dışında |
| Repoda toplam 65 açık issue | B:20 | KISMEN | Denetim anında `is:open is:issue` = **64**, PR'ler dahil `is:open` = 91 |
| `retry\|stale\|cache` grep'i lib içinde eşleşme vermiyor, yalnızca hydrated_bloc pubspec'inde var | B:96 | KISMEN | hydrated_bloc lib'inde "cache" yorumlarda geçiyor (`hydrated_bloc.dart:8-17,367,382-383`, `_migration_io.dart:12`). Sonuç (query/cache özelliği yok) doğru |
| Anahtar `runtimeType.toString()` + `id`; obfuscation'da değişir | B:116 | KISMEN | Anahtar `storagePrefix + id`. `storagePrefix` varsayılan olarak `runtimeType`, ama doc yorumu obfuscation/minification için override edilmesini söylüyor (`hydrated_bloc.dart:370-380`) |
| #3900: "Bakımcının önerisi enclosing widget'ı `RestorationMixin` ile yönetmek" | B:63 | KISMEN | Bu fikri kullanıcı önerdi, felangel "This seems like a reasonable place to start" dedi (2023-07-15). 2023-07-18'de "no actionable next steps" diyerek kapattı. closed/completed, 0 tepki, issue |
| bloc_tools puan/beğeni/indirme "–" | B:16 | KISMEN | 0.1.0-dev.26: 160/160, 27 beğeni, 88 982 indirme/30g, `is:wasm-ready` (score API) |
| `grep -ri lifecycle signals_core/lib` sonucu 0 | P:65 | KISMEN | 15 eşleşme var, hepsi genel doc metni (ör. `core/effect.dart:36,51`, `async/state.dart:17`). Uygulama yaşam döngüsü kodu yok, sonuç bu yüzden doğru |
| `DerivationState { upToDate, possiblyStale, stale }` (`derivation.dart:11-23`) | P:147 | KISMEN | Enum 4 değerli: `notTracking, upToDate, possiblyStale, stale` (`mobx@2.7.0:lib/src/core/derivation.dart:3-24`). O:24'teki "4-state" doğru |
| `AppLifecycleListener` callback'leri `onInactive/…/onStateChange` `:106-170` | P:206 | KISMEN | `onStateChange` `:95`'te; diğerleri 106-170 arasında (`widgets/app_lifecycle_listener.dart`) |
| flutter_mobx: "faz idle değilse endOfFrame" | P:150 | KISMEN | `idle` ya da `postFrameCallbacks` değilse bekliyor (`flutter_mobx@2.4.0:lib/src/observer_widget_mixin.dart:92-98`) |
| reaction API `reaction/when/autorun` → `lib/src/api/reaction.dart:11-76` | P:264 | KISMEN | `autorun` :31, `reaction` :70, `when` :98, `asyncWhen` :122. Aralık `when`'i kapsamıyor |
| `ChangeStackSignal` → `change_stack.dart:3` | P:187 | KISMEN | Sınıf `:46`'da. :3 bir doc yorum satırı |
| §0 tablosunda preact_signals, signals_hooks, mobx_codegen puanı "–" | P:18,19,22 | KISMEN | preact_signals **130/160** (signals'ın reaktif çekirdeği), signals_hooks 120/160, mobx_codegen 150/160 (score API) |
| bloc: "160, hepsi wasm-ready" | M:33 | KISMEN | Runtime paketleri (bloc, flutter_bloc, bloc_concurrency, hydrated_bloc, replay_bloc, bloc_test) doğru. bloc_lint wasm-ready değil, `platform:web` etiketi yok (B:171 de bunu söylüyor) |
| "Flutter arka planda frame üretmeyi durdurur, ama timer ve future'lar çalışmaya devam eder (`scheduler/binding.dart:416-429`)" | M:40, P:210 | KISMEN | 416-429 yalnızca hidden/paused/detached'ta `_setFramesEnabledState(false)` yapıldığını gösteriyor. Timer/future davranışı bu satırlarda yok ve OS'e bağlı (iOS süreci askıya alabilir). Kaynak timer kısmını desteklemiyor |
| "Restoration API'si yalnızca bir widget'ın `State`'ine bağlanıyor" | M:58 | KISMEN | Yalnızca State'e bağlı olan `RestorationMixin` (`widgets/restoration.dart:647`). `RestorationManager.rootBucket` (`services/restoration.dart:210`) ve `RestorationBucket` (`:504`, claimChild) State olmadan da kullanılabiliyor. Cümlenin devamındaki "bucket elle sahiplenilmeli" ifadesi bunu zaten kabul ediyor |
| mobx #1064 "codegen zinciri kırık" | O:17, ADR-0003:6 | KISMEN | #1064 issue değil, **açık PR**: "`useDeepEquality` option is not being passed to the generated code" (+1, 7 yorum). Belirli bir hata, zincirin tamamı kırık değil |
| mobx #937 "implicit Observer kırılganlığı" | O:17 | KISMEN | Başlık: "(Philosophical question) Make dependency more explicit?". Açık issue, 5 tepki, 13 yorum. Riverpod tarzı açık bağımlılık üzerine bir beyin fırtınası, hata raporu değil |
| Flutter **3.50.0** (11.11.2026) güncel stable | O:6 | KISMEN | Yerel SDK'da `3.50.1` tag'i var (commit 2026-11-19). `3.50.0` tag commit'i 2026-11-09. 11.11 tarihi yerelde doğrulanamadı |

## B. DOĞRULANAMADI

| İddia | Dosya | Hüküm | Not |
|---|---|---|---|
| Scheduler sağlamlığı: bloc ✅, provider ✅, signals 🟡 | M:28 | DOĞRULANAMADI | Raporlarda kanıt yok. Karşı kanıt: preact `endBatch` her effect hatasını yakalayıp kuyruğa devam ediyor (`preact_signals@7.0.0:lib/src/batch.dart:72-90`), yani signals'ın 🟡'su desteksiz. mobx ✅ doğrulandı (`context.dart:395-408` catch + reset + finally) |
| pub.dev 30g indirmeleri 29.11 itibarıyla (flutter_bloc 2.42M, provider 1.12M, signals 26K, mobx 127K) | O:10 | DOĞRULANAMADI | Geçmiş anlık görüntü. 01.12 değerleri: 2.35M / 1.07M / 24.8K / 122K. Beğeni ve puanlar birebir tutuyor |
| Flutter docs Options sayfası tek bir topluluk paketi önermiyor; docs ChangeNotifier vurgusunu güçlendirdi | O:11 | DOĞRULANAMADI | Options sayfası istemci tarafında render ediliyor, içerik çıkarılamadı. "Simple app state" ve "Architecture DI" sayfalarında `provider` geçiyor (DOĞRU) |
| provider/signals DevTools uzantılarının ekranda ne gösterdiği; #504 3.50'de de sürüyor mu | P:286, M:66 | DOĞRULANAMADI | Önceki raporla aynı: çalıştırmadan doğrulanamaz |
| Restoration verisi için platform boyut sınırı | P:285, M:67 | DOĞRULANAMADI | SDK yalnızca "Some platforms restrict the size" diyor (`services/restoration.dart:68-75`). Bu kısım doğru |

## C. DOĞRU

### bloc ekosistemi (B)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| Sürümler, tarihler, 160/160, beğeni ve 30g indirme (bloc 3228/2.49M, flutter_bloc 8089/2.35M, bloc_concurrency 596/751K, hydrated_bloc 974/229K, replay_bloc 190/30K, bloc_test 670/1.49M, bloc_lint 28/210K) | B:9-15 | DOĞRU | pub.dev API + score API |
| flutter_bloc `provider: ^6.0.0` üzerine kurulu | B:18 | DOĞRU | `flutter_bloc-9.1.2/pubspec.yaml:18` |
| bloc 1.0K, bloc_concurrency 141, bloc_test 475 satır | B:18 | DOĞRU | 1002 / 141 / 475 |
| 6 runtime paketinde lifecycle/WidgetsBindingObserver grep'i boş; tek eşleşme `bloc_observer.dart:93` | B:48 | DOĞRU | grep |
| #4221 kapalı/completed, 3 tepki; bakımcı "behaving as expected" | B:50 | DOĞRU | issue, felangel 2024-08-28 |
| #2072 ve #1323 "AppLifecycleState" kapalı, 0 tepki, soru | B:51 | DOĞRU | ikisi de issue, `question` etiketli |
| Restoration API kullanımı yok (grep boş) | B:57 | DOĞRU | grep |
| `hydrate()` constructor'da senkron okuyor (:183), geri yazıyor (:197-203) | B:59 | DOĞRU | `hydrated_bloc.dart:67,113` (constructor'lar) ve 177-208 |
| `onChange` her değişimde `toJson` + write, debounce yok (:216-233) | B:60, B:117 | DOĞRU | `hydrated_bloc.dart:216-233` |
| #2087 "Hydrated Bloc only if recovering from tombstoning": açık, 1 tepki, 0 yorum, 2021 | B:62 | DOĞRU | issue |
| `clear()` satır 385, kutu `hydrated_box` | B:68-70 | DOĞRU | `hydrated_bloc.dart:385`, `hydrated_storage.dart:106,112` |
| Varsayılan transformer flatMap (`bloc.dart:61-65`, `_FlatMapStreamTransformer` 334-377) | B:75 | DOĞRU | birebir |
| `on<E>(handler, {transformer})` `bloc.dart:178-242` | B:76 | DOĞRU | birebir |
| bloc_concurrency: concurrent 15-17, sequential 14-16, droppable 13-74, restartable switchMap 22-24 | B:78-81 | DOĞRU | birebir. CHANGELOG 0.3.1 droppable düzeltmeleri doğru |
| restartable zinciri: `onCancel: emitter.cancel` (212-215), `_isCanceled` (emitter 141-145), `if (!_isCanceled)` (135), `_close` (182-188), `isDone` (139) | B:85-88 | DOĞRU | `bloc/lib/src/bloc.dart`, `emitter.dart` |
| restartable doc: "pending Future or I/O … continue running" (`restartable.dart:12-17`), 0.3.1'de eklendi | B:87 | DOĞRU | dosya + CHANGELOG "docs: clarify `restartable` cancellation" |
| #3069 açık, 73 tepki (54 👍), 37 yorum, 2021-12-16, etiketler; 2025-03-29 maybeEmit reddi; 2026-04-26 #4490'a yönlendirme | B:89 | DOĞRU | issue + felangel yorumları |
| "#3069 5 yıldır açık" | B:232, M:19 | DOĞRU (yaklaşık) | 2021-12-16'dan beri, 01.12.2026'da 4 yıl 11,5 ay |
| #3888 açık, `bug, pkg:bloc_concurrency, needs triage`, 2023-06-24 | B:90 | DOĞRU | issue |
| Cubit `BlocBase`'i extend ediyor (`cubit.dart:21-24`); kapalıyken emit `StateError` (`bloc_base.dart:99-100`); Bloc'ta `if (super.isClosed) return` (`bloc.dart:199`) | B:91 | DOĞRU | birebir |
| Transformer'lar handler bazında (`restartable.dart:19-21`); #2802 açık | B:92 | DOĞRU | issue, 2 tepki |
| #2280 Normalized state kapalı | B:96 | DOĞRU | issue |
| Infinite-list tutorial'ı HTTP 200; `hasReachedMax`, copyWith, Equatable, droppable + throttle | B:101 | DOĞRU | bloclibrary.dev |
| #2785 açık, 1 tepki | B:102 | DOĞRU | issue |
| PR #4839 açık, 2026-07-16 | B:103 | DOĞRU | PR |
| `hive_ce: ^2.0.0`; build 94-120; `Storage` 13-29; Lock 127,137 | B:109-111 | DOĞRU | `hydrated_storage.dart`, pubspec |
| `HydratedCipher`/`HydratedAesCipher` 6-40 | B:112 | DOĞRU | `hydrated_cipher.dart` |
| `HydratedStorageDirectory.web` (49, 104-108); 10.0.0 BREAKING wasm (#4313) | B:113 | DOĞRU | dosya + CHANGELOG |
| `_migration_io.dart:7-23` yalnızca eski `.hydrated_bloc.json`'dan taşıyor | B:114 | DOĞRU | birebir |
| #4639 "HydratedBloc migration API" açık, 3 tepki, 2025-10-14 | B:114 | DOĞRU | issue |
| `HydrationErrorBehavior` overwrite varsayılan (9-32) | B:115 | DOĞRU | birebir |
| #2639 açık, 2 tepki, 2021 | B:117, ADR-0016:9 | DOĞRU | issue |
| #2633 açık, 22 yorum; #3059 açık, 4 tepki | B:118-119 | DOĞRU | ikisi de issue |
| `extension/devtools` ve `postEvent`/`registerExtension` yok | B:124 | DOĞRU | grep |
| #2748 açık, 21 tepki, 17 yorum, 2021-09-18, `pkg:bloc_tools` | B:125, ADR-0015, VISION:28 | DOĞRU | issue |
| #3162 açık, 14 tepki; #4198 kapalı | B:126-127 | DOĞRU | issue |
| `BlocObserver` hook'ları 7-70 (onDone dahil); `MultiBlocObserver` 88-153 (9.2.0, #4714) | B:129-130 | DOĞRU | dosya + CHANGELOG |
| `Bloc.observer` statik (`bloc.dart:48`), `bloc_base.dart:64`'te yakalanıyor | B:132 | DOĞRU | birebir |
| bloc_tools komutları `new`, `lint`, `language_server` | B:133 | DOĞRU | `lib/src/commands/` |
| provider 6.1.5+1 `extension/devtools/config.yaml` taşıyor | B:134 | DOĞRU | dosya var |
| `blocTest` parametreleri 139-171; zone 246-255; diff 215-236, 315-349 | B:138-139 | DOĞRU | `bloc_test.dart` |
| `MockBloc`/`MockCubit` (`mock_bloc.dart:26,50`) | B:140 | DOĞRU | birebir |
| `wait:` gerçek `Future.delayed` (:210); global observer değişimi (190-195) | B:142-143 | DOĞRU | birebir |
| PR #3796 açık, 24 tepki, 2023-04-18, son güncelleme 2026-03-14 | B:142, M:29 | DOĞRU | **PR** |
| #3097 ve #4203 açık | B:144 | DOĞRU | issue |
| Doküman alıntısı "it may be tempting… You should not do this… no bloc should know about any other bloc" | B:149, M:27 | DOĞRU | bloclibrary.dev/architecture |
| #3816 kapalı/completed, 32 tepki | B:150 | DOĞRU | issue |
| `bloc_base.dart:66` `StreamController<State>.broadcast()`, `sync` yok | B:152 | DOĞRU | birebir |
| #538 MultiBlocBuilder kapalı, 60 tepki; #1902 kapalı | B:153 | DOĞRU | issue |
| `BlocProvider(create:)` dispose (127-133), `lazy = true` (41), `.value` dispose etmiyor (121-126) | B:157-158 | DOĞRU | `bloc_provider.dart` |
| `Bloc.close()` sırası (`bloc.dart:311-321`) | B:159 | DOĞRU | birebir |
| #3172 açık, 4 tepki; #4490 açık, 8 tepki | B:161-162 | DOĞRU | issue |
| RepositoryProvider `dispose` 9.1.0'da (#4356) | B:163 | DOĞRU | flutter_bloc CHANGELOG |
| Web/Wasm etiketleri (bloc ve flutter_bloc flutter-favorite; bloc_lint'te web yok) | B:167-171 | DOĞRU | score API |
| provider üzerine kurulu (`bloc_provider.dart:4-5,97`, `repository_provider.dart:39`); re-export `flutter_bloc.dart:8-9` | B:176-177 | DOĞRU | birebir |
| `FlutterError` (`bloc_provider.dart:98-110`); FAQ "BlocProvider.of() Fails to Find Bloc"; concepts sayfasında `BlocProvider.value` | B:180-181 | DOĞRU | kaynak + docs |
| #3067 açık, 4 tepki | B:183 | DOĞRU | issue |
| `buildWhen` (`bloc_builder.dart:81,186`); `BlocSelector` 28-123, `!=` :118; #4374 açık; 9.1.1 #4415 | B:189-190 | DOĞRU | kaynak + CHANGELOG |
| Emit dedupe `bloc_base.dart:102`; FAQ "State Not Updating" | B:192 | DOĞRU | birebir |
| bloclibrary.dev indirilen sayfalarında "freezed" 0; hydrated_bloc dev_deps'te freezed; #4671 bug açık | B:194 | DOĞRU | grep, `pubspec.yaml:28-34`, issue |
| `addError/onError` 144-166; handler hatası rethrow (`bloc.dart:228-231`) | B:195 | DOĞRU | birebir |
| #560 açık, 4 tepki | B:196 | DOĞRU | issue |
| #3555 açık, 20 tepki, 12 yorum, 2022-09-27; `emit.forEach/onEach` (`emitter.dart:28-54,75-109`) | B:200 | DOĞRU | issue + kaynak |
| Top-10 enhancement listesi (sıra, tepki, yorum) | B:204-215 | DOĞRU | GitHub search, `label:enhancement` ve `label:"enhancement candidate"` sort=reactions |
| Listede olmayanlar #4217 (2), #4374 (2); #139 (35, discussion) | B:217 | DOĞRU | issue |
| Transition (`bloc.dart:201-207`); onDone 9.1.0 (#4633) | B:221 | DOĞRU | kaynak + CHANGELOG |
| replay_bloc API (`replay_cubit.dart:46-98`, `change_stack.dart:5-49`); #3810, #4028 açık; son sürüm 2025-01-12 | B:222 | DOĞRU | kaynak, issue, pub API |
| bloc_lint'in 9 kuralı (`rules.dart`) | B:225 | DOĞRU | birebir |
| bloc #2526 on<Event> kapalı, 520 tepki | O:15 | DOĞRU | issue |

### provider (P, M, O, ADR)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| 6.1.5+1, 2025-08-19, 150/160, 11015 beğeni, 1 069 520 indirme, Flutter Favorite | P:14 | DOĞRU | pub API + score |
| 10 puan "static analysis" kaybı | P:14 | DOĞRU | 40/50, 4 lint INFO bulgusu (ör. `provider.dart:418` type parametresi gölgeleme). P:288'de DOĞRULANAMADI denen sebep artık doğrulanabiliyor |
| 5248 yıldız, 44 açık, son commit 2026-09-29 (#924), 15 aydır sürüm yok | P:31 | DOĞRU | repo API |
| `AppLifecycle` grep 0; #799 açık, +1, 2023 | P:61 | DOĞRU | grep, issue |
| Restoration grep 0; #564 açık, +0, 2020; #568 kapalı, merge edilmedi | P:72-73, M:18 | DOĞRU | #568 bir **PR** |
| `canceled = false` / `() => canceled = true` | P:79 | DOĞRU | `async_provider.dart:135,166` (iddiada 134, 1 satır kayık) |
| `extension/devtools/config.yaml` version 0.0.1; `ProviderBinding` :75, olaylar :85, :90, `ProviderNode.value` :71 | P:120-121 | DOĞRU | birebir |
| #905 açık +7; #909, #883 açık; #932, #930 açık PR (2026-11-09) | P:122, M:26 | DOĞRU | ilk üçü issue, son ikisi PR |
| `spyPostEvent` `devtool.dart:21` | P:133 | DOĞRU | birebir |
| `select` :250, `updateDependencies` :442 | P:152 | DOĞRU | `inherited_provider.dart` |
| `Provider(dispose:)` :245; `FutureProvider`'da dispose yok (184-193); #912 açık PR, +0, 2025-06-13 | P:158-159, O:18 | DOĞRU | kaynak + PR |
| #928 açık PR 2026-11-09 | P:160 | DOĞRU | PR |
| `ProviderNotFoundException` :479; #862 açık, +5, 7 yorum, 2024-02-23; nested Navigator / go_router önerisi | P:178, M:32, ADR-0005:6 | DOĞRU | issue (`enhancement` etiketli) |
| #916 açık, `bug, question`; bakımcı "I doubt that"; 2026-01'de tekrar şikâyet | P:179, O:18 | DOĞRU | issue |
| #831 debug/release farkı | O:18 | DOĞRU | issue |
| `updateShouldNotify=false`, özel InheritedElement, selector temizliği microtask'te | O:25 | DOĞRU | `inherited_provider.dart:356-358,372,459` |

### signals (P, M, O, ADR, INV)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| Sürüm tablosu: signals 160/714/24 845; signals_flutter 150/93/35 627; signals_core 150/12/39 246; tarihler | P:15-19 | DOĞRU | pub API + score |
| signals şemsiye paketi core + flutter + hooks'u export ediyor; core preact_signals ^7.0.0 üzerine kurulu | P:15,17 | DOĞRU | pubspec + `lib/*.dart` |
| 826 yıldız, 37 açık, son commit 2026-11-06 (#511) | P:32 | DOĞRU | repo API |
| `appLifecycleSignal` sabit `resumed` (:9); `initWidgetsBindingSignals` 36-43; :41 listener, :42 ikinci `addObserver` | P:63-64 | DOĞRU | `signals_flutter@7.1.0:lib/src/extended/widgets_binding.dart` |
| SDK constructor'ı zaten `addObserver(this)` çağırıyor (:81), sonuçta çift kayıt; ikinci çağrı :216'da no-op | P:64, M:57, ADR-0012:11 | DOĞRU | `app_lifecycle_listener.dart:81,216-220`; `WidgetsBinding.addObserver` tekilleştirmiyor (`widgets/binding.dart:887`) |
| `extended` altında, `coverage:ignore` | P:65 | DOĞRU | `extended.dart:6`, dosya :5 |
| PR #102 kapalı/merge, +1 | P:66 | DOĞRU | PR |
| Restoration grep'i sadece `canvas.restore()` ve yorum eşleşmesi veriyor; signals/mobx'ta restoration issue'su yok | P:72-74 | DOĞRU | grep, GitHub search (mobx: tek eşleşme alakasız webpack bump'ı) |
| `_executeFuture` + `if (_currentFuture == future)` son gelen kazanır; CancelToken grep 0 | P:81 | DOĞRU | `future.dart:191,201` (iddiada :190, 1 satır kayık) |
| `dispose()` `_currentFuture`'ı sıfırlamıyor → `SignalsWriteAfterDisposeError` (`signals.dart:55-61`); #507 açık, +1, 2026-09-17 | P:82, M:19, O:16 | DOĞRU | `future.dart:185-189` (iddiada 184-188); issue gövdesindeki repro aynı hatayı veriyor |
| `TimerSignal` (`utils/timer.dart:7`) periyodik | P:83 | DOĞRU | birebir |
| #441 MutationSignal açık PR, +3; 7.0.0'da grep 0 | P:84 | DOĞRU | PR, grep |
| `retry\|staleTime\|isStale` grep 0; tek eşleşme signals_hooks'ta "Retry" metni | P:93 | DOĞRU | `signals_hooks/lib/src/async.dart:173` |
| `AsyncDataReloading` :218, `AsyncDataRefreshing` :237; `reload()` :274, `refresh()` :282 | P:96-97 | DOĞRU | birebir |
| `SignalContainer` :64, `cache` :66, `call` :84, eviction :91; cache varsayılan false | P:98-99 | DOĞRU | `core/container.dart:64-95` |
| pagination grep 0; #212 kapalı soru | P:104-105 | DOĞRU | grep, issue |
| `PersistedSignalMixin`; `init()` :127; getter `init().ignore()`; setter `save().ignore()` | P:111 | DOĞRU | `persisted/signal.dart:116,127,139,146` (iddiada :115) |
| `SignalsKeyValueStore` :35, `SignalsInMemoryKeyValueStore` :54 | P:112 | DOĞRU | birebir |
| signals DevTools config version 0.0.7; derlenmiş JS'te "Graph" ve `ext.signals.*` olayları | P:124 | DOĞRU | `extension/devtools/build/main.dart.js` |
| `DevToolsSignalsObserver` :47; `registerExtension('ext.signals.getAllNodes')` :95 | P:125 | DOĞRU | `devtool.dart:47,94-95` |
| `observer.dart:53-54` kDebugMode varsayılanı; :191 `log`, :200 `value?.toString()`; #512 açık, 2026-11-19 | P:126, INV-51, ADR-0015:12 | DOĞRU | birebir + issue |
| #504 açık, 2026-09-01, Flutter 3.44.7'de detay ve graph görünmüyor | P:127, M:26 | DOĞRU | issue gövdesi |
| `overrideWith` deprecated, lite_ref'e yönlendiriyor (`computed.dart:345`) | P:134 | DOĞRU | `computed.dart:344-347` |
| preact `computed.dart:142` ve `:147` kısa devre ve versiyon kontrolü | P:141 | DOĞRU | birebir |
| `startBatch` :43, `endBatch` :51, batchedEffect döngüsü :61-72 | P:142 | DOĞRU | `preact_signals/lib/src/batch.dart` |
| signals_flutter `_rebuild` idle değilse `endOfFrame`, sonra `setState` (122-131) | P:143 | DOĞRU | `mixins/signals.dart:122-131` |
| #363 açık, +0, 8 yorum; bakımcı "This is expected… nearest builder element" (2025-03-04) | P:144, O:16 | DOĞRU | issue |
| #499 açık (yeniden açıldı); 3–5× iddiası issue gövdesinde var, bakımcı doğrulamadı | P:145, O:16, ADR-0013:6 | DOĞRU | issue gövdesi :40-41; rodydavis motoru değiştirmeyeceğini söyledi |
| `autoDispose` varsayılanı false (`options.dart:14`) | P:162 | DOĞRU | `options.dart:14,60,102,148`; `signal.dart:32` |
| `.watch` WeakReference + Finalizer (`extensions/signal.dart:62-73`), `el.mounted` kontrolü | P:163 | DOĞRU | birebir |
| `SignalProvider` :46, dispose 201-212 | P:164,180 | DOĞRU | `inherited_widget/signal.dart` |
| `linkedSignal`, `SignalCustomPaint` dosyaları var | P:187 | DOĞRU | `core/linked_signal.dart`, `render/paint.dart` |
| #509/#510 analyzer kilidi (signals_lint) | O:16, ADR-0002:20 | DOĞRU | ikisi de açık issue |
| signals.dart'ta açık bug 0 | O:16 | DOĞRU | `is:open is:issue label:bug` = 0 |
| signals_lint 140/160 (sayı olarak) | ADR-0002:19 | DOĞRU | score API. Sebebi için YANLIŞ satırına bakın |
| preact mekanikleri: `version = -1` yeniden kullanımı, batch snapshot | O:23 | DOĞRU | `listenable.dart:70,101`, `batch.dart:8-15` |

### mobx / flutter_mobx (P, M, O, ADR)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| mobx 2.7.0 160/1333/122 392 FF; flutter_mobx 2.4.0 160/720/117 493; mobx_codegen 2.8.0 | P:20-22 | DOĞRU | pub API + score |
| flutter_mobx `provider ^6.1.5+1`'e bağımlı | P:21,181 | DOĞRU | `pubspec.yaml:23` |
| 2464 yıldız, 71 açık, son commit 2026-10-23 (#1095) | P:33 | DOĞRU | repo API |
| `FutureStatus` :3, `replace()` :156, `AsyncAction.run` :17 | P:86 | DOĞRU | birebir |
| `scheduler` :29, `createDelayedScheduler(delay)` :50 | P:87 | DOĞRU | `reaction_helper.dart` |
| 2.7.0 CHANGELOG "Cancel scheduled reaction and when-timeout timers on disposal" | P:88 | DOĞRU | CHANGELOG:8 |
| #804 açık, +3, 2022 | P:114, M:25 | DOĞRU | issue |
| extension/devtools yok; #215 açık, +15, 18 yorum, 2019-07-10, son güncelleme 2022-09 | P:128, M:26, ADR-0015, VISION:28 | DOĞRU | issue |
| `ReactiveContext.spy` :135; `ReactiveContext({config})` :106; `mainContext` `api/context.dart:8` | P:128,135 | DOĞRU | birebir |
| `maxIterations` varsayılan 100 (:63), "doesn't converge" :380 | P:148 | DOĞRU | `context.dart:63,380` |
| `invalidate()` :81, `_markNeedsBuildImmediatelyOrDelayed` :83 | P:150 | DOĞRU | birebir |
| Observer her constructor'da `debugFindConstructingStackFrame()` çağırıyor, gövde assert içinde; #705 açık | P:151 | DOĞRU | `observer.dart:26,68-71`; issue |
| `unmount()` `_reaction!.dispose()` :140; `Computed(keepAlive:)` :58 | P:166 | DOĞRU | birebir |
| 2.7.0 "native and release-Wasm performance suites with 35 workloads"; flutter_mobx 2.4.0 "Fix Observer debug caller names for Dart Wasm" | P:172 | DOĞRU | CHANGELOG'lar |
| `Observable` ve `Action` sınıfları (:3); `MakeObservable` :28, `useDeepEquality = true` :32 | P:189-190 | DOĞRU | birebir |
| #753 açık, +4, 2022 | P:190, ADR-0003:6, O:17 | DOĞRU | issue |
| GitHub README satır 29 "We are looking for maintainers…", pub README'de yok | P:191, O:17 | DOĞRU | repo README:29; tarball README'sinde grep 0 |
| İki dalgalı reaction kuyruğu + iterasyon limiti + creation stack; action = untracked + batch + allowStateChanges | O:24 | DOĞRU | `context.dart:376-392`, `action.dart:94-96` |
| Codegen'siz `Observable`/`Computed`/`Action` kullanılabilir | P:189 | DOĞRU | `core/` sınıfları |

### flutter_hooks (P)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| 0.21.4, 2026-11-06, 160/160, 2431 beğeni, 449 613 indirme, min Flutter 3.47.0 | P:23 | DOĞRU | pub API, `pubspec.yaml:10` |
| `useAppLifecycleState` :10, `useOnAppLifecycleStateChange` :15; ham `WidgetsBindingObserver` (32-56) | P:68 | DOĞRU | `widgets_binding_observer.dart` |
| `_activeCallbackIdentity` :58, :97/:104 son gelen kazanır; `useDebounced` `debounced.dart:21`; `useFuture` :25 `preserveState` | P:89,267 | DOĞRU | birebir |
| 0.21.4: material_ui/cupertino_ui uyumu; `useSingleTickerProvider` → `TickerMode.getValuesNotifier` | P:192 | DOĞRU | CHANGELOG, `animation.dart:228` |
| keys ile hook kimliği | P:153, O:26 | DOĞRU | `framework.dart:123-155` |

### Flutter SDK 3.50 (P, M, ADR)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| Yerel SDK 3.50.0 stable, `ab2912035e` (2026-11-09), Dart 3.14.0, DevTools 2.61.0 | P:25 | DOĞRU | `bin/cache/flutter.version.json` |
| `AppLifecycleState` enum :2376 (detached :2389, resumed :2409, inactive :2440, hidden :2453, paused :2463) | P:204 | DOĞRU | `sky_engine/lib/ui/platform_dispatcher.dart` |
| `AppLifecycleListener` :65; constructor :79-81; `onExitRequested` :164, `didRequestAppExit` :205; `dispose` :180; geçiş tablosu 213-272 | P:205-208 | DOĞRU | `widgets/app_lifecycle_listener.dart` |
| `lifecycleState` :397; 416-429 hidden/paused/detached'ta frame'ler kapanıyor | P:209-210 | DOĞRU (frame kısmı) | `scheduler/binding.dart`. Timer kısmı için KISMEN satırına bakın |
| `didChangeAppLifecycleState` :371, `didChangeViewFocus` :383, `didRequestAppExit` :396, `didHaveMemoryPressure` :404 (dispatch :1386) | P:211-214 | DOĞRU | `widgets/binding.dart` |
| `RestorationManager` :158; rootBucket :210; isReplacing :233; handle… :271; scheduleSerializationFor :352; flushData :421 | P:220 | DOĞRU | `services/restoration.dart` |
| `RestorationBucket` :504; StandardMessageCodec :45, :653 | P:221, M:58 | DOĞRU | birebir |
| Boyut uyarısı 68-75, frame sonunda engine'e (76-80), web geri/ileri yeni root bucket (60-66) | P:222-224, ADR-0017:11 | DOĞRU | birebir |
| `RestorationScope` :56, `UnmanagedRestorationScope` :194, `RootRestorationScope` :262; `RestorableProperty` :438; `RestorationMixin on State` :647 ve üyeleri (669/721/741/772/884) | P:225-227 | DOĞRU | `widgets/restoration.dart` |
| `RestorableValue` :74; primitif tipler 182-358; `RestorableListenable` :394, `RestorableChangeNotifier` :441; TextEditingController :470, Enum :615, EnumN :521 | P:228-231 | DOĞRU | `widgets/restoration_properties.dart` |
| `TickerMode` :25, `forceFrames` :53, `valuesOf` :139, `of` :78 deprecated, `getValuesNotifier` :175, `getNotifier` :118 deprecated, `merge` :194 | P:237-240 | DOĞRU | `widgets/ticker_provider.dart` |
| `Visibility` `indexed_stack.dart:236`; `RouteObserver` :2433, RouteAware 2517-2546; `offstage` :1949; `isCurrent` :585, `isActive` :641 | P:241-243 | DOĞRU | birebir |
| SDK'da görünürlük bildirimi widget'ı yok | P:244 | DOĞRU | grep |
| `foundation.dart:14` `package:listen` export'u; pubspec'te `listen: ^1.0.1`; listen-1.0.1 satırları (:88, :145, :384, :421, :538); paket saf Dart (yalnızca `meta`) | P:248-250, M:56 | DOĞRU | yerel SDK, pub-cache ve indirilen tarball aynı |
| Taşıma 3.50'de geldi | M:56 | DOĞRU | "Migrate to listen package (#189111)", 2026-08-31; onu içeren ilk stable tag 3.50.0 (3.48/3.49 stable tag'i yok) |
| `ListenableBuilder` `transitions.dart:1131`, `ValueListenableBuilder` :71 | P:251 | DOĞRU | birebir |

### Matris hücreleri ve diğer özet iddialar (M, ADR, VISION)

| İddia | Dosya | Hüküm | Kaynak |
|---|---|---|---|
| Yaşam döngüsü: bloc ❌, provider ❌, signals 🟡 tek global sinyal ve hatalı kurulum, mobx ❌ | M:17 | DOĞRU | yukarıdaki grep'ler + `widgets_binding.dart` |
| Restoration: dört paketin hiçbirinde yok | M:18, M:39, ADR-0012:23 | DOĞRU | grep |
| Mutation concurrency: bloc 🟡 (yalnızca Bloc'ta), diğerleri ❌ | M:20 | DOĞRU | `cubit.dart:21-24`; signals'ta MutationSignal yok |
| staleTime: signals 🟡 keyed cache, stale time yok; diğerleri ❌ | M:21 | DOĞRU | `container.dart` |
| Dönüşte tazeleme, retry, sayfalama: dördünde de ❌ | M:22-24 | DOĞRU | grep |
| Persistence: signals 🟡 sürümleme yok; provider ❌; mobx ❌ (#804) | M:25 | DOĞRU | kaynak + issue (bloc'un ✅ hücresi bloc.md'deki 🟡 ile tutarsız, ama olgusal hata değil) |
| Türetilmiş durum: provider 🟡 ProxyProvider, signals ✅, mobx ✅ | M:27 | DOĞRU | `proxy_provider.dart`, preact, derivation |
| Context'siz erişim: bloc ❌, provider ❌ (#862), signals ✅, mobx ✅ | M:32 | DOĞRU | kaynak + issue |
| provider 150 wasm-ready, mobx 160 wasm-ready | M:33 | DOĞRU | score API |
| "bloc politikaları sunuyor ama iptal etmiyor" | M:41 | DOĞRU | `restartable.dart:12-17` |
| bloc #3069 73 tepki | ADR-0010:6, VISION:26 | DOĞRU | issue |
| hydrated_bloc senkron JSON jank #2639 açık | ADR-0016:9 | DOĞRU | issue |
