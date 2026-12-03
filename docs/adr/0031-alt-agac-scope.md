# ADR-0031: Alt ağaç scope'ları: bağımlılığı izleyen otomatik kapsam
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/src/api/container.dart`, `packages/orvo/lib/src/core/graph.dart`, `packages/orvo/lib/src/flutter/widgets.dart`
- Dayandığı: [ADR-0005](0005-hiyerarsik-scope-ve-ref.md) (açık soruları burada kapanıyor), [ADR-0022](0022-1.0-api-dondurma.md) (OV010), [ADR-0024](0024-cekirdek-v2-hassas-isaretleme.md), [ADR-0025](0025-cekirdek-v3-baglanti-nesneleri.md)

## Bağlam
**Problem.** Uygulamanın bir bölümünde bazı tanımları değiştirmek gerekiyor:
- **Liste öğesi:** her satır kendi öğesini bir tanımdan okur (`currentItem`), satırın altındaki widget'lar öğeyi parametre olarak taşımaz.
- **Diyalog:** başka bir kullanıcının profili, aynı ekran koduyla.
- **Önizleme:** bir ekranın sahte veriyle gösterilmesi.

1.0'da iç içe `OrvoScope` OV010 ile reddediliyor; bu ekleme mevcut uygulamaların davranışını değiştirmeden yapılabilsin diye.

**Zor soru (ADR-0005'ten açık):** override edilmemiş bir hesaplanan tanım, override edilmiş bir tanımı okuyorsa hangi scope'ta yaşar?
- Ebeveynde yaşarsa alt scope yanlış değeri görür.
- Her scope'ta yeniden hesaplanırsa doğru olur ama pahalıdır. Daha kötüsü, scope'a ilgisi olmayan bir `query` her scope'ta yeniden istek atar; ebeveyndeki `invalidate` scope'taki kopyaya ulaşmaz.

**Riverpod'un cevabı: elle bildirim.** Scope'lanabilecek her provider `dependencies:` listesi verir. Bir provider scope'lanmış bir provider'ı okuyorsa onu listesine yazmak zorundadır (`riverpod@3.5.0:lib/src/core/foundation.dart:67-127`).
- Liste eksikse hata yalnızca debug'da, okuma anında bir assert ile yakalanır (`riverpod@3.5.0:lib/src/core/ref.dart:138-178`).
- Lint kuralları (`provider_dependencies`, `scoped_providers_should_specify_dependencies`) yalnızca generator ile çalışıyor (aynı dosya, satır 124-125).
- Listeler bağımlılık değiştikçe elle güncellenir; zincirdeki her provider'a yayılır.

**Kısıtlar:**
- 1.0 API'si donmuş (ADR-0022): `NodeDef`'e alan eklenemez. Bildirim listesi tanıma konamaz.
- Codegen yok (ADR-0003): bağımlılık statik olarak çıkarılamaz.
- Scope kullanmayan uygulama hiçbir maliyet ödememeli (benchmark'lar).

## Karar
**1. API.**
- Widget: iç içe `OrvoScope(overrides: [...], child: ...)` bir alt scope kurar. Kökteki gibi aynı parametre.
- Widget dışı: `container.scope(overrides: [...])` bir alt container döndürür. Çağıran dispose eder; ebeveyn dispose edilince çocukları da gider.
- OV010 artık yalnızca kök parametreleri verilmiş iç içe scope için: `observer`, `describeValue`, `name`, `retry`, `restorationId`. Bunlar grafın ve uygulamanın tamamına ait.

**2. Neyin nerede yaşadığı.**
| Tanım | Override edilmişse | Edilmemişse |
|---|---|---|
| `state` (ve `persisted`, `restorable`) | scope'ta, yerel | ebeveynle paylaşılır; yazma ebeveyne gider |
| `action` | scope'ta, yerel | ebeveynin runner'ı ve durumu paylaşılır; gövde, `run`'ı çağıran scope'un ref'iyle okur ve yazar |
| `derived`, `asyncDerived`, `query`, `paged` | scope'ta, yerel | **bağımlılığını izler:** override edilmiş bir şeye (doğrudan ya da dolaylı) bağlıysa scope'ta yerel, değilse ebeveynle paylaşılır |
| `family` üyeleri | ailenin override'ı scope'taysa yerel | üyenin kendi türüne göre yukarıdaki satırlar |

Paylaşılan bir `query`'nin cache'i, isteği ve `invalidate`'i tektir. Yerel olan, scope'un override'ını görür.

**3. "Bağımlılığını izler" nasıl çalışır.** Bildirim yok; graf zaten kimin neyi okuduğunu biliyor.
- **Vekil:** scope, paylaşılan bir hesaplanan tanım için kendi tarafında küçük bir vekil node tutar. Vekil ebeveynin node'unu okur. Scope'taki her okuyucu vekile bağlanır.
- **Gölgelenen node:** scope'un override ettiği bir tanımın atalardaki node'u (ve ailenin atalardaki üyeleri) "gölgelenen" diye işaretlenir.
- **İlk karar:** scope bir tanımı ilk kez çözerken ebeveynin node'unun bağımlılıklarını aşağı doğru dolaşır. Gölgelenen bir node bulursa tanım baştan yereldir; bulamazsa vekil kurulur.
- **Sonradan değişen bağımlılık:** bağımlılıklar dinamik (INV-03). Paylaşılan bir node sonradan gölgelenen bir node'u okumaya başlayabilir, doğrudan ya da arada önceden hesaplanmış bir node üzerinden.
  - Gölgelenen node'a bağlı olan her node "lekeli" sayılır: lekeli bir node'a yeni bir bağlantı kurulunca okuyucu da lekelenir. Leke kaldırılmaz; fazla leke yalnızca fazladan kontrol demek.
  - Çekirdek, scope varken her yeni bağlantıyı container'a bildirir (`Graph.onLinked`). Bağımlılık lekeliyse container yukarı doğru dolaşır ve yolda bulduğu her vekil için kararı yeniden verir.
  - Vekil yerele dönerse geçersiz kılınır (`DerivedNode.invalidate`). Okuyucular yeniden okuyunca yerel node'u görür. Bildirim, vekilin kendi hesaplaması sırasında gelirse vekil daha dönmeden yerel değeri okur; ara değer görünmez.
- **Tek yön:** yerele dönen bir tanım scope yaşadıkça yerel kalır. Geri paylaşıma dönmek ebeveynde yeniden hesaplama ve async'te yeni bir istek demek; kazancı yok.

**4. Bellek modeli (ADR-0005'in açık sorusu).**
- Scope kaldırılınca yalnızca onun oluşturduğu node'lar gider: yerel node'lar, vekiller, yerel runner'lar, dinleyiciler.
- Ebeveyndeki node'lar kendi kurallarıyla yaşar. Anahtarlı bir üyeyi yalnızca scope izliyorsa, scope gidince ebeveyn onu INV-34'teki gibi bırakır.
- Scope'taki anahtarlı üyeler (yerel ya da vekil) scope'un içinde INV-34 ile bırakılır. Paylaşılan bir query'nin vekili hemen bırakılır; cache süresini ebeveyndeki query tutar.

**5. Override güncelleme.** Widget yeniden kurulunca override'lar güncellenir.
- `overrideWithValue` ile verilen değer değiştiyse (`==`): yerel `state`'e yazılır, yerel `derived` yeniden hesaplanır. Liste satırı başka bir öğeyi gösterdiğinde scope yeniden kurulmaz.
- `overrideWith` fonksiyonları ilk kurulumdaki gibi kalır: her build'de yeni bir closure gelir, karşılaştırılamaz.
- Override edilen tanım kümesi değişemez (`ArgumentError`). Farklı bir küme için scope'a yeni bir `key` verilir.

**6. Maliyet.**
- Scope yokken çekirdekte tek fark: yeni bir bağlantı kurulurken bir null kontrolü (`onLinked`). Mevcut benchmark'larda fark olmadığı ölçülerek gösterilir.
- Scope varken: vekil başına bir node; scope'tan okumada bir atlama; yeni bağlantılarda bir callback; gölgelenen node'lara bağlantı kurulunca yukarı doğru dolaşma.

**7. Uygulamada eklenenler.** Property testlerinin bulduğu durumlar tasarıma şunları ekledi:
- **Gölgelenen tanımın node'u olmayabilir.** Scope'lanan tanımların varsayılanı genelde hata fırlatır; ebeveynde node oluşamaz, bağlantı da kurulamaz. Node oluşturma hata verince, okumayı deneyen hesaplama (`await` sonrasında runner'ın effect'i) kaydedilir. Kayıt yalnızca hata yolunda tutulur, scope olsun olmasın; sonradan kurulan bir scope önceki denemeleri de görür.
- **Yerele dönüş yalnızca işaret koyar.** Yerel node, vekil ilk okunduğunda kurulur. Bildirim bir node oluşturulurken gelebilir; yerel async işi orada başlatmak oluşturulmakta olan tanımı okutup sahte bir döngü hatası verir.
- **Yerele dönmüş vekilin etkin bağımlılığı yerel node'dur.** Vekil yeniden okunana kadar bağlantıları ebeveyni gösterir. Hem yukarı yayılım hem aşağı dolaşma yerel node'u izler.
- **Paylaşılan future sarılır.** Bekleyen taraf future'ı aldıktan sonra ebeveynin işi override'ı `await`'ten sonra okuyabilir. Future tamamlandığında scope yerele dönmüşse yerel sonuç verilir.
- **Oluşturma bir `batch` içinde, kararın okumaları `catchUp`'sız.** Scope varken node oluşturma sırasında effect'ler çalışmaz; scope'un karar için yaptığı okumalar zamanlanmış async işleri çalıştırmaz. İkisi de oluşturulmakta olan bir tanımın yeniden okunmasını önler.
- **`invalidate` hesaplama sırasında da çalışır.** Doğrulaması ya da hesaplaması süren bir node bitmeden bir kez daha hesaplanır; dinleyicilerine haber, hesaplama bitince verilir.

Bu sırada 1.3.0'da da olan bir hata bulundu: bir `.future` ilk kez oluşturulurken `catchUp`, zamanlanmış ve aynı future'ı okuyan bir async işi çalıştırıp sahte bir döngü hatası (OV001) veriyordu. Effect'leri erteleyen zamanlayıcılarda (Flutter'ın kare zamanlayıcısı) oluşuyordu. `test/api/future_creation_test.dart` `main`'de başarısız oluyor, bu dalda geçiyor.

## Değişmezler
- **INV-48 (doğruluk):** scope'taki her tanımın değeri, bağımsız bir oracle container'ındaki değerle aynıdır. Oracle'da scope'un ve atalarının override'ları geçerlidir, override edilmemiş state'ler ebeveynle aynı değeri taşır.
- **INV-49 (paylaşım ve bellek):** override'a bağlı olmayan hesaplanan bir tanım scope'ta yeniden hesaplanmaz; ebeveynin node'u kullanılır. Scope kaldırılınca atalardaki hiçbir node dispose edilmez ve scope'un oluşturduğu hiçbir node canlı kalmaz.

## Sonuçlar
- **Rakiplere göre:** riverpod'daki `dependencies` listeleri yok. Bağımlılık değişince liste güncellemek yok. Eksik liste yüzünden yanlış değer görmek mümkün değil.
- **Kabul edilen bedeller:**
  - Scope'ta ilk kez okunan bir tanım, kararı vermek için ebeveynde hesaplanır. Override'a bağlı çıkarsa ebeveyndeki hesaplama boşa gider; async'te bu bir istek demek. Ebeveynde izlenmeyen bir query'nin isteği ADR-0023'teki kurallarla iptal edilir.
  - Yerele dönüş tek yönlü.
  - Paylaşılan bir action'ın durumu (yükleniyor, hata) scope'lar arasında ortak. Concurrency politikası da ortak: diyalogdaki bir `restart` çalışması kökteki çalışmayı iptal eder.
- **Kapı:** INV-48 ve INV-49 için senaryo testleri. İki ve üç seviyeli scope'larda, rastgele override kümeleri ve rastgele yazmalarla property testi; oracle her scope için bağımsız bir container. Kök benchmark'larında fark yok. Riverpod'un scope'lanmış provider'larıyla satır başına scope benchmark'ı.
