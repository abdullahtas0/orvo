# ADR-0021: Anahtarlı tanımlar (`family`) ve izlenmeyen anahtarlı node'ların bırakılması
- Durum: Kabul
- Tarih: 2026-12-02

## Bağlam
Dogfood bulguları D3 ve D4 ([dogfood.md](../dogfood.md)):
- Hikâye sayfası, yanıtlar ve satır başına "yer imli mi?" bilgisi id'ye bağlı durumlar. orvo'da bir tanım tek bir node.
- Uygulama, açık olan hikâye için tek bir node kullanmak zorunda kaldı. Bu node yüklenirken önceki veriyi koruduğu için (INV-30) B hikâyesinin sayfasında A'nın yorumları göründü.
- Satırlar bütün yer imi kümesini izlediği için tek bir yer imi 10 satırı yeniden çizdi; doğru sayı 2.
- Yanıtlar için `asyncDerived`'ın yaptığı iş anahtar başına elle tekrarlandı.
- Tanımları build içinde oluşturmak her seferinde yeni bir node demek. Node'lar container yaşadıkça kaldığı için bu bir sızıntı.

Riverpod'da karşılığı `family` (`riverpod@3.5.0:lib/src/providers/future_provider.dart:173`) ve izlenmeyen provider'ların bırakılması için `autoDispose` (`riverpod@3.5.0:lib/src/core/provider/provider.dart:36`).

## Karar
- **Tanım:** `family((K key) => tanım)` bir `Family<K, D>` döndürür. `story(42)` sıradan bir tanımdır: `ref.watch(story(42))`, `ref.set(counter('a').to(1))` ve `story(42).future` değişmeden çalışır. Yeni bir okuma yolu yok ([ADR-0006](0006-tek-okuma-kurali.md)).
- **Kimlik:** aynı aile ve eşit anahtar, bir container'da tek node demek. Anahtarlar değer eşitliğine sahip olmalı: `int`, `String`, enum, record ya da `==` tanımlayan bir sınıf. `story(42)` her çağrıda yeni, hafif bir tanım nesnesi üretir. Container onu (aile, anahtar) çiftiyle ilk oluşturulan tanıma eşler.
- **Bırakma:** anahtarlı bir node'u hiçbir şey izlemiyorsa (widget, türetilmiş node, effect, `listen`), node o olayın sonunda bırakılır.
  - Zamanlama bir microtask değil, sıfır süreli bir timer.
  - Sebep: async bir node yeniden çalışırken bağımlılıklarını bırakır ve onları tamamlanmış Future'lar üzerindeki `await`'lerden sonra yeniden izler. Bunlar microtask'lerdir. Kontrol microtask olsaydı, araya bir `await` daha girince anahtarlar bırakılıp yeniden yüklenirdi. Bu durum testle gösterildi (`await null` ile 3 yerine 5 yükleme).
  - Container dispose edilince bekleyen timer iptal edilir. Widget testleri, ağaç kaldırıldıktan sonra bekleyen timer kalmasını hata sayıyor; bu ilk denemede yakalandı.
  - Widget testlerinde bırakma, zaman ilerleyince olur: `tester.pump()` sıfır süreli timer'ları çalıştırmaz, `tester.pump(Duration.zero)` çalıştırır.
  - Bırakılan async node'un çalışan işi iptal edilir (`CancelSignal`).
  - Bırakılan türetilmiş node, kendi bağımlılıklarını bırakır. O bağımlılıklar da anahtarlıysa ve başka izleyenleri yoksa onlar da bırakılır.
  - Tekrar okunan anahtar yeniden oluşturulur.
- **Bekleyen Future:** async bir anahtarlı node'un yükleme dönemi sürerken `future`'ı izlenmeden okunduysa (`read`), node dönem bitene kadar bırakılmaz. Sonra bırakılır. Böylece `await ref.read(story(1).future)` iptal hatası almaz (INV-32).
  - Bu kural yalnızca `read` için geçerli. Bir `read` iz bırakmaz, bu yüzden çağıranın ne zaman bıraktığı bilinemez. İzleyen (`watch`) bir node'un ne zaman bıraktığı ise bilinir.
  - İlk uygulama izlemeyi de "bekliyor olabilir" sayıyordu. Bu yüzden hikâye sayfasından çıkınca yorum istekleri iptal edilmiyordu; uygulamanın testi bunu yakaladı.
- **Yalnızca okuma canlı tutmaz:** izlemeden okunan (`read`) anahtarlı bir node olayın sonunda bırakılır. Async bir node'u tekrar tekrar `read` etmek her seferinde yeniden yükler. Bu riverpod'un `autoDispose` davranışıyla aynı ve dokümanda yazılı.
- **Anahtarsız tanımlar değişmez:** global tanımlar bırakılmaz. Uygulama boyunca yaşayan tanımlar için bugünkü davranış doğru, değiştirmek gerekmiyor.
- **Override:** `story.overrideWith((id) => asyncDerived(...))` ailenin bütün anahtarlarını değiştirir.
- **Action'lar anahtarlanmaz:** `family` bir action tanımı döndürürse `ArgumentError` fırlatılır. Action zaten bir argüman alıyor; anahtar argüman olarak verilir.

## Değişmezler
- **INV-33:** Aynı aile ve eşit anahtar, bir container'da tek node'dur.
- **INV-34:** İzlenmeyen anahtarlı bir node olayın sonunda bırakılır ve async işi iptal edilir. Yükleme dönemi sürerken `future`'ı okunmuşsa dönem bitince bırakılır.

## Reddedilen seçenekler
- **Her tanım için ayrı `stateFamily`, `derivedFamily`, `asyncDerivedFamily`:** üç yeni kavram demek. Tek bir `family` her tanım türüyle çalışıyor.
- **Bütün node'lar için `autoDispose`:** global tanımların değeri izleyen kalmayınca kaybolurdu (ör. `bookmarks`). Bu, şimdiki doğru davranışı bozar. Bırakma yalnızca anahtarlı node'larda.
- **Anahtarlı tanımları global bir önbellekte tutmak:** container'dan bağımsız büyüyen bir önbellek, D4'teki sızıntının aynısı.

## Doğrulama
- **Testler:** `test/api/family_test.dart` (17 test) ve `test/flutter/family_widget_test.dart` (3 test); Chrome'da dart2js ve dart2wasm ile de geçiyorlar.
- **Mutasyonlar** testlerde yakalanıyor:
  - bırakma yok;
  - bekleyen Future'a bakılmıyor;
  - anahtar tek tanıma eşlenmiyor;
  - bırakılan node dispose edilmiyor;
  - izleyenlere bakılmıyor;
  - oluşturulunca kontrol planlanmıyor;
  - timer yerine microtask kullanılıyor;
  - dispose'da timer iptal edilmiyor;
  - `read` işareti konmuyor.
- **Benchmark:** karşılaştırma benchmark'ında fark, çalışmalar arasındaki oynamanın içinde kalıyor.
- **Dogfood:** `apps/orvo_news` `family` ile yeniden yazıldı ([dogfood.md](../dogfood.md), D3 ve D4).
