# ADR-0014: Rakiplere runtime köprüsü yok
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Önceki raporda ana pakette bir `interop.dart` vardı. Ama provider/riverpod/bloc köprüleri o paketlere bağımlılık gerektirir. Bu, minimum bağımlılık kuralını ([INV-42](../INVARIANTS.md)) ve 160/160 hedefini bozar.

## Karar
- Ana pakette rakiplere köprü yok.
- Geçiş; doküman rehberi, `orvo-migrate` skill dosyası ve adım adım tariflerle desteklenir.
- Köprü gerçekten gerekirse ayrı küçük paketler olur (ör. `orvo_bloc`). Ancak talep kanıtı varsa.
- Codemod kapsam dışı (bkz. [ROADMAP](../ROADMAP.md)).

## Uygulama (02.12.2026)
Runtime köprüsü yok. Geçiş, bir rehber ([migration.md](../migration.md)) ve `orvo-migrate` skill'i ile destekleniyor. `OrvoScope`, `ProviderScope`, `MultiProvider` ve `BlocProvider` ile yan yana çalışıyor.

