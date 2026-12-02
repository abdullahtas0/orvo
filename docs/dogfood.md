# Dogfood: orvo news

Faz 0.x'in çıkış kriteri orvo'nun gerçek bir uygulamada sınanması. Kullanıcının kendi üretim uygulaması bu iş için kullanılamadığından (02.12.2026), repoda gerçek bir uygulama yazıldı: `apps/orvo_news`. Bu uygulama canlı Hacker News API'sine bağlanan bir okuyucu. Bu doküman uygulamayı yazarken bulunan API sorunlarını ve her biri için verilen kararı tutar.

## Uygulama

- **Veri:** resmi HN API'si (`hacker-news.firebaseio.com/v0`) ve Algolia arama API'si. Uygulama gerçek ağ istekleri yapıyor; istekler `http` 1.6'nın `AbortableRequest`'i ile `CancelSignal`'e bağlı.
- **Kapsam:**
  - beş akış ve sayfalama (sonsuz kaydırma);
  - akış değiştirme;
  - hikâye sayfası ve isteğe bağlı yüklenen yanıt ağacı;
  - debounce'lu, iptal edilebilir arama;
  - yeniden başlatmalar arasında saklanan yer imleri, okunan hikâyeler ve tema (`shared_preferences`);
  - çevrimdışı hata ve yeniden deneme;
  - uygulama 5 dakikadan uzun gizli kaldıysa ya da son yükleme başarısızsa geri dönüşte tazeleme.
- **Kural:** uygulama orvo'nun yalnızca public API'sini kullanıyor (`package:orvo/orvo.dart`).

## Doğrulama (02.12.2026, yerelde)

| Hedef | Sahte API ile E2E | Canlı API ile E2E | Profile (AOT) |
|---|---|---|---|
| macOS 27 | ✅ | ✅ | ✅ sahte + canlı |
| iOS simülatörü (iPhone 18 Pro, iOS 27) | ✅ | ✅ | simülatör yalnızca debug |
| Android emülatörü (API 37) | ✅ | ✅ | ✅ sahte |
| Chrome (chromedriver 158) | release JS ✅, profile JS ✅, release Wasm ✅ | release JS ✅, profile JS ✅, release Wasm ✅ | — |

- **Testler:** `test/state_test.dart` 14 durum testi içeriyor, `test/widget_test.dart` 2 widget testi. `integration_test/app_test.dart`, sahte API ile uygulamanın tamamında dolaşan tek bir oturum. `integration_test/live_test.dart` canlı API'ye karşı bir duman testi.
- **Ekran görüntüsü:** iOS simülatöründe canlı veriyle elle de bakıldı.
- **Web:** chromedriver, Chrome for Testing'den Chrome 158 ile eşleşen sürüm olarak indirildi. Firefox ve Safari'de uygulama CI'da çalışıyor ([PLATFORMS.md](PLATFORMS.md) §7).
- **Linux ve Windows:** CI'da, iki uygulamalık E2E matrisinde koşuyor (repo 02.12.2026'da public oldu).

## Bulgular

Etki ölçeği şöyle:
- **yüksek:** gerçek bir uygulamada hata ya da büyük iş yükü çıkarıyor;
- **orta:** geçici çözümü var ama her kullanıcının bilmesi gerekiyor;
- **düşük:** rahatsızlık.

### D1: `withContainer` belgesindeki zamanlayıcı dışa açık değildi (yüksek), ÇÖZÜLDÜ

`OrvoScope.withContainer` belgesi "`FrameAwareScheduler` kullanmalı" diyordu, ama bu tip public kütüphaneden import edilemiyordu. `OrvoContainer(scheduler:)` parametresinin tipi `FlushScheduler` da, `SyncScheduler` ve `MicrotaskScheduler` da öyleydi. Yani dışarıda oluşturulan bir container'ı doğru kurmanın yolu yoktu. Bu, uygulamanın E2E testi container'ı kendisi kurmaya çalışınca ortaya çıktı.

- **Çözüm:**
  - `core.dart` artık `FlushScheduler`, `SyncScheduler` ve `MicrotaskScheduler`'ı dışa açıyor;
  - `orvo.dart` `FrameAwareScheduler`'ı dışa açıyor.
- **Testler:** `test/api/public_schedulers_test.dart` ve `test/flutter/external_container_test.dart`. Export kaldırılınca derlenmiyor, bu mutasyonla doğrulandı.

### D2: Bir async node başka bir async node'u bekleyemiyor (yüksek), ÇÖZÜLDÜ

