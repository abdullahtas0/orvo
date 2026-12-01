# ADR-0015: Gözlemci API'si çekirdekle birlikte tasarlanır
- Durum: Kabul (F0.5)
- Tarih: 2026-12-01

## Bağlam
DevTools görünürlüğü rakiplerde en uzun süredir eksik kalan alanlardan biri (riverpod #1039 graf, 5 yıl; bloc #2748; mobx #215, 2019'dan beri). Gözlemci sonradan eklenirse çekirdeğin olay modeli kırılır.

## Karar
- Çekirdek ilk günden bir gözlemci API'si sunar. Node oluşturma, hesaplama, değişiklik, dispose, action başlangıç/bitiş, hata ve yaşam döngüsü olayları buradan geçer ([INV-50](../INVARIANTS.md)).
- Her olay node kimliği, bağımlılık kenarları ve nedensellik bilgisi (hangi değişiklik bu hesaplamayı tetikledi) taşır. Böylece DevTools grafı ve zaman çizelgesi bu veriden üretilir.
- Gözlemci yokken maliyet benchmark'la ölçülür.
- Değerler varsayılan olarak özetlenir, PII filtrelenebilir ([INV-51](../INVARIANTS.md), signals #512).
- DevTools uzantısı 1.0'da, `extension/devtools/` altında.

## Uygulama (F0.5, 01.12.2026)
- `lib/src/core/observer.dart`: `GraphObserver` ve olaylar: `NodeCreated`, `SourceWritten`, `NodeChanged`, `NodeComputed`, `EffectRan`, `ComputationFailed`, `NodeDisposed`, `FlushStarted`, `FlushFinished`.
- **Nedensellik:** her hesaplama ve effect çalışması bir `Cause` taşır: tetikleyen yazmanın kimliği (`writeId`) ve değişen bağımlılık. "Bu effect neden çalıştı" sorusu olaylardan geriye doğru yazmaya kadar izlenebiliyor (`test/core/observer_test.dart`).
- **Gizlilik (INV-51):** varsayılan `describeTypeOnly` yalnızca tipi gösterir. `describeValue` ile içerik açılabilir. `sensitive: true` node'lar her durumda `<redacted>` olur.
- **Maliyet (INV-50):** gözlemci yokken kancalar ölçüm gürültüsü içinde kalıyor; boş bir gözlemci yaklaşık %34 ekliyor ([benchmark/RESULTS.md](../../packages/orvo/benchmark/RESULTS.md)).
- **Doğrulama:** mutasyon kontrolleriyle (`sensitive`'i yok sayan kod, nedenleri hep "initial" döndüren kod) testlerin bu davranışları gerçekten yakaladığı gösterildi.
