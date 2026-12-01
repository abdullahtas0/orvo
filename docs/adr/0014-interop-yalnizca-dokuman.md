# ADR-0014: Rakiplere runtime köprüsü yok
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Önceki raporda ana pakette bir `interop.dart` vardı. Ama provider/riverpod/bloc köprüleri o paketlere bağımlılık gerektirir. Bu, minimum bağımlılık kuralını ([INV-42](../INVARIANTS.md)) ve 160/160 hedefini bozar.

## Karar
- Ana pakette rakiplere köprü yok.
- Geçiş; doküman rehberi, `nova_state-migrate` skill dosyası ve adım adım tariflerle desteklenir.
- Köprü gerçekten gerekirse ayrı küçük paketler olur (ör. `nova_state_bloc`). Ancak talep kanıtı varsa.
- Codemod kapsam dışı (bkz. [ROADMAP](../ROADMAP.md)).
