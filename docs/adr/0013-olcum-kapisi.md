# ADR-0013: Ölçülmeden performans iddiası yok
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Hedef, rakiplerden daha iyi olmak. Bu iddia ancak ölçümle savunulabilir. signals'ın motor değişimindeki 3–5× iddiası bakıcı tarafından doğrulanmamıştı (#499).

## Karar
- "Daha hızlı", "daha az bellek", "daha doğru" gibi her iddia, aynı senaryonun rakip paketle yazılmış hâliyle karşılaştırılan tekrarlanabilir bir benchmark ya da senaryo testine bağlanır.
- Benchmark seti: diamond dependency, 10k node heap/GC, rebuild frame timing, cycle deadlock, action thrashing. Gerektikçe genişler.
- Benchmark'lar CI'da koşar. Gerileme PR'ı engeller.
- Sonuçlar ortam bilgisiyle (cihaz, Flutter/Dart sürümü, mod) birlikte `benchmark/RESULTS.md`'de yayınlanır.
