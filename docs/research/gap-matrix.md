# Eksik matrisi: rakipler bugün ne yapıyor? (01.12.2026)

> Bu dosya iki bağımsız denetimden geçti (01.12.2026): 336 iddianın 8'i yanlış, 25'i kısmen doğru çıktı ve düzeltildi. Ayrıntı: [2026-12-01-dogrulama.md](2026-12-01-dogrulama.md).

Bu dosya özet. Her hücrenin kanıtı (`paket@sürüm:dosya:satır`, issue numarası, tepki sayısı) ayrıntılı raporlarda:

- [gap/riverpod.md](gap/riverpod.md): riverpod, flutter_riverpod, hooks_riverpod 3.5.0; riverpod_lint 3.2.0; riverpod_annotation 4.0.8; riverpod_generator 4.0.10
- [gap/bloc.md](gap/bloc.md): bloc 9.2.2, flutter_bloc 9.1.2, bloc_concurrency 0.3.1, hydrated_bloc 11.0.1, replay_bloc 0.3.0, bloc_test 10.0.1, bloc_lint 0.4.4
- [gap/provider-signals-mobx-flutter.md](gap/provider-signals-mobx-flutter.md): provider 6.1.5+1, signals 7.1.0, mobx 2.7.0, flutter_mobx 2.4.0, flutter_hooks 0.21.4, Flutter 3.50.0 SDK primitive'leri

Yöntem: pub.dev tarball'ları indirildi ve okundu (hiçbiri çalıştırılmadı), GitHub API, resmi dokümanlar. Raporlardaki `scratchpad/src/...` yolları geçici çalışma klasörüdür ve artık mevcut değil.

Gösterim: ✅ yerleşik · 🟡 kısmi, experimental veya ek paket gerekir · ❌ yok

## Özet matris

