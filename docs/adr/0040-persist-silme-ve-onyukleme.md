# ADR-0040: Kalıcı değeri silmek ve depoyu önceden yüklemek
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/persist.dart`, `packages/orvo/lib/src/api/container.dart` (`_Persister`)
- Dayandığı: [ADR-0028](0028-kalicilik.md) (kalıcılık), INV-45
- Kapattığı issue: #39

## Bağlam
1. **Silme yok.** `PersistStore`'da yalnızca `read` ve `write` var. Kalıcı bir değer "yok" durumuna dönemiyor. Nullable bir değer (`String?` bir kimlik) için null'ı bir işaret metniyle kodlayan özel bir codec gerekiyor.
2. **Async depo ilk karede geç kalıyor.** Async bir depoda (flutter_secure_storage) `read` bir `Future` döner. State `initial` ile başlıyor, kaydedilmiş değer bir an sonra geliyor. İlk kare yanlış dil ya da tema gösteriyor. Kilitli başlaması gereken bir uygulama kilitsiz başlıyor. Uygulama, `runApp`'ten önce bütün anahtarları belleğe okuyan kendi deposunu yazdı.

## Karar
**1. `DeletablePersistStore`:** `PersistStore`'u genişleten ve `delete(key)` ekleyen ayrı bir arayüz. `PersistStore`'a metot eklemek onu uygulayan her depoyu bozardı, bu yüzden ayrı. `MemoryPersistStore` bunu uygular.

**2. `persisted(..., deleteWhenInitial: true)`:** Tanımın hesapladığı ilk değere (geri yüklemeden önceki değere) eşit bir değer yazılınca anahtar silinir.
- Bir sonraki açılışta anahtar yoktur ve değer yine ilk değerdir. Gözlenen değer aynı kalır.
- Codec'ten ilk değeri kodlaması hiç istenmez. `persisted<String?>((ref) => null, ..., deleteWhenInitial: true)` işaret metni gerektirmez.
- Varsayılan `false`. İlk değeri sonraki bir sürümde değişen bir tanımda, kullanıcının bilerek seçtiği eski varsayılan silinirse yeni varsayılana döner. Bu davranış isteğe bağlı olmalı.
- Depo silemiyorsa değer eskisi gibi kodlanıp yazılır.
- Silme bir yazmadır: aynı anahtarın yazmalarıyla aynı sıraya girer (INV-45).

**3. `PreloadedPersistStore`:** `runApp`'ten önce okunmuş değerleri bellekten hemen veren bir depo.
- `PreloadedPersistStore.load(store, states: [...], keys: [...])` anahtarları depodan birlikte okur. `states` kalıcı state'leri alır, anahtar metnini tekrar yazmaya gerek kalmaz. Dinamik anahtarlar (family içindeki `persisted`) `keys` ile verilir.
- Yüklenmiş bir anahtar `read`'de hemen cevaplanır, yoksa null döner. Yüklenmemiş anahtarlar alttaki depodan okunur.
- `write` ve `delete` hem bellek kopyasına hem depoya gider. Alttaki depo silemiyorsa `delete` hata verir ve bu, kaydetme hatası (OV012) olarak raporlanır.
- `PreloadedPersistStore(store, values)` kurucusu, başka yerden okunmuş değerler (`readAll`) için.

## Değişmezler
- **INV-60:** Kalıcı bir state, her açılışta son yazılan değerle başlar, ilk değere dönüş (silme) dahil. Önceden yüklenmiş bir depo üzerinde bu değer ilk okumada oradadır.

## Reddedilenler
- **`await container.persistRestored`:** Node'lar tembel oluşturuluyor. Uygulama başlarken hangi kalıcı state'lerin okunacağını container bilemiyor, bu yüzden beklenecek bir küme yok. Önyükleme, uygulamanın bildiği listeyle bunu açıkça yapıyor.
- **İlk değere eşit her yazmada varsayılan olarak silmek:** Yukarıdaki sürüm değişikliği riski.

## Sonuçlar
- Yeni public API: `DeletablePersistStore`, `PreloadedPersistStore`, `persisted(deleteWhenInitial:)`.
- Rehberde async depolar için önyükleme tarifi var.
