# Ortak doğrulanmış bağlam (29.11.2026) — geniş beyin fırtınası için

Kaynaklar: pub.dev API, GitHub API + raw kaynak kodu, dart.dev / docs.flutter.dev / api.dart.dev, Flutter CHANGELOG. GetX tartışma kapsamı DIŞINDA — bahsetmeyin.

## Ekosistem (doğrulandı)
- Stabil Dart **3.14.1** (17.11.2026), Flutter **3.50.0** (11.11.2026, Dart 3.14). Dart 3.13'te primary constructors stabil, 3.12'de private named params, records/sealed/pattern matching 3.0, extension types 3.3 (sıfır maliyet), const canonicalization var. `FutureRecord2..9` uzantıları `dart:async`'te `@Since("3.0")` ile gerçekten var (future_extensions.dart, api.dart.dev).
- Makrolar Ocak 2025'te iptal edildi; augmentations hâlâ yok (`dart-lang/language#4154` açık, son güncelleme 25.02.2026). build_runner 2.17.1 (2.13: 1.4–4×, 2.14: incremental 2× + AOT default + JIT fallback). Analyzer plugin sistemi 3.10+, `analysis_server_plugin` 0.3.26.
- WASM: dart2wasm'de `dart.library.isolate == false`, `Isolate.spawn`/`ReceivePort` UnsupportedError. Flutter `compute` web'de mevcut event loop'ta koşar. `TransferableTypedData` geçerli. `Isolate.run` Dart 2.19'dan beri.
- Record'lar yapısal `==`; List/Set/Map referans `==` (dart.dev/language/records, api.dart.dev Object.==).
- pub.dev 30 günlük (indirme/like/points): riverpod 3.5.0 4.72M/4046/160; flutter_bloc 9.1.2 2.42M/8089/160; provider 6.1.5+1 1.12M/11015/150; signals 7.1.0 26K/714/160; mobx 2.7.0 127K/1333/160; state_beacon 4.0.0 6.58K/49/160. İndirmeler transitive içerir; gerçek kullanım oranı değildir.
- Resmi Flutter docs: Options sayfası tek topluluk paketi önermiyor; Simple tutorial + Architecture DI hâlâ provider kullanıyor. Flutter 3.50'de state için yeni yerleşik primitive yok; docs ChangeNotifier/ValueNotifier vurgusunu güçlendirdi.

## Issue kanıtları (GitHub API, PR'ler hariç)
- riverpod: 21 bug / 75 enhancement / 38 documentation / 15 linter. #4008 (215 rx, 202 yorum), #4752 (57 rx), #1039 graf (66 rx, 5 yıl), #67 async birleştirme (36 rx), #1664 staleTime/cacheTime (31 rx), #4172 pattern matching (39 rx), #4758 agent skill dosyaları (20 rx), #4808 scheduler kilitlenmesi (açık), mutation+offline experimental.
- bloc: #3069 async iptal (73 rx), #2748 resmi DevTools (21 rx, 5 yıl), #3555 Cubit.emitForEach (20 rx), #2526 on<Event> (520 rx, çözüldü).
- signals.dart: 0 açık bug; #363 surgical tracking sadece senkron build'de; #507 pending future dispose; #509/#510 analyzer kilidi; #512 observer PII; #499 motor değişimi (3–5× iddiası bakıcı tarafından DOĞRULANMADI).
- mobx.dart: README bakıcı arıyor; #215 DevTools (2019'dan beri), #937 implicit Observer kırılganlığı, #1064 codegen zinciri kırık, #753 codegen maliyeti.
- provider: #862 dialog/route context kopması, #916 select kırılganlığı, #831 debug/release farkı, #912 FutureProvider dispose PR.
- state_beacon #194: imperatif async concurrency stratejileri yok; bakıcı "Dart Future'lar iptal edilemez" diyor.

## Kaynak seviyesi mekanikler
- Riverpod: ProviderPointerManager O(1) pointer indirection; graf `subscriptions`/`dependents` üzerinden (ayrı `_dependency` alanı yok); `_mustRecomputeState` + recursive invalidate; frame-sonu Vsync scheduler + Task dedupe + pump; pause/resume + geciktirilmiş subscription kapanışı; `select` eşik filtresi; AsyncValue `isRefreshing/isReloading`. Zaaflar: #4808 kilitlenme, copyWithPrevious internal (#4264), mutation concurrency sınırı yok, DevTools mutation event yok, graf yok.
- Signals: version'lu çift bağlı Node, `version=-1` dependency reuse, ilk/son aboneye göre abonelik, `needsToRecompute` glitch-free flush, BatchSnapshot A→B→A rollback, effect cleanup sözleşmesi.
- MobX: `possiblyStale`→`stale` 4-state, iki dalgalı reaction scheduler + iterasyon limiti + creation stack, action = batch+untracked+write-policy, atom-level lazy GC.
- Provider: `updateShouldNotify=false` + custom InheritedElement, aspect-based `didChangeDependencies`, selector temizliği microtask'te.
- flutter_hooks: key bazlı hook kimliği, disposer döndürme sözleşmesi, element lifecycle.

## Üç tur Orca/Gemini tartışmasında varılan kararlar ( değiştirilmek üzere)
1. Hiyerarşik `NovaScope` + context'siz `NovaRef`.
2. Tek kural: `ref.watch(node)` her yerde; `LayoutBuilder` içinde lexical capture. İki zihinsel model reddedildi.
3. Phase-aware scheduler: idle/transient → microtask; build/layout (persistentCallbacks) → postFrameCallback; TickerMode pause; try/finally queue temizliği.
4. AsyncValue sealed 4 tip (Idle/Loading(previous)/Data(value,at)/Error(error,st,previous)); StackTrace ve updatedAt `==` dışında.
5. watchAll: bileşen record'unu koru + declaration-order error aggregate (saf fail-fast reddedildi); N=2..9 record overload'ları (FutureRecord2..9 deseni).
6. İptal: generation counter her zaman + opsiyonel CancelSignal adapter; evrensel adaptör imkânsız; "yalnızca abort destekleyen idempotent fetch güvenli".
7. Persistence: `Codec<T,S>` + `PersistKey` record + DAG sınırı, reflection/codegen yok.
8. MVP: v1.0 `nova_core` + `nova` + interop/migration guide; codemod, lint, devtools, persist v1.1.
9. Riskler: P0 scheduler/frame timing, P1 scope bellek sızıntısı, P2 codemod kapsamı.
10. "En performanslı" iddiası ölçülmeden verilmeyecek; benchmark seti: diamond dependency, 10k node heap/GC, rebuild frame timing, cycle deadlock, action thrashing.

Kurallar: YANLIŞ/Tahmin yazma. Doğrulayamadığını "DOĞRULANAMADI" işaretle. Kod yazma, dosya değiştirme, araç kurma. GetX'ten bahsetme. Türkçe, yapılandırılmış çıktı.
