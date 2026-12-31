# ADR-0030: `offlineQueue`: bağlantı yokken action'ları saklayıp sırayla oynatmak
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/src/api/offline.dart`, `packages/orvo/lib/persist.dart`
- Dayandığı: [ADR-0010](0010-iptal-modeli.md), [ADR-0023](0023-query.md) (`online`), [ADR-0028](0028-kalicilik.md)

## Bağlam
**Problem.** Kullanıcı bağlantı yokken bir şey yapar: not ekler, bir öğeyi siler. Uygulama:
- bunu kaybetmemeli;
- bağlantı gelince sunucuya göndermeli;
- aradaki uygulama yeniden başlatmalarını da atlatmalı.

Gönderim sırası önemli. "Ekle", sonra "düzenle" sırası ters giderse sunucu düzenlenecek öğeyi bulamaz.

**Rakipler:** riverpod, bloc, provider ve mobx'te yerleşik bir offline kuyruk yok. Uygulamalar bunu elle yazıyor.

**Elimizde olan:**
- action'lar (ADR-0010);
- bağlantı durumu `online` (ADR-0023);
- kalıcı depo ve codec'ler (ADR-0028).

**Kısıtlar:**
- **Kimlik:** Dart'ta global tanımlar ilk erişildiklerinde oluşur. Yeniden başlatmadan sonra kuyruktaki bir kaydın hangi action'a ait olduğunu bulmak için action'ın kalıcı bir kimliği ve argümanının bir codec'i gerekir.
- **API:** 1.0 API'si donmuş (ADR-0022): `ActionDef`'e alan, `Ref`'e üye eklenemez.

## Karar
**1. Tanım.** `offlineQueue(key:, actions: [addTodo.queued(id:, codec:), ...])` bir `OfflineQueue` döndürür.
- `queued` bir `ActionDef` extension'ı. Action'ı argüman alan bir fonksiyon olsaydı, liste bağlamı argüman tipini `Object?` olarak çıkarırdı ve codec fonksiyonları tipsiz kalırdı (denendi). Extension'da tip action'dan gelir.
- Kuyruk, oynatabileceği action'ları kimlikleriyle listeler. Böylece yeniden başlatmadan sonra kayıtlar action'larına bağlanır.
- `package:orvo/persist.dart`'tan gelir. Kuyruk `persistStore`'a yazar.

**2. Kuyruğa ekleme.** `ref.enqueue(queue, action, argument)` çağrıyı kuyruğun sonuna ekler.
- Döndürdüğü future, kayıt depoya yazılınca tamamlanır; çağrının sunucuya ulaştığını beklemez.
- Kuyrukta olmayan bir action bir `ArgumentError`'dır.

**3. Oynatma.** Kuyruk, çağrıları eklendikleri sırayla, birer birer, `ref.run` ile çalıştırır.
- **Başarı:** çağrı kuyruktan çıkar ve sıradaki başlar.
- **Hata, bağlantı yokken (`online` false):** kuyruk durur, bağlantı gelince devam eder.
- **Hata, bağlantı varken:** kuyruğun `retry` politikası (ADR-0023'ün `RetryPolicy`'si) bir bekleme verirse aynı çağrı o kadar sonra yeniden denenir.
- **Politika vazgeçerse** (deneme sınırı, ya da bir programlama hatası olan `Error`): kuyruk durur, hata `lastError`'da görünür.
  - **Neden durur:** sonraki çağrılar bu çağrıya bağlı olabilir, sırayı bozmamak için atlanmaz.
  - **Devam:** `ref.retryQueue(queue)` aynı çağrıyı yeniden dener. `ref.discardHead(queue)` onu atar ve devam eder.

**4. Ne zaman oynar.**
- kuyruğa bir çağrı eklenince;
- `online` true olunca;
- kuyruk bir container'da ilk kez okunduğunda (önceki oturumdan kalan çağrılar).

Uygulama, bekleyen sayıyı gösteren bir widget'la ya da açılışta bir `read` ile kuyruğu başlatır; rehber bunu yazar. Bağlantı yokken hiçbir çağrı başlatılmaz.

**5. Durum.** `ref.watch(queue.status)` bir `QueueStatus` verir: bekleyen çağrılar (action kimliği ve argümanıyla), oynatılıyor mu, son hata.

**6. En az bir kez.** Bir çağrı ancak başarıyla bittikten sonra kuyruktan çıkar.
- Uygulama, sunucu çağrıyı uyguladıktan sonra ama kuyruk kaydı silinmeden ölürse, çağrı bir sonraki açılışta yeniden gönderilir.
- Bu yüzden kuyruğa giren action'lar tekrar edilebilir olmalı: istemcinin ürettiği bir kimlikle "ekle", "işaretle". Rehber bunu yazar.
- "Tam bir kez" ancak sunucunun bu kimliği tanımasıyla mümkün; istemci tarafında vaat edilmez.

**7. Kalıcılık.**
- Kuyruk `persisted` makinesiyle tek bir anahtar altında saklanır.
- Debounce yok: bir kayıt eklenince ya da çıkınca hemen yazılır. Bağlantı yokken eklenen bir çağrı, uygulama hemen ardından öldürülse de kaybolmamalı.
- Sürüm ve migrasyon `persisted` ile aynı.
- **Eşzamansız depo** (#119): `persisted`'da depo cevap vermeden yazılan değer kazanır. Bu bir ayar için doğru, kuyruk için veri kaybıdır. Kuyruk bu yüzden iki listeyi birleştirir: önce depodakiler, sonra bu oturumda eklenenler.
  - Depo cevap verene kadar hiçbir çağrı başlamaz, hiçbir şey yazılmaz ve `discardHead` bir şey yapmaz: en eski çağrı henüz bilinmiyor.
  - Yeni çağrı `status`'ta hemen görünür. `enqueue`'nun future'ı ise okuma ve yazma bitince tamamlanır.
  - Yazma hata verirse `PersistError` bildirilir ve future yine tamamlanır: çağrı kuyruktadır, çalışır ve bir sonraki değişiklikte yeniden yazılır.
  - Container bu arada kapanırsa birleştirme ve yazma yine yapılır. Aynı depoyu hemen ardından açan container, bu iş bitince okur; yoksa biri diğerinin çağrısını silerdi. Aynı anahtarı aynı anda kullanan iki açık container desteklenmez.
- **Kayıt okunamıyorsa** (#124): `persisted`'da yeni değer okunamayan kaydın yerine geçer. Kuyrukta bu, kullanıcının gönderilmemiş işini siler. Kilitli bir keychain ya da geçici bir G/Ç hatası bir an sonra geçebilir; çözülemeyen bir kaydı da uygulamanın sonraki sürümü okuyabilir. Kuyruk bu yüzden, çalışmayan bir çağrıda (madde 3) ne yapıyorsa onu yapar:
  - Kayıt kuyruğun `retry` politikasıyla yeniden okunur. Politika vazgeçerse kuyruk durur: `isBlocked` true, `lastError` bir `PersistError`. Depo hatası, saklanan listenin çözülememesi ve migrasyon hatası aynı yolu izler. Tek bir çağrının argümanını action'ın codec'i çözemezse bu, o çağrının hatasıdır (madde 3).
  - Bu sürede hiçbir çağrı başlamaz ve hiçbir şey yazılmaz. Yeni çağrılar `status`'ta görünür, `enqueue`'nun future'ı bekler: çağrı henüz depoda değildir.
  - `ref.retryQueue` yeniden okur. Uygulama yeniden görünür olunca duran kuyruk da yeniden okur: kilitli depo çoğunlukla o anda açılmıştır.
  - `ref.discardHead`, okuma yüzünden duran kuyrukta okunamayan kaydı bırakır ve yeni çağrılarla devam eder. Kaydın üstüne yalnızca bu istekle yazılır.
  - Hata, okuma başarılı olana kadar bir kez bildirilir.
  - Container bu durumda kapanırsa ve yeni çağrı varsa kayıt bir kez daha okunur. Yine okunamazsa yeni çağrılar kaybolur ve `enqueue` `DisposedNodeError` ile biter; depodakiler durur.
- **Eşzamansız codec** (#120): sıra, kodlamanın bittiği değil `enqueue`'nun çağrıldığı sıradır. Kodlanamayan çağrı arkasındakileri bekletmez; hatası onu ekleyene gider. Çağrı kuyruğa giremeden container kapanırsa `enqueue` `DisposedNodeError` ile biter.

## Değişmez (INV-47)
**Kuyruk sırayı bozmaz, çağrı kaybetmez, bağlantı yokken göndermez.**
- **Sıra:** çağrılar eklendikleri sırayla ve birer birer çalışır.
- **Kayıp yok:** `enqueue`'nun future'ı tamamlandığında çağrı depodadır. Ancak başarıyla bittikten sonra (ya da `discardHead` ile) kuyruktan çıkar.
- **Bağlantı yokken gönderim yok:** `online` false iken hiçbir çağrı başlamaz.

## Reddedilen seçenekler
- **`action(..., offline: true)`:** `ActionDef`'e alan eklemek gerekir. Kalıcı kimlik ve codec de action tanımını şişirir. Kuyruk ayrı bir tanım olarak hangi action'ların oynatılabileceğini açıkça listeler.
- **Okunamayan kaydı başka bir anahtara taşıyıp devam etmek:** kuyruk durmazdı, ama kullanıcının işi kimsenin bakmadığı bir anahtarda kalırdı ve sonraki çağrılar öncekiler olmadan giderdi. Çözülemeyen tek bir argüman da kuyruğu durdurur; iki durumun kuralı aynı olmalı.
- **Başarısız çağrıyı atlayıp devam etmek:** sonraki çağrılar ona bağlı olabilir (ekle, sonra düzenle). Atlamak sessiz veri kaybı. Kullanıcı `discardHead` ile bilerek atlar.
- **Her action için ayrı kuyruk:** farklı action'lar arasındaki sıra kaybolur (ekle bir kuyrukta, düzenle başka birinde).
- **Tam bir kez vaadi:** istemci, sunucunun bir çağrıyı uygulayıp uygulamadığını, cevap gelmeden ölürse bilemez.

## Doğrulama
- **Birim testleri:** her karar maddesi için; zaman kontrollü, sahte depo ve sahte sunucu ile.
- **Property testi:** rastgele `enqueue`, `online` değişimi, başarı, hata, yeniden başlatma (yeni container, aynı depo) ile INV-47'yi sınar:
  - sunucunun gördüğü çağrı sırası, eklenme sırasının bir öneki (tekrarlarla, en az bir kez);
  - `online` false iken gönderim yok;
  - depodaki kuyruk hiçbir zaman başarıyla bitmemiş bir çağrıyı kaybetmez.
