# ADR-0024: Çekirdek v2: okunan her türetilmiş node bağlı kalır, canlılık ayrı sayılır
- Durum: Kabul (uygulandı 02.12.2026)
- Tarih: 2026-12-02
- Kod: `packages/orvo/lib/src/core/graph.dart`
- Değiştirdiği: [ADR-0018](0018-reaktif-graf-algoritmasi.md) karar 3

## Bağlam

**Ölçüm.** Bağımsız Dart reaktivite benchmark'ı (`medz/dart-reactivity-benchmark`, MIT; `packages/orvo_benchmarks/reactivity_suite`), 35 test, AOT, M1, 02.12.2026, toplam süre:

| Kütüphane | Toplam |
|---|---|
| alien_signals 2.5.0 | 2.4 s |
| orvo (çekirdek graf) | 6.7 s |
| preact_signals 7.0.0 | 9.6 s |
| orvo (public API) | 11.3 s |

**Farkın kaynağı.**
- Farkın yaklaşık dörtte üçü iki "dinamik" testten geliyor:
  - 1000x12: orvo 2.19 s, alien_signals 0.19 s.
  - 1000x5: orvo 1.55 s, alien_signals 0.33 s.
- Bu testlerde graf gözlemcisizdir. Hesaplanan değerler effect'siz, doğrudan okunur.

