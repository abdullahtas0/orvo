# ADR-0010: İptal: generation counter + CancelSignal
- Durum: Kabul (0.x P3, async kısmı)
- Tarih: 2026-12-01

## Bağlam
Dart `Future`'ları iptal edilemez (state_beacon #194'te bakıcı da bunu belirtiyor). bloc'ta async iptal en çok tepki alan isteklerden (#3069, 73 tepki).

## Karar
- Her async iş bir generation numarası taşır. Eski generation'ın sonucu yok sayılır ([INV-22](../INVARIANTS.md)). Bu her zaman açık.
- Opsiyonel `CancelSignal` adaptörü, iptali destekleyen kaynaklara (ör. HTTP istemcisi) iletilir.
- Evrensel bir iptal adaptörü mümkün değil. Dokümanda açıkça "yalnızca abort destekleyen idempotent işler gerçekten iptal edilir" denir.
- `Action` concurrency politikaları: drop, restart, queue, debounce (ayrıntı dogfood'da).

## Uygulama (0.x P3, 01.12.2026)
- `asyncDerived`: her çalışma bir generation numarası alır. Sonuç yalnızca çalışma hâlâ en günceliyse uygulanır (`AsyncRef.isCurrent`, INV-22).
- **CancelSignal:** yeni bir çalışma başlayınca öncekinin `CancelSignal`'ı tetiklenir; container dispose olunca da tetiklenir.
- **`await` sonrası okumalar:** `await`'ten sonra yapılan `ref.watch` çağrıları, çalışma hâlâ güncelse bağımlılık olarak eklenir (`EffectNode.extend`). Eski bir çalışmanın geç gelen okumaları eklenmez. signals #363'te bakıcı "surgical tracking yalnızca senkron build'de" diyor; bu, o sınırlamanın async işler için çözümü.
- **Doğrulama:** `test/api/async_test.dart`. Mutasyon kontrolleri (generation kontrolünü kaldırmak, önceki veriyi atmak, `await` sonrası `extend`'i kaldırmak) testlerde yakalanıyor.
- **Ertelenen:** action concurrency politikaları (drop/restart/queue/debounce) 0.x P4'te.
