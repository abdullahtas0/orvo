# ADR-0010: İptal: generation counter + CancelSignal
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Dart `Future`'ları iptal edilemez (state_beacon #194'te bakıcı da bunu belirtiyor). bloc'ta async iptal en çok tepki alan isteklerden (#3069, 73 tepki).

## Karar
- Her async iş bir generation numarası taşır. Eski generation'ın sonucu yok sayılır ([INV-22](../INVARIANTS.md)). Bu her zaman açık.
- Opsiyonel `CancelSignal` adaptörü, iptali destekleyen kaynaklara (ör. HTTP istemcisi) iletilir.
- Evrensel bir iptal adaptörü mümkün değil. Dokümanda açıkça "yalnızca abort destekleyen idempotent işler gerçekten iptal edilir" denir.
- `Action` concurrency politikaları: drop, restart, queue, debounce (ayrıntı dogfood'da).