Akıştaki hikâyeler iki adımlı: önce id listesi, sonra o sayfadaki öğeler. Doğal tasarım `feedIds` ve `feedStories` adında iki `asyncDerived`. Ancak `AsyncRef.watch(feedIds)` bir `AsyncValue` döndürüyor ve onun verisini beklemenin yolu yok. Riverpod'da bunun karşılığı `ref.watch(provider.future)` (`riverpod@3.5.0:lib/src/core/modifiers/future.dart:108`).

- **Uygulamadaki geçici çözüm:** iki adım tek bir `asyncDerived`'da birleşti. Gereksiz isteği önlemek için elle yazılmış bir `HnCache` sınıfı Future'ları saklıyor. Bunun bedeli:
  - Tazelemede önbelleği elle temizlemek gerekiyor (`refreshFeed`).
  - Paylaşılan istekler iptal edilemiyor: istekleri birden çok tüketici kullandığı için `CancelSignal`'e bağlanamıyorlar.
  - Id listesi ayrı bir node olmadığından DevTools'ta id listesinin hikâyelere bağımlılığı görünmüyor.
- **Çözüm:** [ADR-0020](adr/0020-async-node-beklemek.md), `def.future`. Uygulamada artık `feedIds` ve `feedStories` iki ayrı node ve hikâyeler `await ref.watch(feedIds.future)` ile id'leri bekliyor. Uygulamadaki değişiklik şöyle:
  - id önbelleği silindi;
  - id isteği akış değişince iptal ediliyor;
  - tazeleme `refresh(feedIds)` ile yapılıyor;
  - `RefreshIndicator` elle `Completer` kurmak yerine `await ref.read(feedStories.future)` kullanıyor.

### D3: Anahtarlı node yok, yani family yok (yüksek), ÇÖZÜLDÜ

Hikâye sayfası, yanıtlar ve satır başına "yer imli mi?" bilgisi id'ye bağlı durumlar. orvo'da bir tanım tek bir node. Riverpod'daki `family`'nin (`riverpod@3.5.0:lib/src/providers/future_provider.dart:173`) karşılığı yok. Tanımları build içinde oluşturmak ise her seferinde yeni bir node demek, yani sızıntı (bkz. D4).

Uygulamada üç sonucu oldu:

1. **Gerçek bir hata.** `openThread` açık olan hikâye için tek bir node. Yüklenirken önceki veriyi koruyor (INV-30). Bu yüzden B hikâyesini açınca, B yüklenene kadar A hikâyesinin yorumları B'nin sayfasında görünüyordu. `test/widget_test.dart` bunu yakaladı. Uygulamada `thread.story.id == openStoryId` kontrolüyle düzeltildi, ama bu kontrolü her kullanıcının bilmesi gerekiyor.
2. **Ölçülen gereksiz rebuild.** Her satır bütün `bookmarkedIds` kümesini izliyor. Tek bir yer imi değişince, oluşturulmuş 9 satır ile Saved sekmesindeki yeni satır, toplam 10 satır yeniden çiziliyor. Hikâye başına bir node olsaydı bu sayı 2 olurdu (`test/widget_test.dart`).
3. **Elle yazılmış async durum.** Yanıtlar için `Map<int, AsyncValue<List<Item>>>` tutan bir state ve onu güncelleyen bir action yazmak gerekti. Yani `asyncDerived`'ın zaten yaptığı iş anahtar başına elle tekrarlandı.

- **Çözüm:** [ADR-0021](adr/0021-anahtarli-tanimlar.md), `family`. Uygulamada:
  - `thread(id)`, `item(id)`, `repliesOf(id)`, `repliesShown(id)`, `isBookmarked(id)` ve `isRead(id)` anahtarlı.
  - `openStoryId`, elle yazılmış `HnCache`, yanıt haritası ve onu dolduran action silindi. Hikâye sayfasındaki "doğru hikâye mi?" kontrolü de kalktı.
  - **Ölçüm:** tek bir yer imi artık 10 değil 2 satırı yeniden çiziyor (`test/widget_test.dart`).
  - Hikâye sayfasından çıkınca yorum istekleri iptal ediliyor.
  - Daha fazla yükleme mevcut öğeleri yeniden istemiyor (`test/state_test.dart`: 40 hikâye için 40 istek).

### D4: Kullanılmayan node'lar container yaşadıkça bellekte kalıyor (orta), ÇÖZÜLDÜ

