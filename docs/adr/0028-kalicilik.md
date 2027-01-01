# ADR-0028: `persisted`: kalıcı state, şema sürümü ve migrasyon
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/persist.dart`, `packages/orvo/lib/src/api/persist.dart`, `packages/orvo/lib/src/api/container.dart`
- Değiştirdiği: [ADR-0011](0011-persistence-codec.md) (öneri) bu kararla kapanır

## Bağlam
**Rakipler:**
- hydrated_bloc'ta şema migrasyonu yok (#4639). Paketteki `_migration` depolama biçimini (hive) taşır, state şemasını değil (`hydrated_bloc@11.0.1:lib/src/hydrated_storage.dart:115`). JSON serileştirmesi senkron (`hydrate` içinde `_fromJson`, `:183-184`); büyük state'te takılma yapıyor (#2639).
- signals'ın `PersistedSignal`'ında sürümleme yok.

**Dogfood.** orvo news'te kalıcılık elle yazıldı:
- her state'in `initial`'ı depodan okuyup çözüyor;
- `bindAppServices` her değişiklikte `listen` ile `setString` çağırıyor.

Bu elle yazımda dört eksik var:
- yazmalar debounce edilmiyor;
- `hidden`'da bekleyen yazma yok, ama yazmalar sırasız (async `setString`);
- bozuk veri uygulamayı çökertebilir;
- sürüm anahtar adına gömülmüş (`bookmarks.v1`) ve migrasyon yolu yok.

**Kısıtlar:**
- Codegen ve reflection yok (ADR-0003).
- Ana paket yeni bağımlılık almaz (INV-42); depolama uygulamayı kullanıcı verir.
- Web ve Wasm'da çalışır (`dart:io`, `dart:isolate` yok).
- `GraphEvent` sealed: yeni bir olay türü eklemek kırıcı değişiklik (ADR-0022).

## Karar
**1. Tanım.** `persisted<T>(initial, key:, codec:, version:, migrate:, debounce:)` bir `StateDef<T>` döndürür.
- `ref.set`, `ref.update`, `family`, override ve DevTools değişmeden çalışır.
- `package:orvo/persist.dart`'tan gelir.

**2. Codec.** `PersistCodec<T>`: `encode(T) → FutureOr<String>`, `decode(String) → FutureOr<T>`.
- Async olabilir: büyük değeri çözmek bir isolate'e taşınabilir (Flutter'da `compute`). orvo isolate import etmez; tarif rehberde.
- Hazır codec'ler:
  - `PersistCodec.json(toJson, fromJson)` (`dart:convert`);
  - `PersistCodec.string`;
  - `PersistCodec.enumByName(values)`.

**3. Depo.** `PersistStore` arayüzü: `read(key) → FutureOr<String?>`, `write(key, value) → Future<void>`.
- `persistStore` adında bir state tanımıyla verilir: `persistStore.overrideWithValue(...)`. `query`'nin `online`'ı gibi.
- Override edilmezse ilk kalıcı state okunduğunda öğretici bir hata fırlar (OV010). Sessizce belleğe yazmak üretimde veri kaybettirir.
- Testler için `MemoryPersistStore` vardır.

**4. Biçim ve sürüm.**
- Saklanan metin `orvo:v<sürüm>\n<codec çıktısı>`.
- Başlığı olmayan veri sürüm 0 sayılır. Böylece orvo'dan önce elle yazılmış veri (dogfood'daki gibi) bir migrasyonla devralınır.
- `migrate[n]`, sürüm n'nin metnini n+1'e çevirir. Okunan sürümden güncel sürüme zincirle uygulanır.

**5. Geri yükleme.** Node oluşturulurken depo okunur.
- **Senkron yol:** depo ve codec senkron cevap verirse (shared_preferences'ın cache'li sürümü, hive) ilk değer saklı değerdir. Ekran bir an varsayılanı göstermez.
- **Async yol:** ilk değer `initial`'dır. Okuma bitince değer saklı değerle değiştirilir. Arada yapılan yazmalar korunur (2027-01-01'de değişti, #133):
  - `update`, saklı değere sırayla yeniden uygulanır. Saklı değer gelene kadar hiçbir şey kaydedilmez; gelince sonuç hemen kaydedilir. Fonksiyon iki kez çalışabilir, bu yüzden yan etkisiz olmalıdır (dartdoc ve rehber söyler). Saklı değerde hata fırlatan bir `update` bildirilir ve atlanır; saklı değer ve öbür `update`'ler kalır.
  - `set` saklı değeri geçer ve kaydedilir; ondan sonraki `update`'ler `set` edilen değere uygulanmış olarak kalır.
  - Okuma başarısız olursa 6. madde geçerlidir: hata bildirilir, `update`'ler `initial`'a uygulanmış olarak kalır ve kaydedilir.
  - **Eski karar** her yazmada kullanıcının değerini tutuyordu. `update` için bu değer `initial`'dan hesaplanmıştır: ilk anda sepete ürün eklemek, saklı sepeti tek ürünle değiştiriyordu (örnek mağaza uygulaması buldu).
  - **Yeniden açma (#135):** bir state kapanırken (anahtarlı node bırakılınca, container dispose edilince) başlayan kayıt ya da bekleyen `update` bitmeden aynı anahtar yeniden açılırsa, async okuma onu bekler ve yeni kayıt ondan sonra başlar. Senkron cevap veren depo ve codec beklemez: ilk kare varsayılanı göstermemelidir.
- **Geri yükleme bir yazma değildir:** saklı değer yeniden diske yazılmaz.

**6. Hata.** Depo okuma, çözme ya da migrasyon hatası:
- değeri `initial`'a düşürür;
- hatayı `PersistError(key, cause)` olarak zone'un hata işleyicisine iletir (Flutter'da `PlatformDispatcher.onError`, Crashlytics). `GraphEvent`'e yeni tür eklenemediği için gözlemci olayı değil (INV-31).
- **Saklı veri silinmez:** kullanıcı değeri değiştirene kadar diske yazılmaz. Böylece yeni sürümdeki bir codec hatası eski veriyi hemen ezmez.
- Kayıt (yazma) hatası da aynı yoldan iletilir. Değer kaydedilmemiş sayılır: bir sonraki değişiklikte, `hidden` geçişinde ya da dispose'da yeniden denenir. (Property testi buldu: hata yalnızca bir sonraki değişiklikte yeniden deneniyordu; hemen ardından gelen `hidden` son değeri diske yazmıyordu.)
- Saklı sürüm güncel sürümden büyükse (uygulama geri alınmış) bu da bir hatadır, aynı kural geçerli.

**7. Kaydetme.**
- Her değişiklik `debounce` (varsayılan 300 ms) sonra kaydedilir. Bir yazma fırtınası tek disk yazmasıdır.
- Yazmalar anahtar başına sıralıdır: bir yazma sürerken gelen değer, o bitince yazılır. Diske en son değer en son yazılır.
- `hidden` geçişinde (INV-24) ve container dispose edilince bekleyen yazmalar hemen başlar.
- Anahtarlı bir node bırakılınca (INV-34) bekleyen yazması hemen başlar.

## Değişmez (INV-45)
**Kalıcı değer kaybolmaz ve karışmaz.**
- `hidden`'dan sonra başlamamış yazma kalmaz.
- Bir anahtarın diske son yazılan değeri, onun son değeridir.
- Okuma, çözme ya da migrasyon hatası saklı veriyi kullanıcı değeri değiştirmeden ezmez.
- Migrasyon zinciri her eski sürümü güncel sürüme taşır; eksik adım bir hatadır.

## Reddedilen seçenekler
- **Kalıcılığı bir container seçeneğiyle vermek:** `persistStore` override'ı container API'sini değiştirmeden aynı işi yapar ve testte değiştirmesi kolay.
- **Hata olunca varsayılanı hemen kaydetmek:** yeni sürümdeki bir hata kullanıcının verisini kalıcı olarak siler. hydrated_bloc 11.0.1 varsayılan olarak böyle yapar: `HydrationErrorBehavior.overwrite` ile okunamayan state yerine varsayılan state hemen yazılır. `retain` seçeneği var ama varsayılan değil (`hydrated_bloc@11.0.1:lib/src/hydrated_bloc.dart:9-31`, `:177-203`).
- **JSON zarfı (`{"v":2,"data":"..."}`):** codec çıktısını bir kez daha kaçışlar; 1 MB'lık değerde gereksiz bir kopya. Satır başlığı yeterli.
- **Offline action kuyruğu:** Kapsamı geniş (yeniden oynatma sırası, çakışmalar), 1.3'e kalır.

## Doğrulama
- **Birim testleri:** her karar maddesi için, sahte saat ile (debounce).
- **Property testi (geri yüklemeden önceki yazmalar):** rastgele depo gecikmesi, `update`, `set`, `hidden` ve yeniden açma ile hiçbir `update`'in ve saklı değerin kaybolmadığı.
- **Property testi:** rastgele yazmalar, gecikmeli ve başarısız depo yazmaları, `hidden` ve dispose ile INV-45'in ilk iki maddesini sınar: diskteki son değer son değerdir, `hidden`'dan sonra başlamamış yazma kalmaz.
- **Dogfood:** orvo news'in yer imleri, okundu bilgisi ve teması `persisted` ile yazılır, eski anahtarlar sürüm 0 olarak devralınır.
- **Karşılaştırma:** hydrated_bloc 11.0.1 ile migrasyon senaryosu.
- **Benchmark:** başlangıçta 1 MB geri yükleme süresi; yazma fırtınasında disk yazma sayısı.
