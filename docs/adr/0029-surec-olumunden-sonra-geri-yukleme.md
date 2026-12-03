# ADR-0029: `restorable`: süreç ölümünden sonra geri yükleme
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/restore.dart`, `packages/orvo/lib/src/api/persist.dart`, `packages/orvo/lib/src/flutter/restoration.dart`, `packages/orvo/lib/src/flutter/widgets.dart`
- Dayandığı: [ADR-0012](0012-uygulama-yasam-dongusu-cekirdekte.md), [ADR-0028](0028-kalicilik.md), [PLATFORMS.md §2](../PLATFORMS.md)

## Bağlam
**Problem.** Android ve iOS arka plandaki uygulamayı bellek için öldürür, kullanıcı dönünce yeniden başlatır. Kullanıcı kaldığı yeri bekler: açık sekme, seçili öğe, yazdığı arama.

**Rakipler** ([research/gap-matrix.md](../research/gap-matrix.md)): Beş rakibin hiçbiri desteklemiyor.
- riverpod'un bakıcısı reddetti (#1313).
- provider'da #564 2020'den beri açık.
- hydrated_bloc disk kalıcılığı, restoration değil (#2087).

**Flutter'ın mekanizması** (PLATFORMS.md §2):
- **Bucket:** `RestorationManager.rootBucket` async gelen bir `RestorationBucket`. Widget'sız kullanılabiliyor.
- **İlk kare:** `RootRestorationScope` bucket gelene kadar ilk kareyi erteliyor (`deferFirstFrame`).
- **Platform:** yalnızca Android ve iOS. Web ve masaüstünde `rootBucket` `null`.
- **Bütçe:** Android'de veri Bundle içinde saklanıyor; önerilen üst sınır 50 KB.
- **Ne yazılır:** restoration'a veri değil, kimlik yazılır (sayfa, seçili id, filtre). Asıl veri cache'ten ya da persist'ten gelir.

**Elimizde olan.** ADR-0028'in `persisted` makinesi bu işin çoğunu zaten yapıyor: codec, sürüm, migrasyon, hata kuralları, sıralı yazma, `hidden`'da yazma. Restoration'da farklı olan yalnızca depo ve yazma zamanlaması.

## Karar
**1. Tanım.** `restorable<T>(initial, id:, codec:, version:, migrate:)` bir `StateDef<T>` döndürür.
- `package:orvo/restore.dart`'tan gelir.
- `persisted` ile aynı makineyi kullanır. Farkları:
  - **Depo:** `restorationStore` (Flutter'ın bucket'ı), `persistStore` değil.
  - **Depo yoksa:** web, masaüstü ve testlerde değer `initial`'da kalır. Bu bir hata değil (OV011 yok); restoration orada desteklenmiyor.
  - **Yazma zamanı:** debounce yok. Bucket'a yazmak bellekte bir değişiklik; Flutter bunu karenin sonunda engine'e toplu gönderir.

**2. `OrvoScope(restorationId:)`.** Verilirse scope, bucket'ı bulur:
- yukarıdaki bir `RestorationScope`'unkini;
- ya da `RootRestorationScope` gibi kök bucket'ı async yükler ve gelene kadar ilk kareyi erteler.

Ardından scope:
- bucket'ta `restorationId` adlı bir alt bucket alır;
- onu `restorationStore` olarak container'a koyar;
- çocukları ancak ondan sonra kurar.

Böylece ilk karede okunan her `restorable` değer geri yüklenmiş olarak gelir.

**3. Bütçe.** Debug modda bir anahtarın metni 50 KB'ı geçerse bir uyarı basılır (`debugPrint`), değer yine de yazılır. Restoration'a kimlik yazılmalı; büyük veri persist'e aittir.

**4. Bucket değişimi.** Flutter kök bucket'ı değiştirebilir (örneğin bir geri yüklemeden sonra). Scope yeni alt bucket'ı alır ve depo olarak koyar. Zaten oluşmuş node'lar yeniden okunmaz. Restoration uygulama açılırken bir kez uygulanır; çalışırken gelen yeni bucket yalnızca sonraki yazmaları alır.

**5. Hangi state nereye.**
- **`persisted`:** kullanıcı uygulamayı kapatıp açsa da kalması gerekenler: ayarlar, taslaklar, yer imleri.
- **`restorable`:** OS uygulamayı öldürüp geri getirdiğinde kaldığı yer: sekme, seçili öğe, kaydırma konumu, yazılmakta olan arama.

Kullanıcı uygulamayı kendisi kapatırsa restoration verisi atılır (Flutter'ın davranışı). Rehber bu ayrımı anlatır.

## Değişmez (INV-46)
**Geri yüklenen değer ilk karede oradadır ve restoration yalnızca desteklenen yerde çalışır.**
- `OrvoScope(restorationId:)` altında, restoration'ı destekleyen bir platformda, bir `restorable` state'in ilk okunuşu saklı değeri verir.
- Desteklemeyen platformda (web, masaüstü) ya da scope'ta `restorationId` yokken değer `initial`'dır ve hata yoktur.
- Saklı değer okunamazsa ADR-0028'in kuralı geçerli: `initial`, `PersistError`, veri ezilmez.

## Reddedilen seçenekler
- **`state(..., restorable: codec)`:** plan-1x böyle önermişti. Codec'i ana kütüphaneye taşır, sürüm ve migrasyon seçeneklerini `state`'e ekler. `persisted` ile aynı şekilde ayrı bir tanım daha tutarlı.
- **`RestorationMixin` ile bir widget:** restoration'ı bir widget'ın `State`'ine bağlar. orvo'nun state'i widget'tan bağımsız; bucket widget'sız kullanılabiliyor.
- **Restoration verisini persist deposuna da yazmak:** kullanıcı uygulamayı kendisi kapattığında kaldığı yer geri gelmemeli. İki mekanizma ayrı kalmalı.

## Doğrulama
- **Widget testi:** `flutter_test`'in `tester.restartAndRestore()`'u ile:
  - değer geri gelir;
  - ilk karede oradadır;
  - `restorationId` yokken ve bucket `null` iken `initial` kalır.
- **E2E:** Android emülatörde "Don't keep activities" ile. Süreç ölümü gerçek cihazdakiyle aynı yoldan geçer.
- **iOS gerçek cihaz testi:** Apple geliştirici hesabı gerektiriyor; hesabın süresi dolmuş, şimdilik yapılamıyor. Simülatörde `restartAndRestore` ile test edilir.

**Gerçek cihaz kanıtı (03.12.2026).** `packages/orvo/example/tool/restore_probe.sh` bir Android emülatöründe (API 37) üç kez şunu yapar:
1. uygulamayı açar;
2. arka plana alır;
3. sürecini orada öldürür (`am kill`, Android'in bellek baskısında yaptığı);
4. launcher'dan geri getirir.

Deneme uygulaması (`lib/restore_probe.dart`) ilk build'in gördüğü değeri loga yazar.
- **Sonuç:** `0 1 2 3`.
- **Kontrol 1:** `restorationId` kaldırılınca `0 0 0` oluyor.
- **Kontrol 2:** ilk kareyi bucket'a kadar bekleten kapı kaldırılınca yine `0 0 0` oluyor.
- **Neden gerekli:** widget testinin göremediği async yol böylece kanıtlanıyor; `flutter_test`'in restoration yöneticisi kök bucket'ı her zaman senkron döndürüyor.
- **CI:** deneme, e2e'nin Android işinde örnek uygulamayla çalışır.

**Notlar:**
- "Don't keep activities" (`always_finish_activities`) bu emülatörde activity'yi yok etmedi. Bu yüzden deneme gerçek süreç ölümünü kullanıyor; zaten asıl senaryo o.
- iOS gerçek cihaz testi Apple geliştirici hesabı gerektiriyor (süresi dolmuş).
