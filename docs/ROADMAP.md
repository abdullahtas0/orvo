# Yol haritası

Takvim yok. Her faz, çıkış kriterleri karşılandığında biter. Kriterler ölçülebilir olmalı. "Hazır gibi" bir kriter değildir.

## Faz 0: Temel (0.1.x)

Amaç: üzerine her şeyin kurulacağı çekirdeği doğru ve ölçülmüş hâle getirmek. Bu fazda kullanıcıya yönelik API yalnızca test için var.

İçerik:
- Reaktif graf: node, türetilmiş node, dinamik bağımlılık, glitch'siz yayılım
- Phase-aware scheduler ([ADR-0007](adr/0007-phase-aware-scheduler.md))
- Yaşam döngüsü kancaları ([ADR-0012](adr/0012-uygulama-yasam-dongusu-cekirdekte.md))
- Gözlemci API'si ([ADR-0015](adr/0015-gozlemci-api-cekirdekle-birlikte.md))
- Platform katmanı: yaşam döngüsü normalizasyonu, `Offloader` ([ADR-0016](adr/0016-offload-native-ve-web.md), [ADR-0017](adr/0017-platform-sozlesmesi.md))
- Benchmark seti ve değişmez testleri

Çıkış kriterleri:
- [x] [INVARIANTS.md](INVARIANTS.md) içindeki her kural için en az bir property-based test ve bir senaryo testi var, hepsi yeşil. *(02.12.2026: kapsama tablosu [TESTING.md](TESTING.md)'de. INV-40..42 yapısal, INV-43 süreç kuralı. Bu kurallar için property testi anlamlı değil; architecture testi ve CI matrisi tarafından korunuyorlar.)*
- [x] 5 benchmark (diamond, 10k node heap/GC, rebuild frame timing, cycle, action thrashing) CI'da tekrarlanabilir koşuyor. *(02.12.2026: `benchmarks (timing, memory, frames)` işi her PR'da koşuyor.
  - Diamond, zincir, yazma fırtınası ve 10k oluşturma için AOT karşılaştırma; tepe bellek; Linux'ta profile modda kare süresi. Döngü ve #4808 için davranış tablosu ayrı işte.
  - Sonuçlar iş özetine yazılıyor ve artifact olarak saklanıyor.
  - Runner'lar gürültülü olduğu için mutlak sayılar kapıda kullanılmıyor. Kapı, aynı runner'da aynı anda ölçülen preact_signals'a oran: zaman en fazla 1.6×, bellek en fazla 2×. Yerelde oranlar zamanda yaklaşık 1.0–1.2, bellekte 1.2. Betik `packages/orvo_benchmarks/tool/ci_bench.dart`.)*
- [x] Aynı benchmark'lar riverpod ve signals ile de yazılmış, sonuçlar `benchmark/RESULTS.md`'de yayınlanmış (mevcut iş yükleri için)
- [x] `lib/src/core/` Flutter import etmiyor ve bu CI'da kontrol ediliyor
- [x] CI matrisi kurulu: VM, Chrome (JS), Chrome (Wasm) testleri ve Wasm derlemesi her PR'da koşuyor ([PLATFORMS.md §7](PLATFORMS.md))
- [x] Yaşam döngüsü normalizasyonu Android, iOS, web, macOS, Windows ve Linux olay sıralarıyla test ediliyor
- [x] `Offloader` arayüzü native (isolate) ve web (ana thread) uygulamalarıyla çalışıyor ([ADR-0016](adr/0016-offload-native-ve-web.md))

### Faz 0 iş paketleri

Sıra bağımlılığa göre. Her paket kendi PR'ı ve testleriyle biter. Bir paket bitmeden sonrakine geçilmez.

| # | Paket | İçerik | Bitti sayılır |
|---|---|---|---|
| F0.1 ✅ | Repo iskeleti | Pub workspace, `packages/orvo` (Flutter paketi), sıkı `analysis_options`, mimari koruma testi (`core/` Flutter import etmez), CI iş akışı (biçim, analiz, alt sınır bağımlılık analizi, VM / Chrome JS / Chrome Wasm testleri, Wasm derlemesi) | CI ilk PR'da yeşil |
| F0.2 ✅ | Test altyapısı | Tohumlu (seeded) rastgele graf üreticisi, property-based test yardımcıları, `INV-xx` etiketleme kuralı | Rastgele graf üreticisi kendi testleriyle doğrulanmış; testler VM, DDC, dart2js ve dart2wasm'da geçiyor; E2E altyapısı (6 platform + web) kurulu |
| F0.3 ✅ | Reaktif graf | Kaynak node, türetilmiş node, dinamik bağımlılık, sürüm tabanlı glitch'siz yayılım, batch, döngü tespiti, dispose | INV-01..05, INV-20, INV-21 yeşil (ADR-0018); property testleri VM'de 5000 tohumla, CI'da 4 derleyicide geçiyor |
| F0.4 ✅ | Scheduler | `core/` içinde soyut scheduler; `flutter/` içinde phase-aware uygulama (microtask / postFrame / TickerMode); try/finally | INV-10..13 yeşil; riverpod #4808 senaryosu regresyon testi (ADR-0007) |
| F0.5 ✅ | Gözlemci API'si | Olay modeli (oluşturma, hesaplama, değişiklik, dispose, hata, yaşam döngüsü), nedensellik bilgisi, PII filtresi | INV-50, INV-51 yeşil; gözlemcisiz maliyet ölçülmüş: gürültü içinde (benchmark/RESULTS.md) |
| F0.6 ✅ | Platform katmanı | Yaşam döngüsü normalizasyonu (görünür/gizli, odakta/odak dışı, askıya alındı), web açılış düzeltmesi, `Offloader` (native/web), `lib/src/platform/` | INV-23, INV-24 yeşil; 6 platformun olay sırası simülasyonla test edilmiş; örnek uygulama E2E'si orvo'yu 7 hedefte kullanıyor |
| F0.7 ✅ | Benchmark | 5 benchmark; aynıları riverpod ve signals ile; `benchmark/RESULTS.md` | Kısmen: diamond, zincir, 10k oluşturma süresi, yazma fırtınası ve davranış tablosu (döngü, #4808 dahil) üç kütüphaneyle ölçüldü (packages/orvo/benchmark/RESULTS.md). Bellek (10k+10k node, tepe RSS) de ölçüldü: orvo ~485 B/node, signals ~310, riverpod ~3750. Rebuild kare süresi de 0.x P2'de ölçüldü |

### Faz 0 sonrası iş: F0.8 performans ✅

F0.7 ölçümüne göre orvo, senkron yazma+okumada riverpod'dan 7–14× hızlı, preact_signals'tan ise yaklaşık 1,8× yavaştı.

- **Kriter:** diamond ve zincir iş yüklerinde preact_signals'a göre ≤1,2× süre, node başına bellek ≤1,2×, bütün değişmez ve property testleri yeşil kalarak.
- **Sonuç (02.12.2026, üçüncü tur):** karşılandı.
  - Diamond ~0,98–1,0×, zincir ~0,95×: signals'la başa baş ya da daha hızlı. Riverpod'dan 23–27× hızlı.
  - Bellek ~1,2× (~370 B/node, signals ~310): sınırda.
  - Signals'tan hâlâ yavaş kalanlar: node oluşturma ~1,4×, effect yolu ~1,16×, 100 dinleyicili senkron yazma fırtınası 1,3×'e kadar.
  - Ayrıntı ve her değişikliğin ölçümü: [RESULTS.md](../packages/orvo/benchmark/RESULTS.md).
- **Yöntem:** AOT ikilisi DWARF bilgisiyle derlenip macOS `sample` ile örnekleniyor, adresler `native_stack_traces` ile satıra çevriliyor (`packages/orvo_benchmarks/tool/aot_profile.sh`). JIT profilleri AOT davranışını tahmin etmediği için yerine bu kullanılıyor.
- **En büyük kazanç:** liste alanlarının hiçbir zaman `const []` tutmaması. İki liste sınıfı aynı çağrı noktasına ulaştığında AOT indekslemeyi inline edemiyordu; bu, eski bir okumanın %24'üydü.

## Faz 0.x: Dogfood

Amaç: API'yi gerçek bir uygulamada sınamak.

İçerik:
- Kök scope ve context'siz ref ([ADR-0005](adr/0005-hiyerarsik-scope-ve-ref.md))
- Flutter binding ve `ref.watch` ([ADR-0006](adr/0006-tek-okuma-kurali.md))
- `AsyncValue` ([ADR-0008](adr/0008-asyncvalue-sealed-4-durum.md)), `watchAll` ([ADR-0009](adr/0009-watchall-semantigi.md))
- Concurrency politikalı `Action` ve iptal ([ADR-0010](adr/0010-iptal-modeli.md))
- Uygulama yaşam döngüsü farkındalığı: arka planda duraklatma, dönüşte tazeleme
- `testing.dart` (bağımlılıksız; `flutter_test` import etmez, ayrı test paketi yok): override, sahte saat, scheduler pump, yaşam döngüsü simülasyonu

### Faz 0.x iş paketleri

| # | Paket | İçerik | Bitti sayılır |
|---|---|---|---|
| P1 ✅ | Container ve tanımlar | Saf Dart: `state` / `derived` tanımları, `Ref` (`watch`, `read`, `set`), `OrvoContainer` (graf + yaşam döngüsü + scheduler), test ve scope için override; widget'lar için çekirdekte izleyici (build sırasında okunanları izler, değişince haber verir) | Tanımlar bir container'da tembel oluşuyor, override'lar çalışıyor, property testleri public API üzerinden de geçiyor |
| P2 ✅ | Flutter binding | `OrvoScope`, `OrvoBuilder` / `OrvoWidget` ile `ref.watch`; değişince yalnızca ilgili element yeniden çizilir; TickerMode kapalıyken bildirim duraklar; kare süresi benchmark'ı (F0.7'den) | Widget testleri ve rebuild sayısı testleri ✅ (mutasyonlarla doğrulandı). Rebuild kare süresi profile modda üç kütüphaneyle ölçüldü: anlamlı fark yok (RESULTS.md) |
| P3 ✅ | AsyncValue | Sealed `AsyncValue` (ADR-0008), async türetilmiş node, generation sayacı ve `CancelSignal` (ADR-0010), önceki veriyi koruma (INV-30) | INV-22, INV-30, INV-31 testleri; yarış durumu senaryoları |
| P4 ✅ | Action | Concurrency politikaları: drop, restart, queue, debounce (ADR-0010) | Her politika için senaryo testi; bloc'un `restartable` sınırlamasıyla karşılaştırma |
| P5 ✅ | Test kiti | `testing.dart`: bağımlılıksız; container, override, sahte saat, scheduler pump, yaşam döngüsü simülasyonu | Kendi testleri; dart2js'te de çalışıyor |
| P6 ✅ | Dogfood | Örnek uygulama ve E2E testleri public API ile; liste, async ve action senaryoları | E2E testleri 7 hedefte yeşil |

Çıkış kriterleri:
- [x] Gerçek bir uygulamada en az bir modül bu paketle çalışıyor *(02.12.2026: proje sahibinin kararıyla gerçek uygulama repodaki `apps/orvo_news`. Bu uygulama canlı Hacker News API'sine bağlanıyor ve bütünüyle orvo ile yazılı. Sahte ve canlı API ile E2E testleri macOS, iOS simülatörü, Android emülatörü ve Chrome'da geçiyor; CI'da Linux, Windows, Firefox ve Safari'de de koşuyor. Bulgular ve kararlar [dogfood.md](dogfood.md)'de.)*
- [x] Dogfood sırasında bulunan her API sorunu ya bir ADR ile çözülmüş ya da bilinçli olarak 1.1'e ertelenmiş *(02.12.2026: D1, D2 (ADR-0020), D3 ve D4 (ADR-0021), D7 ve D8 çözüldü; D5 ve D6 bilinçli olarak değiştirilmedi)*
- [x] Örnek uygulama (`example/`) liste, async, action ve arka plana alma senaryolarını kapsıyor (not uygulaması, yalnızca public API)

## 1.0: Lansman

Amaç: bir state management paketi olarak yayınlamak.

İçerik:
- Faz 0 ve 0.x'in tamamı, API dondurulmuş ✅ *(02.12.2026: [ADR-0022](adr/0022-1.0-api-dondurma.md); public yüzey listelendi, iç tipler gizlendi, iç içe scope 1.x'e açık bırakılacak şekilde reddediliyor)*
- DevTools uzantısı: canlı bağımlılık grafı, node değerleri, olay zaman çizelgesi ✅ *(02.12.2026: `extension/devtools`, kaynak `packages/orvo_devtools_extension`. Gerçek DevTools'ta macOS örnek uygulamasıyla elle doğrulandı; protokol gerçek VM service üzerinden test ediliyor. Async yüklemelerin `await` sonrasında yazdığı sonuçlar da yüklemeyi başlatan değişikliğe bağlanıyor.)*
- README (ilk 10 dakika), dartdoc, hata kodu sayfaları, agent skill dosyaları, `llms.txt`
- provider/riverpod/bloc'tan geçiş rehberi ve `orvo-migrate` skill'i

Çıkış kriterleri:
- [ ] pub.dev'de 160/160 ve `is:wasm-ready` (`pana` CI'da). *01.12.2026: yerelde pana 0.23.19 ile 160/160 ve WASM-ready; CI işi eklendi. Yayın sonrası pub.dev'de doğrulanacak.*
- [ ] Release entegrasyon testleri Android, iOS, macOS, Windows, Linux ve Chrome/Safari/Firefox'ta yeşil (Safari ve Firefox'ta Wasm derlemesi varsayılan olarak JS'e düşer; iki yol da test edilir) *(02.12.2026: iOS fiziksel cihaz dışında hepsi CI'da yeşil, iki uygulama için. Native hedeflerde profile (AOT, assert'siz) kullanılıyor, çünkü Flutter Driver native hedeflerde release çalıştırmıyor. Web'de release, Chrome'da da release Wasm koşuyor. Firefox ve Safari'de Wasm derlemesi JS yedeğine düşüyor; yedeğin derlemede olduğu denetleniyor ([PLATFORMS.md §7](PLATFORMS.md)). **Açık kalan:** iOS release, fiziksel cihaz ve imza için Apple geliştirici hesabı istiyor. Proje sahibinin hesabı şu an süresi dolmuş durumda.)*
- [x] Public API'nin %100'ü belgeli; README ve skill dosyalarındaki her kod bloğu CI'da derleniyor *(`public_member_api_docs` lint'i CI'da sıfır uyarıyla geçiyor; `dart doc` 0 uyarı; kod blokları `test/docs_snippets_test.dart` ile derleniyor)*
- [x] Her `OV0xx` hata kodunun bir doküman sayfası var *([errors.md](errors.md); kodda geçen her kodun orada bir başlığı olduğunu ve kullanılmayan başlık kalmadığını `test/docs_snippets_test.dart` denetliyor)*
- [x] VISION'daki her "daha iyi" iddiası bir benchmark ya da senaryo testine bağlı *(02.12.2026: [VISION](VISION.md) tablosunun her satırında doğrulama var. Sadelik, aynı özelliğin üç kütüphanede aynı davranış testiyle yazılıp ölçülmesine bağlandı ([RESULTS.md](../packages/orvo/benchmark/RESULTS.md), "Simplicity"). Öğrenme süresi ölçülemediği için iddia listesinden çıkarıldı.)*

## 1.x: Platform genişlemesi

Ayrıntılı sürüm planı (gerekçe, kapsam, ADR'ler, değişmezler, karşılaştırmalar, benchmark satırları, çıkış kriterleri, riskler): [plan-1x.md](plan-1x.md). Önce 1.0.1 yaması geliyor: anahtarlı node'ları doğrusal sürede bırakma, `main`'de hazır.

Her modül opsiyonel bir import yolunda gelir. Her biri için rakip paketle karşılaştırmalı bir senaryo testi çıkış kriteridir.

| Sürüm adayı | Modül | Kapsam |
|---|---|---|
| 1.1 | `orvo_lint` | 2–3 kritik kural (ör. callback içinde `watch`), analyzer plugin |
| 1.1 | `query.dart` | staleTime/cacheTime, stale-while-revalidate, istek birleştirme, dönüşte ve bağlantı gelince tazeleme, retry/backoff, polling, invalidation ([ADR-0023](adr/0023-query.md); uygulandı 02.12.2026, decode offload ertelendi) |
| 1.2 | `collection.dart` | Sayfalama, sonsuz liste, optimistic update |
| 1.2 | `persist.dart` | `Codec` + `PersistKey` ([ADR-0011](adr/0011-persistence-codec.md)), offline kuyruk |
| 1.3 | Restoration | Android ve iOS'ta process death sonrası durum geri yükleme (`RestorationBucket`). Web ve masaüstünde Flutter desteklemiyor; orada persist devrede |

Sıra kuralı: persist, query cache'in üzerine oturduğu için query'den önce gelemez.

## 2.x: Kanıtlanmış ihtiyaçlar

Yalnızca issue/talep kanıtı varsa:
- Saf Dart çekirdek paketi (`lib/src/core/` olduğu gibi ayrılır)
- Formlar, router entegrasyonu
- Kırıcı API düzeltmeleri

## Kapsam dışı (şimdilik)

- **Codemod:** riverpod/bloc'tan güvenilir AST dönüşümü başlı başına bir ürün. Yerine ajan destekli geçiş skill'i var. Talep kanıtlanırsa yeniden değerlendirilir.
- **Ayrı isolate modülü:** onun yerine query, persist ve collection'da isteğe bağlı offload var ([ADR-0016](adr/0016-offload-native-ve-web.md)). Web Worker desteği 2.x'te, talep varsa.
- **Rakiplere runtime köprüleri:** [ADR-0014](adr/0014-interop-yalnizca-dokuman.md).
