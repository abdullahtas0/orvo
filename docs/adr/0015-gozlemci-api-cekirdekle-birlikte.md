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

## DevTools uzantısı (02.12.2026)
- **Anlık görüntü:** `OrvoContainer.inspect()` / `inspectGraph`. Kenarları her iki yönde (bağımlılıklar, bağımlılar) veriyor. Yan etkisi yok: hiçbir hesaplama çalışmıyor, bekleyen yazma commit edilmiyor, olay üretilmiyor. Bu, `test/core/inspect_test.dart`'ta mutasyonla doğrulandı (`peek()` kullanan bir kod testi kırıyor).
- **Köprü:** `lib/src/devtools/bridge.dart`, saf Dart (`dart:developer`).
  - Servis uzantıları `ext.orvo.containers`, `ext.orvo.snapshot` ve `ext.orvo.setStreaming`.
  - Olaylar mikro görev başına bir `orvo:events` grubu olarak gidiyor. Bir grupta en fazla 2000 olay var; taşanlar sayılıyor.
  - DevTools istemeden hiçbir şey gönderilmiyor.
- **Etkinleşme:** yalnızca `kDebugMode`'da ve yalnızca `OrvoScope`'un kendi container'ı için. Profil ölçümleri gözlemci maliyeti taşımıyor.
- **Gizlilik (INV-51):** `NodeRef.sensitive` eklendi. Hassas bir node'un hatası, aynı hata nesnesi başka bir effect'e ya da watcher'a yayıldığında da maskeleniyor (kimlik takibi). Bu açık testle bulundu.
- **Testler:**
  - Gerçek bir VM service üzerinden protokol testi var (ayrı süreç, `vm_service`).
  - Uzantı, gerçek köprüye karşı süreç içinde test ediliyor.
  - Gerçek DevTools'ta elle doğrulandı. Release derlemesinde servis hazır olmadan `service!` okunduğu için boş ekran çıkıyordu; kök neden düzeltildi.

## `await` boyunca nedensellik (02.12.2026)
- Bir effect'in çalışması sırasında yapılan yazma, o çalışmayı planlayan yazmayı kaydeder: `SourceWritten.causedBy` ve yazan effect `SourceWritten.writer`. Effect'in ilk çalışmasında `causedBy` null'dır.
- Async iş `await`'ten sonra yazar, yani effect'in dışında. Bu yüzden effect, çalışma başlarken `Graph.currentWriteContext`'i yakalar, sonuç yazılırken `runWithWriteContext` ile geri koyar. `asyncDerived` bunu kendiliğinden yapar.
- **Maliyet:** gözlemci yokken bağlam oluşturulmaz (`currentWriteContext` null döner). Effect çalışması başına yalnızca bir alan saklanıp geri yükleniyor. Benchmark'ta fark ölçülmedi.
- **DevTools:** neden zinciri bir `written` olayında durmaz. `writer`'ın aynı yazmayla planlanmış çalışmasına (`effect` olayı) gider, oradan normal zincirle asıl değişikliğe ulaşır.
- **Testler:**
  - `test/core/observer_test.dart` ve `test/api/async_test.dart`. Sonucu bağlamsız yazan bir mutasyon async testini kırıyor.
  - Köprü kodlaması `test/devtools/bridge_test.dart`'ta, zincir `packages/orvo_devtools_extension/test/model_test.dart`'ta test ediliyor.
