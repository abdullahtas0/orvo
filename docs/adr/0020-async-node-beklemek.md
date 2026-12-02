# ADR-0020: Bir async node'un sonucunu beklemek: `def.future`
- Durum: Kabul
- Tarih: 2026-12-02

## Bağlam
Dogfood bulgusu D2 ([dogfood.md](../dogfood.md)): iki aşamalı yükleme (önce id listesi, sonra öğeler) iki `asyncDerived` ile yazılamıyordu. `ref.watch(feedIds)` bir `AsyncValue` döndürüyor ve verinin gelmesini beklemenin yolu yoktu. Uygulama iki adımı tek node'da birleştirip elle bir Future önbelleği yazmak zorunda kaldı. Önbellek elle temizleniyordu, paylaşılan istekler iptal edilemiyordu ve id listesi DevTools'ta ayrı bir node olarak görünmüyordu.

Aynı eksik widget tarafında da çıktı. `RefreshIndicator.onRefresh` yenilemenin bitmesini beklemek için `container.listen` ile elle bir `Completer` kurmak zorunda kaldı.

Riverpod'da karşılığı `ref.watch(provider.future)` (`riverpod@3.5.0:lib/src/core/modifiers/future.dart:108`).

## Karar
- Her `AsyncDerivedDef<T>` bir `future` tanımı sunar: `NodeDef<Future<T>>`. Okuma kuralı değişmez ([ADR-0006](0006-tek-okuma-kurali.md)): `await ref.watch(feedIds.future)` bağımlılık kaydeder, `ref.read(feedIds.future)` kaydetmez.
- **Yükleme dönemi:** node'un değeri bir *yükleme dönemine* ait Future'dır. Bir dönem, sonuçlanmış bir durumdan yüklemeye geçince başlar, ilk sonuçla (veri ya da hata) biter. Dönem sürerken başlayan yeni çalışmalar aynı Future'ı kullanır ve Future en son çalışmanın sonucuyla tamamlanır. Böylece bekleyen hiçbir çağıran, çalışması iptal edildi diye askıda kalmaz.
- **Değişiklik bildirimi:** node yalnızca yeni bir dönem başlayınca değişir. Onu izleyen bir async node, kaynağı yeniden yüklemeye başlayınca yeniden çalışır ve bu sırada kendi önceki verisini korur (INV-30). Aynı dönem içindeki yeniden çalışmalar izleyiciyi tekrar tetiklemez.
- **Hata:** kaynağın hatası Future'dan fırlatılır, bekleyen node'da `AsyncError` olur (INV-31). Kimse beklemiyorsa hata zone'a "işlenmemiş" diye düşmez. Hata kaynağın `AsyncValue`'sunda zaten görünüyor.
- **İptal:** her node kendi çalışmasını iptal eder. Bekleyen bir node'un çalışması iptal edilse bile kaynağın çalışması sürer, çünkü başka tüketicileri olabilir.
- **Override:** async tanımın override'ı `future`'a da uygulanır (aynı runner).

## Değişmez
- **INV-32:** `def.future` her zaman sonuçlanır. Bir yükleme dönemine ait Future, o dönemin sonundaki ilk veri ya da hatayla tamamlanır, aradaki çalışmalar iptal edilse bile. Container dispose edilince bekleyen Future `DisposedNodeError` ile tamamlanır.

## Reddedilen seçenekler
- **`AsyncRef.await(def)` gibi ayrı bir okuma metodu:** tek okuma kuralını bozar (ikinci bir okuma yolu) ve widget tarafında işe yaramaz.
- **Her çalışma için ayrı bir Future:** iptal edilen bir çalışmanın Future'ı ya hiç tamamlanmaz (askıda kalma) ya da iptal hatasıyla tamamlanır. İptal hatası, sırf kaynak yenilendi diye bekleyende hata görünmesine yol açar.