| Alan | riverpod | bloc | provider | signals | mobx | Bizim hedef |
|---|---|---|---|---|---|---|
| Uygulama arka plan/geri dönüş | 🟡 yalnızca görünmeyen widget'ta duraklatma (TickerMode) | ❌ | ❌ | 🟡 tek global sinyal, hatalı kurulum | ❌ | Node başına yaşam döngüsü politikası ([ADR-0012](../adr/0012-uygulama-yasam-dongusu-cekirdekte.md)) |
| Process death / restoration | ❌ bakıcı reddetti (#1313) | ❌ hydrated_bloc disk kalıcılığı, restoration değil (#2087) | ❌ (#564, 2020'den beri açık) | ❌ | ❌ | `RestorationBucket` entegrasyonu |
| Gerçek iptal | 🟡 `ref.onDispose` ile elle | 🟡 `restartable` sonraki `emit`'leri yok sayar; bekleyen Future/I/O devam eder. Handler `emit.isDone`'u yoklayarak işbirlikçi durabilir, ama I/O'yu kesecek bir geri çağrı yok (bloc 9.2 `emitter.dart`; #3069, 73 tepki, açık) | ❌ | ❌ pending future dispose'ta hata (#507) | ❌ | Generation + `CancelSignal` ([ADR-0010](../adr/0010-iptal-modeli.md)) |
| Mutation concurrency | ❌ "mutations do not restrict concurrent calls" (`mutations.dart:282`) | 🟡 bloc_concurrency (yalnızca Bloc, Cubit'te yok) | ❌ | ❌ | ❌ | drop / restart / queue / debounce |
| staleTime / cacheTime | ❌ (#1664, 31 tepki, açık) | ❌ | ❌ | 🟡 keyed cache, stale time yok | ❌ | `query.dart` |
| Dönüşte / bağlantıda tazeleme | ❌ (#1038, 2021'den beri) | ❌ | ❌ | ❌ | ❌ | `query.dart` + yaşam döngüsü |
| Retry / backoff | ✅ otomatik, üstel | ❌ | ❌ | ❌ | ❌ | Eşleşmeli (riverpod seviyesi) |
| Sayfalama / sonsuz liste | ❌ resmi örnekte dispose hatası (#3602) | ❌ yalnızca tutorial | ❌ | ❌ | ❌ | `collection.dart` |
| Persistence / offline | 🟡 experimental | ✅ hydrated_bloc (migrasyon yok #4639, senkron JSON jank #2639) | ❌ | 🟡 `PersistedSignal`, sürümleme yok | ❌ (#804) | `persist.dart`, şema sürümü + async codec |
| DevTools | 🟡 provider listesi ve bağımlılıklar; hiyerarşi yok (#1039, 66 tepki), mutation olayları yok | ❌ resmi uzantı yok (#2748, #3162) | 🟡 web'de bozuk (#905) | 🟡 bozuk raporlar (#504), varsayılan değer loglama (#512) | ❌ (#215, 2019'dan beri) | Canlı graf + nedensellik zaman çizelgesi ([ADR-0015](../adr/0015-gozlemci-api-cekirdekle-birlikte.md)) |
| Türetilmiş durum | ✅ | ❌ resmi doküman bloc'un bloc dinlemesini önermiyor | 🟡 ProxyProvider | ✅ | ✅ | ✅ glitch'siz ([INV-01](../INVARIANTS.md)) |
| Scheduler sağlamlığı | ❌ `_performRefresh`'te try/finally yok; tek bir exception tüm `ref.listen`'leri durdurur (#4808, açık). **3.5.0'da kendi ölçümümüzle doğrulandı:** yalnızca debug derlemede (`kDebugMode`), assert'ten bağımsız. Süreç %100 CPU'da sonsuz microtask döngüsüne giriyor. Release (AOT) derleme etkilenmiyor. Ayrıca release derlemede çalışma anında oluşan bir döngü tespit edilmiyor: yanlış değer, ardından stack overflow ([RESULTS.md](../../packages/orvo/benchmark/RESULTS.md)) | DOĞRULANAMADI | DOĞRULANAMADI | DOĞRULANAMADI (preact her effect hatasını yakalayıp devam ediyor) | ✅ | try/finally ([INV-12](../INVARIANTS.md)) |
| Test: sahte zaman | DOĞRULANAMADI | ❌ (`blocTest` gerçek zamanlı bekliyor, PR #3796 2023'ten beri açık) | — | — | — | Sahte saat + yaşam döngüsü simülasyonu |
| Olay kaydı / undo | 🟡 DevTools'ta isteğe bağlı frame geçmişi (`debugTrackProviderHistory`), uygulama düzeyinde undo yok | ✅ Transition log, replay_bloc undo/redo | ❌ | 🟡 `ChangeStackSignal` ile undo/redo (`change_stack.dart:46`) | 🟡 spy | Eşleşmeli: gözlemci + zaman çizelgesi |
| Codegen gereksinimi | Opsiyonel (generator) | Yok (freezed yaygın, oranı DOĞRULANAMADI) | Yok | Yok | Pratikte gerekli (#753) | Yok ([ADR-0003](../adr/0003-codegen-yok.md)) |
| Context'siz erişim | ✅ | ❌ dialog/route için `BlocProvider.value` | ❌ (#862) | ✅ | ✅ | ✅ ([ADR-0005](../adr/0005-hiyerarsik-scope-ve-ref.md)) |
| pub.dev / Wasm | riverpod 160 + wasm; **flutter_riverpod 140 (statik analiz), web yok** | 160; runtime paketleri wasm-ready (bloc_lint değil) | 150, wasm-ready | signals 160; signals_flutter ve signals_core 150 | 160, wasm-ready | 160 + wasm-ready |

## Hiçbir rakibin yapmadığı alanlar

Bunlar en güçlü farklılaştırıcı adayları:

1. **Process death / state restoration.** Beş paketin hiçbiri desteklemiyor. Riverpod'un bakıcısı açıkça reddetmiş (#1313).
2. **Yaşam döngüsüne duyarlı async.** Arka planda işi duraklatıp dönüşte stale veriyi tazeleyen bir paket yok. Flutter arka planda frame üretmeyi durdurur (`scheduler/binding.dart:416-429`); timer'ları ve future'ları durdurmaz, ama işletim sistemi ve tarayıcı süreci askıya alabilir veya timer'ları kısabilir ([PLATFORMS.md §5](../PLATFORMS.md)). Arka planda zamanlanmış işe güvenilmez.
3. **Mutation concurrency politikaları ve gerçek iptal birlikte.** bloc politikaları sunuyor ama iptal etmiyor. riverpod ikisini de yapmıyor.
4. **Query semantiği (staleTime, SWR, dedupe, dönüşte tazeleme).** Yalnızca riverpod'da retry var.
5. **Sayfalama primitive'i.** Hiçbirinde yok.
6. **Nedensellik gösteren DevTools.** Hiçbiri "bu rebuild'i hangi değişiklik tetikledi" sorusunu cevaplamıyor.

## Eşleşmemiz gereken güçlü yanlar

- riverpod: otomatik retry/backoff, TickerMode ile görünmeyen widget'ta duraklatma, olgun DI/override modeli
- bloc: her değişiklik için Transition kaydı (event, eski durum, yeni durum), undo/redo, olgun `blocTest`, lint + language server
- signals: yenileme sırasında eski veriyi koruyan async model, keyed cache
- Herkes: Wasm-ready. Bu bir farklılaştırıcı değil, asgari şart.

## Tasarıma doğrudan etkileyen bulgular

1. **Test kiti `flutter_test`'e normal bağımlılık olamaz.** flutter_riverpod'un web uyumsuz sayılmasının sebebi bu (140/160 puanının sebebi ise statik analiz, 30/50): `flutter_test` normal bağımlılık (`pubspec.yaml:27`) ve `lib/src/core.dart:4`'te import ediliyor, bu da `dart:io`'yu çekiyor. Bizim `testing.dart` `flutter_test` import etmemeli. Widget test yardımcıları gerekiyorsa ayrı bir yolda ve ayrı bir kararla gelmeli.
2. **Flutter 3.50'de `ChangeNotifier`, `ValueNotifier` ve `Listenable` saf Dart `package:listen` 1.0.1 paketine taşındı.** `foundation.dart:14` bunları oradan export ediyor (yerel SDK'da doğrulandı). Flutter'sız çekirdeğimiz ([ADR-0004](../adr/0004-core-flutterdan-bagimsiz.md)) `Listenable` uyumluluğunu Flutter'a bağlanmadan sunabilir.
3. **`AppLifecycleListener` kendi constructor'ında observer olarak kaydoluyor.** signals bunu bir kez daha elle eklediği için çift kayıt oluyor. Kendi entegrasyonumuzda bu hata için bir regresyon testi olmalı.
4. **`RestorationMixin` bir widget `State`'ine bağlı, ama `RestorationManager.rootBucket` ve `RestorationBucket` widget'sız da kullanılabiliyor.** Değerler StandardMessageCodec ile serileştirilebilir olmalı. Restoration yalnızca Android ve iOS'ta çalışıyor; Android'de önerilen üst sınır 50 KB ([PLATFORMS.md §2](../PLATFORMS.md)).
5. **Riverpod scheduler'ındaki try/finally eksikliği** [INV-12](../INVARIANTS.md)'nin neden var olduğunun somut örneği. Benzer bir senaryo regresyon testine dönüşmeli.

## Doğrulanamayanlar

- Riverpod resmi DevTools uzantısında graf görünümü veya Timeline entegrasyonu olup olmadığı
- flutter_riverpod'un web/Wasm'da gerçekte derlenip çalışıp çalışmadığı
- Riverpod retry ve keepAlive timer'larının `fake_async` ile kontrol edilip edilemediği
- provider ve signals DevTools uzantılarının gerçekte ne gösterdiği, signals #504'ün 3.50'de sürüp sürmediği
- hydrated_bloc'un web'de kullandığı depolama