**Çözüm:** anahtarlı node'lar artık izlenmediklerinde bırakılıyor ([ADR-0021](adr/0021-anahtarli-tanimlar.md), INV-34). Global tanımlar bilinçli olarak değişmedi.

Önceki durum: node'lar ilk kullanımda oluşuyor ve yalnızca container dispose edilince bırakılıyordu. Riverpod'da bunun için `autoDispose` var (`riverpod@3.5.0:lib/src/core/provider/provider.dart:36`, `isAutoDispose`). Bugünkü tanımlar uygulama boyunca yaşayan global nesneler olduğundan bu henüz bir sızıntı değil. Ama anahtarlı node'lar (D3) gelince, açılan her hikâye için bir node birikir. Bu yüzden D3'le birlikte karara bağlanmalı.

### D5: Uygulama genelindeki dinleyiciler için bir yer yok (düşük), BİLİNÇLİ

Saklama ve "geri dönüşte tazele" kancaları `bindAppServices(container)` ile kuruluyor. Bu fonksiyon `OrvoScope` altındaki bir `StatefulWidget`'tan çağrılıyor (`NewsApp`). Bu çalışıyor ve açık. Persist ADR-0011'de 1.2 hedefi olarak duruyor. Karar: şimdilik değişiklik yok. Bunu README'deki "kalıcılık" örneği gösterecek.

### D6: Async node'lar tembel başlıyor (düşük), BİLİNÇLİ

Bir `asyncDerived` ilk okunduğunda başlıyor. Okunmadan beklenen bir testte veri hiç gelmiyor (ilk durum testlerimiz bu yüzden kırıldı). Bu riverpod ile aynı davranış ve doğru bir varsayılan. Karar: değişiklik yok. Davranışı dartdoc'ta açıkça yazmak gerekiyor.

### D7: Bir değişiklikten hemen sonra async okuma eski sonucu veriyordu (yüksek), ÇÖZÜLDÜ

D2'nin çözümü sırasında bulundu. `refresh(x)` ya da bir bağımlılığın değişmesinden hemen sonra `read(x)` yükleme durumunu değil önceki veriyi döndürüyordu. Sebebi, Flutter'da async çalışmayı başlatan effect'in microtask'e ertelenmesi. Örneğin `set(query)` sonrası `read(results)` hâlâ eski sorgunun sonucunu gösteriyordu.

- **Çözüm:** [ADR-0020](adr/0020-async-node-beklemek.md)'nin "async okumalar ertelenmez" bölümü.
- **İkinci adım:** ilk düzeltme yalnızca okunan node'un kendi çalışmasını öne alıyordu. Chrome'daki release JS E2E testi bunun eksik olduğunu gösterdi: tazeleme, yukarıdaki `feedIds`'i yeniliyordu ama `RefreshIndicator` aşağıdaki node'un eski Future'ını alıp hemen bitiyordu. Native'de ve debug'da zamanlama tesadüfen tutuyordu. Okumalar artık zamanlanmış async çalışmaları bağımlılık sırasıyla öne alıyor.
- **Testler:** `test/api/async_future_test.dart` (ertelenen zamanlayıcı) ve `test/core/scheduler_test.dart`.

### D8: Pull to refresh fareyle çalışmıyor (orta, uygulama), ÇÖZÜLDÜ

Bu bir orvo sorunu değil, gerçek uygulamanın bir eksiği. Flutter masaüstünde ve web'de fareyle kaydırılabilir alanları sürüklemiyor. Bu yüzden fareyle `RefreshIndicator` kullanılamıyor. Web E2E testinde gerçek zamanlı bir fling hareketi de zamanlamaya bağlıydı: optimize JS'te tetiklenmedi.

- **Çözüm:** uygulama çubuğuna bir yenileme düğmesi eklendi. E2E testi düğmeyi kullanıyor.
- **Hareket testi:** pull to refresh hareketi sahte zamanla, deterministik bir widget testinde ayrıca test ediliyor. Testin, yenileme çağrısı kaldırılınca başarısız olduğu mutasyonla doğrulandı.

## Sonraki adım

Bütün yüksek etkili bulgular çözüldü. Sıradaki adım, kalan 1.0 kriterleri için önce ADR, sonra değişmez ve testler, sonra uygulama (CLAUDE.md'deki "spec ve test önce" kuralı). Ardından uygulama yeni API'ye geçirilip yukarıdaki ölçümler tekrarlanacak: rebuild sayısı ve önceki hikâyenin görünmesi.
