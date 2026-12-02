# Değişmezler (invariants)

Bu kurallar çekirdeğin sözleşmesidir. Her kural bir test kimliğine (`INV-xx`) bağlanır. Faz 0'da her biri en az bir property-based test ve bir senaryo testiyle korunur. Hiçbir değişiklik bu testleri kırarak birleştirilemez.

Bir kural değişecekse önce bir ADR yazılır, sonra test, en son kod değişir.

## Graf ve hesaplama

| ID | Kural |
|---|---|
| INV-01 | **Glitch yok.** Bir okuyucu hiçbir zaman tutarsız bir ara durum görmez. Diamond bağımlılıkta (A→B, A→C, B+C→D) D, A'nın tek bir değişikliği için en fazla bir kez yeniden hesaplanır ve B ile C'nin aynı sürümünü görür. |
| INV-02 | **Tembel ve gereksiz hesaplama yok.** Dinleyicisi olmayan bir türetilmiş node, okunmadıkça hesaplanmaz. Değeri değişmeyen bir bağımlılık, bağımlılarını yeniden hesaplatmaz. |
| INV-03 | **Bağımlılıklar dinamiktir.** Bir hesaplama artık okumadığı node'a bağlı kalmaz. Koşullu dallar değiştiğinde eski bağımlılıklar bırakılır. |
| INV-04 | **Döngü tespit edilir.** Döngüsel bağımlılık sonsuz döngüye ya da kilitlenmeye yol açmaz. Kodlu bir hata (`OV0xx`) fırlatılır ve döngüdeki node'lar hata mesajında listelenir. |
| INV-05 | **Eşitlik sözleşmesi açıktır.** Değişiklik algılama `==` ile yapılır. `List`/`Map`/`Set` referans eşitliği kullanır; bu durum dokümanda ve hata mesajlarında açıkça belirtilir. |

## Zamanlama (scheduler)

| ID | Kural |
|---|---|
| INV-10 | **Build sırasında yan etki yok.** Build/layout fazında tetiklenen yazmalar o frame'i bozmaz. Postframe'e ertelenir ya da kodlu bir hata verir. Hangisi olacağı ADR-0007'de belirlenir. |
| INV-11 | **Bir frame'de bir rebuild.** Bir widget, aynı frame içindeki birden çok değişiklik için en fazla bir kez yeniden çizilir. |
| INV-12 | **Kuyruk her koşulda temizlenir.** Bir hesaplama hata fırlatsa bile scheduler kuyruğu tutarlı kalır (try/finally) ve sonraki flush çalışır. |
| INV-13 | **Kilitlenme yok.** Hiçbir node sırası, scheduler'ı sonsuza kadar bekletemez (riverpod #4808 senaryosu bir regresyon testine dönüşür). |

## Yaşam döngüsü ve bellek

| ID | Kural |
|---|---|
| INV-20 | **Dispose edilmiş hiçbir şey çalışmaz.** Dispose edilmiş bir scope veya node, callback, listener, timer ya da async devamı çalıştırmaz. |
| INV-21 | **Sızıntı yok.** Dinleyicisi kalmayan ve keep-alive politikası olmayan node'lar serbest bırakılır. 10k node oluştur ve bırak testinden sonra heap başlangıç seviyesine döner. |
| INV-22 | **Async sonuç yarışı yok.** Eski bir isteğin sonucu, daha yeni bir isteğin sonucunu ezmez (generation counter, ADR-0010). |
| INV-23 | **Uygulama yaşam döngüsü deterministik.** Arka plana alma, geri dönme ve kapanma olayları her node'a tanımlı bir sırayla iletilir ve testte simüle edilebilir (ADR-0012). |
| INV-24 | **Kaydetme her platformda tetiklenir.** Kalıcılaştırma politikası olan node'lar, `hidden`'a geçişte yazılır. Android, iOS, web, macOS, Windows ve Linux olay sıralarının her biri için test vardır ([PLATFORMS.md](PLATFORMS.md)). |

## Async durum

| ID | Kural |
|---|---|
| INV-30 | **AsyncValue önceki veriyi korur.** Yükleme ve hata durumları, varsa önceki başarılı veriyi taşır. Yenileme sırasında UI boşa düşmez. |
| INV-31 | **Hata kaybolmaz.** Async bir hata ya `AsyncValue.error` olarak görünür ya da gözlemci API'sine iletilir. Sessizce yutulmaz. |
| INV-32 | **`def.future` her zaman sonuçlanır.** Bir yükleme dönemine ait Future, dönemin sonundaki ilk veri ya da hatayla tamamlanır, aradaki çalışmalar iptal edilse bile. Container dispose edilince `DisposedNodeError` ile tamamlanır ([ADR-0020](adr/0020-async-node-beklemek.md)). |
| INV-33 | **Aynı aile ve eşit anahtar tek node'dur.** Bir container'da `story(1)` her çağrıda aynı node'a çözülür ([ADR-0021](adr/0021-anahtarli-tanimlar.md)). |
| INV-34 | **İzlenmeyen anahtarlı node bırakılır.** Hiçbir şeyin izlemediği anahtarlı bir node, o olayın sonunda bırakılır ve async işi iptal edilir. Yükleme dönemi sürerken `future`'ı izlenmeden okunmuşsa dönem bitince bırakılır ([ADR-0021](adr/0021-anahtarli-tanimlar.md)). |

## Platform ve paket

| ID | Kural |
|---|---|
| INV-40 | `lib/src/core/` altındaki hiçbir dosya `package:flutter` import etmez (ADR-0004). |
| INV-41 | Hiçbir public import yolu `dart:io` veya `dart:isolate`'i koşulsuz import etmez. Web ve Wasm derlemesi CI'da doğrulanır. |
| INV-42 | Ana paketin runtime bağımlılıkları yalnızca Flutter SDK, `meta` ve `collection`'dır. `flutter_test`, `package:test` ve `mocktail` runtime bağımlılığı olamaz (flutter_riverpod bu yüzden web uyumsuz sayılıyor). Yeni bağımlılık ADR gerektirir. |
| INV-43 | **Her hedefte aynı test seti.** Çekirdek ve binding testleri VM, Chrome (JS) ve Chrome (Wasm) üzerinde koşar ve geçer. Platforma özgü kod yalnızca `lib/src/platform/` altında, conditional import ile durur (ADR-0017). |

## Gözlemlenebilirlik

| ID | Kural |
|---|---|
| INV-50 | Her node oluşturma, hesaplama, değişiklik, dispose ve action olayı gözlemci API'sinden geçer. Gözlemci yokken bunun maliyeti benchmark'la ölçülür ve sıfıra yakın tutulur. |
| INV-51 | Gözlemci varsayılan olarak değerleri değil, değerlerin özetini taşır. Hassas veri (PII) filtrelenebilir (signals #512). |