## Ek karar: async okumalar ertelenmez
Uygulamayı `def.future`'a geçirirken bir hata bulundu: `refresh(x)` ya da bir bağımlılık değişikliğinin hemen ardından `read(x)` önceki sonucu döndürüyordu. Önceki sonuç yükleme durumu bile değildi, eski veriydi. Sebebi şu: async node'un değerini bir effect yazıyor ve Flutter'ın zamanlayıcısı effect'leri microtask'te çalıştırıyor. Bu, "okumalar asla ertelenmez" ilkesini ([ADR-0007](0007-phase-aware-scheduler.md)) async node'lar için bozuyordu. `def.future` için de ciddi bir sorundu: yenilemeden hemen sonra `await read(x.future)` eski, tamamlanmış Future'ı alıyordu.

Karar: container üzerinden yapılan bir okuma, async node'ların zamanlanmış ama henüz çalışmamış effect'lerini önce çalıştırır.
- Effect'ler bağımlılık sırasıyla çalışır: önce okunan node'un yukarısındakiler, aradaki türetilmiş node'lar üzerinden de.
- Graf, hangi effect'in hangi kaynağı yazdığını bilir (`Graph.maintain`) ve zamanlanmış olanları sayar. Sayaç sıfırsa okuma hiçbir ek iş yapmaz.
- Türetilmiş bir hesaplamanın içinde yazmaya izin olmadığından orada çalıştırmaz. Zamanlanmış çalışma yine gerçekleşir.

İlk sürüm yalnızca okunan node'un kendi effect'ini çalıştırıyordu. Web'deki E2E testi bunun yetmediğini gösterdi:
- `refreshFeed` yukarıdaki `feedIds`'i yeniliyordu, `RefreshIndicator` ise aşağıdaki `feedStories.future`'ı okuyordu ve eski, tamamlanmış Future'ı alıyordu.
- Native'de zamanlama tesadüfen tutuyordu, optimize JS'te tutmadı.
- Aynı açık, async bir node'u okuyan türetilmiş node'lar için de vardı.

Erken çalışan effect, flush ona ulaşana kadar kuyrukta bağlı kalır. Tekrar işaretlenirse ikinci kez bağlanmaması gerekir: aksi hâlde kuyruğun kuyruk göstergesi eski bağlantıyı ezer ve arkasındaki effect'ler kaybolur. Bunun için `EffectNode._queued` bayrağı eklendi. Mutasyon testi tam olarak bu kaybı gösteriyor (`test/core/scheduler_test.dart`).

Performans etkisi iki kez ölçüldü: `_queued` bayrağından sonra ve geçişli yakalamadan sonra. Graf seviyesindeki benchmark'larda maintain sayacı sıfır kaldığı için ek kod çalışmıyor. Karşılaştırma benchmark'ı (`bin/compare.dart`, AOT) değişiklikten önce ve sonra ikişer kez dönüşümlü çalıştırıldı: diamond 57.4–57.7 ms'ye karşı 57.4–57.6 ms, zincir 104.9–107.7 ms'ye karşı 103.5–108.0 ms, 1M senkron dinleyici çağrısı 44.2 ms'ye karşı 44.1–44.3 ms. Fark, çalışmalar arasındaki oynamanın içinde kalıyor.

## Doğrulama
`test/api/async_future_test.dart` (ertelenen zamanlayıcıyla iki test dahil) ve `test/core/scheduler_test.dart` (`EffectNode.runIfStale`). Mutasyonlar testlerde yakalanıyor:
- Future'ın hatası zone'a düşüyor (`ignore` yok);
- her çalışmada yeni bir Future oluşuyor;
- hata ya da dispose sonrasında Future tamamlanmıyor;
- erken çalışan bir effect kuyruğa iki kez bağlanıyor.
- yukarıdaki effect'ler yürünmüyor;
- türetilmiş node'lar üzerinden yürünmüyor;
- zamanlanmış maintain effect'leri sayılmıyor.

Sıra testleri, aşağıdaki node'un yukarıdakinden önce oluştuğu durumu da kapsıyor: aşağıdaki node, yukarıdakini yalnızca bir `await`'ten sonra okuyor.
