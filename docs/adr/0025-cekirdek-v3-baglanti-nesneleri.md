# ADR-0025: Çekirdek v3: bağımlılıklar liste yerine bağlantı nesneleriyle tutulur
- Durum: Kabul (uygulandı 03.12.2026)
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/src/core/graph.dart`
- Üzerine kurulduğu: [ADR-0024](0024-cekirdek-v2-hassas-isaretleme.md)

## Bağlam
ADR-0024 ile her türetilmiş node bağımlılıklarına bağlı kaldı. Bunun maliyeti kendi benchmark'larımızda ölçüldü (RESULTS round 6):
- node başına bellek 366 → 481 bayt;
- 1000'lik zincir 105 → 131 ms;
- node oluşturma 1.36 → 1.53 ms.

**Sebep veri yapısı.** Her hesaplama iki liste tutuyordu: bağımlılıkları ve onların sürümleri. Her node da bağımlılarının listesini tutuyordu.
- Bağımlılık değişince eski ve yeni liste karşılaştırılıyordu.
- Bir bağımlıdan çıkmak listede arama ve kaydırma demekti.
- Her listenin kendi ayırma ve büyüme maliyeti vardı.

**Rakip durumu.** 03.12.2026'da kullanıcı kararı: orvo'nun rakipleri riverpod, bloc, mobx ve provider. Önceki hedef alien_signals'ı geçmekti (plan-1x); bu hedef kaldırıldı. Bu değişiklik o hedef için başladı. Gerekçesi bellek ve zincir gerilemeleri olduğu için hedef değişikliğinden bağımsız olarak geçerli.

## Karar
1. **Her bağımlılık ilişkisi tek bir `_Link` nesnesidir.** Bir bağlantı:
   - bağımlılığı (`dep`), bağımlıyı (`sub`) ve okunduğu andaki sürümü taşır;
   - iki çift yönlü listede birden durur: bağımlının bağımlılık listesi (`prevDep`/`nextDep`) ve bağımlılığın bağımlı listesi (`prevSub`/`nextSub`).

   Sürüm listesi ve karşılaştırma için kullanılan dönem işareti kalkar. Bir bağımlıdan çıkmak sabit zamanlıdır.
2. **İzleme, kuyruk işaretçisiyle yapılır.** Hesaplama başlarken `_depsTail` sıfırlanır.
   - Okunan node, kuyruktan sonraki bağlantının node'uysa bağlantı yeniden kullanılır, yalnızca sürümü güncellenir. Sık durum (aynı node, aynı sıra) inline edilir.
   - Değilse önceki bağlantılarda aranır; yoksa yeni bağlantı kuyruğun arkasına eklenir.
   - Hesaplama bitince kuyruktan sonra kalan bağlantılar koparılır.
3. **Canlılık hesaplama bittikten sonra uygulanır.** Yeni bağlantılar hesaplama boyunca bir listede toplanır. Node canlıysa canlılıkları `_finishTracking`'de eklenir. Böylece `onObserved` kancası hiçbir zaman bir hesaplamanın içinde çalışmaz (ADR-0024 karar 2'nin anlamı korunur).
4. **Yazma yolu yalnızca gerekeni kaydeder.**
   - Yazma kimliği (sebep zinciri için) yalnızca gözlemci (DevTools, `GraphObserver`) varken saklanır. Bu kimliği yalnızca gözlemci olayları okur ve gözlemci graf kurulurken sabitlenir.
   - İşaretleme etrafında batch açılmaz. İşaretleme effect'leri yalnızca kuyruğa ekler, hiçbir zaman flush etmez. Flush, işaretlemeden sonra yazmanın kendisi tarafından istenir.
5. **Değişmeyenler:** sebep zinciri, async, döngü tespiti, canlılık kancaları, `dispose` anlamı ve INV-21'in ADR-0024'teki anlamı.

## Sonuç (ölçüm, 03.12.2026, M1, AOT)
Ayrıntılar RESULTS round 7'de.

**Bağımsız benchmark** (35 test, 3 turun medyanı, toplam süre):

| Kütüphane | ADR-0024 (round 6) | Bu karar (round 7) |
|---|---|---|
| orvo (çekirdek) | 2.89 s | **2.67 s** |
| orvo (public API) | 4.31 s | **3.79 s** |
| mobx 2.7.0 | 7.94 s | 7.81 s |

**Kendi benchmark'larımız** (ADR-0024'ün gerilemeleri):

| Ölçüm | 1.0 | ADR-0024 | Bu karar |
|---|---|---|---|
| Node başına bellek | 366 bayt | 481 bayt | 376 bayt |
| 1000'lik zincir | 105 ms | 131 ms | 119 ms (±38%) |
| Node oluşturma (10k + 10k) | 1.36 ms | 1.53 ms | 1.10 ms (±200%) |
| Elmas | 57 ms | 45 ms | 44 ms |

- **Bellek:** neredeyse 1.0 düzeyinde.
- **Node oluşturma:** 1.0'dan iyi.
- **Zincir:** gerilemenin yarısı geri alındı. 1.0'ın 105 ms'sine dönülmedi.
- **Rakiplerle:** compare.dart'ta riverpod ve mobx'in her satırda önündeyiz. Tek istisna "bir turda 10k yazma": orada sync zamanlayıcı her yazmada bildiriyor; microtask zamanlayıcı riverpod'un işini 106 µs'de yapıyor.

## Reddedilen seçenekler (ölçüldü, kazanç yok)
- **Doğrulamayı açık yığınla döngüye çevirmek:** zincir 131 → 185 ms. Özyineleme daha hızlı.
- **Dış doğrulama başına tek try:** kazanç yok, hata yolunda davranış karmaşıklaşıyor.
- **Eşitlikte `identical` kısa yolu:** NaN anlamını değiştiriyor. Anlamı koruyan sürüm ölçümde yavaştı.
- **Durumu enum yerine int tutmak, flush'ı doğrudan çağırmak:** kazanç yok.

## Doğrulama
- Bütün değişmez ve property testleri (INV-01..05, INV-20, INV-21, INV-34; canlılık kâhini) geçer.
- `reactivity_suite` çekirdek ve public API ile; compare, memory, keyed_async, query_bench'te gerileme yok.
