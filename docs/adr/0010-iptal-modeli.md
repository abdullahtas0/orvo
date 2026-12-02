# ADR-0010: İptal: generation counter + CancelSignal
- Durum: Kabul (0.x P3 async, 0.x P4 action)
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

## Action uygulaması (0.x P4, 01.12.2026)
- `action((ref, A argument) => ..., concurrency: ...)`. `ref.watch(action)` son sonucu `AsyncValue` olarak verir (`AsyncIdle` ile başlar).
- **Politikalar:**
  - `concurrent`: her çağrı çalışır; state en son başlayan çağrıyı gösterir.
  - `drop`: çalışırken gelen çağrı yok sayılır.
  - `restart`: önceki çalışmanın `CancelSignal`'ı tetiklenir, sonucu yok sayılır.
  - `queue`: çağrılar sırayla çalışır.
  - `debounce(süre)`: yalnızca sessiz süre içindeki son çağrı çalışır.
- **`run` ve `runOrThrow`:** `run` hiç hata fırlatmaz; sonuç ya da `null` döner, hata state'te görünür. Böylece `onPressed`'den beklemeden çağrılabilir. `runOrThrow` hatayı ya da `ActionCancelled`'ı (OV008, sebebiyle) fırlatır.
- **Askıda kalmama:** iptal edilen bir çalışmanın çağıranı, iş hiç bitmese bile hemen sonuçlanır (sonuç `Completer`'ı iş bitince veya iptal anında tamamlanır). Bu hata test sırasında bulundu ve düzeltildi.
- **Saflık:** action gövdesi bağımlılık kaydetmez. Türetilmiş bir hesaplamanın içinden action çalıştırmak `OV009` ile reddedilir.
- **bloc ile karşılaştırma (düzeltilmiş):** bloc'ta `restartable`, iptal edilen handler'ın sonraki `emit`'lerini yok sayar; bekleyen Future/I/O devam eder. Handler `emit.isDone`'u yoklayarak işbirlikçi durabilir, ama bloc 9.2'nin public `Emitter` arayüzünde I/O'yu anında kesecek bir geri çağrı ya da future yok. orvo'nun `CancelSignal`'ı yoklamayı (`isCancelled`) ve itmeyi (`onCancel`, `whenCancelled`) birlikte sunar. Bu, testte bir abort kancasıyla gösteriliyor.
- **Doğrulama:** `test/api/action_test.dart` ve `test/flutter/widgets_test.dart`. Mutasyonlar (drop'u concurrent yapmak, restart'ta iptal etmemek, queue'yu sırasız çalıştırmak) testlerde yakalanıyor.