**Neden yavaşız.** ADR-0018 karar 3'e göre gözlemcisi olmayan türetilmiş node hiçbir şeye abone değildir. Okunduğunda grafın global sürümüyle doğrulanır.
- Bu yüzden herhangi bir yerdeki tek bir yazma, sonraki okumada bütün bağımlılık zincirinin yeniden doğrulanmasını gerektirir. 12.000 node'luk grafta her yazmada bütün graf dolaşılıyor.
- alien_signals (Vue 3.6'nın algoritması) ise okunan her hesaplanmış değeri bağımlılıklarına bağlı tutar. Bir yazma yalnızca etkilenen kısmı işaretler. Bu testte bu yaklaşık 250 node, orvo'da 12.000.

Kullanıcı tarafı da aynı yoldan geçiyor: bir container'da `ref.read(derived)` ile okunan, widget'ı olmayan her türetilmiş değer bu yavaş yoldadır.

ADR-0018 karar 3'ün gerekçesi çöp toplamaydı (INV-21): kaynak, gözlemcisiz node'a referans tutmasın. 1.0'da bu gerekçe zayıfladı:
- Public API'de node'ların ömrünü container belirliyor. Global tanımların node'ları container ile yaşıyor.
- Anahtarlı node'lar (`family`) container'ın bırakma mantığıyla açıkça `dispose` ediliyor.
- Çekirdek graf `@internal` (ADR-0022). Doğrudan kullanan yalnızca container.

## Karar

1. **Bir kez hesaplanan her türetilmiş node bağımlılıklarına bağlanır.** Gözlemcisi olsun olmasın, bağımlılıklarının bağımlılar listesinde yer alır.
   - Yazma, işaretini yalnızca etkilenen node'lara iter.
   - Temiz bir node'un okunması tek bir durum kontrolü. Global sürüm ile doğrulama kalkar.
2. **"Canlı" ayrı sayılır.** Bir node'un canlı gözlemcisi şunlardır:
   - effect'ler, watcher'lar;
   - kendisi canlı olan türetilmiş node'lar.

   `observerCount`, `onObserved` ve `onUnobserved` canlılığı yansıtır. Bağlı ama canlı olmayan bir bağımlı sayılmaz.
   - Böylece query'nin "izleniyor mu" sorusu (ADR-0023), anahtarlı node bırakma (INV-34) ve yaşam döngüsü kancaları bugünkü anlamlarını korur.
   - Canlılık değişimi zincir boyunca sayaçlarla yayılır. Abonelik yeniden kurulmaz.
3. **Bağımlılık değişimi ayırma yapmaz.** Bir hesaplama farklı bağımlılıklar okursa eski ve yeni liste, node'lardaki bir dönem işaretiyle karşılaştırılır. Bugünkü iki kimlik kümesi kalkar.
4. **`dispose` bağlantıyı koparır.** Dispose edilen node:
   - bağımlılıklarından çıkar;
   - bağımlılarını kirli işaretler. Bağımlılar bir sonraki okumada yeniden hesaplanır, container'da tanımı yeniden çözerler.
5. **Ölçüm kapısı.** Değişiklik ancak bağımsız benchmark'ta ölçülerek kabul edilir. Hedef: orvo'nun hem çekirdek hem public API ile toplamda alien_signals'tan hızlı olması. Ulaşılamayan testler RESULTS'ta adıyla yazılır.
6. **Profilin gösterdiği sabit maliyetler** (aynı ölçüm kapısıyla):
   - **Mixin çağrıları:** `_Computation` üç sınıfa uygulanan bir mixin. Onun tipi üzerinden yapılan çağrılar (işaretleme, bağımlılık kaydı, flush) inline edilemiyordu. Tip testi ve doğrudan çağrıya çevrildi.
   - **İşaretleme:** bir listenin son gözlemcisinde döngüyle iner, yalnızca dallanma noktasında kendini çağırır.
   - **Bağımlılık kaydı:** sık durum (aynı node, aynı sıra) inline edilir.
   - **Effect çalışması:** gözlemcisiz effect tek bir try/finally ile çalışır.
7. **Public API yolu.**
   - Her tanım, son çözüldüğü container'daki node'unu hatırlar. Okuma tek karşılaştırmadır, ıska durumunda sözlüğe düşer.
   - Okuma `Node<T>`'ye değil değere cast eder.
   - Container'ın node başına tuttuğu bilgi haritalarda değil node'un `owner` alanında durur.
   - Aynı geçişte bırakılan anahtarların cache süresi tek bir zamanlayıcıyla sayılır.
   - `listen` bir bağlı listede tutulur.
   - `Family.call`, yakın zamanda kullanılan anahtarlar için (aile başına 1024'e kadar) daha önce kurduğu tanımı döndürür.

## Sonuç (ölçüm, 02.12.2026, M1, AOT)
Bağımsız benchmark, 8 kütüphane, 3 turun medyanı, toplam süre:

| Kütüphane | Önce | Sonra |
|---|---|---|
| alien_signals 2.5.0 | 2.39 s | 2.43 s |
| orvo (çekirdek) | 6.78 s (4.) | **2.89 s (2.)** |
| state_beacon | 2.99 s | 3.12 s |
| solidart | 3.67 s | 3.78 s |
| orvo (public API) | 11.67 s (8.) | **4.48 s (5.)** |
| mobx, signals_core, preact_signals | 7.9–9.0 s | 8.1–9.4 s |

**Hedefe ulaşılamadı.** alien_signals toplamda hâlâ önde: çekirdekte 1.19×, public API'de 1.85×. Gerideki testler RESULTS round 6'da adıyla yazılı. Kalan farkı kapatmanın yolu çekirdeği alien_signals'ın veri yapısıyla (bağlı liste, bayraklar) yeniden yazmak; bu 1.2'nin işi.

**Kendi benchmark'larımız** (compare.dart, alien_signals dahil):

| Workload | Değişim | alien_signals |
|---|---|---|
| Elmas | 57 → 50 ms | 66 ms, orvo önde |
| 1000'lik zincir | 105 → 135 ms (gerileme) | 88 ms |
| Node oluşturma | 1.36 → 1.57 ms (gerileme) | |
| Node başına bellek | 366 → 487 bayt (gerileme) | 261 bayt |

- **Gerilemelerin sebebi:** bağlı kalmanın maliyeti:
  - zincirde her yazma hem işaretleme hem doğrulama yapıyor;
  - her bağlı node bir gözlemci listesi taşıyor.
- **Neden kabul edildi:** bağımsız benchmark'taki 2.3 katlık kazanç. Gerilemeler 1.2'deki yeniden yazımın hedefleri arasında.

## INV-21'e etkisi
- **Yeni anlam:** "Sızıntı yok" bir container için şu demek: bırakılan (`dispose` edilen) node'lar bağlantılarını koparır ve hiçbir şey tarafından tutulmaz.
- **Terk edilen node:** Çekirdek grafta, dispose edilmeden terk edilen bir türetilmiş node, kaynakları yaşadıkça bellekte kalır. Kaynaklarıyla birlikte terk edilirse çöp toplanır.
- **Kimi etkiler:** Bu, çekirdeği doğrudan kullanan kodu etkiler. O kod artık yalnızca container; testlerde dispose zorunlu olur.
- **INVARIANTS:** INV-21 bu anlamla güncellenir.

## Reddedilen seçenekler
- **Zayıf referanslı bağlantılar (`WeakReference`):** Her bağlantıda bir nesne ve her erişimde bir çözme maliyeti var. Ölçülecek kazancın büyük kısmını geri alıyor.
- **Global sürümü korumak, doğrulamayı ucuzlatmak:** Gözlemcisiz bir node hangi kaynağın değiştiğini bilemez. Doğrulama bütün zinciri dolaşmak zorunda kalır, bu da sorunun kendisi.
- **Çift liste (canlı ve pasif ayrı):** Her yazmada iki liste dolaşılır, her bağlantı iki kez tutulur. Tek liste ve canlılık sayacı daha az bellek kullanıyor.

## Doğrulama
- **Testler:** Bütün değişmez testleri ve property testleri (INV-01..05, INV-20, INV-21'in yeni anlamı, INV-34) geçmeli. Property testi canlılık sayımını bir kâhinle karşılaştırır.
- **Bağımsız benchmark:** `reactivity_suite`, çekirdek ve public API ile.
- **Kendi benchmark'larımız:** hot path'lerde gerileme yok (compare, keyed_async, query_bench).
