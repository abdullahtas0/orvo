# 1.x ve sonrası: sürüm planı

Bu doküman 1.0'dan (02.12.2026) sonraki sürümleri planlıyor. Kısa özet [ROADMAP.md](ROADMAP.md)'de; burada her sürümün gerekçesi, kapsamı, yazılacak ADR'ler, değişmezler, testler, benchmark'lar, çıkış kriterleri ve riskler var.

## Planı yöneten kurallar

1. **Yalnızca ekleme.** 1.x'te public API büyür, hiçbir şey kaldırılmaz ya da anlam değiştirmez ([ADR-0022](adr/0022-1.0-api-dondurma.md)). Kırıcı bir ihtiyaç çıkarsa 2.0 listesine yazılır.
2. **Her modül opsiyonel bir import yolu.** `package:orvo/orvo.dart` küçük kalır. Yeni modüller `package:orvo/query.dart` gibi ayrı yollardan gelir. Ana paketin runtime bağımlılıkları değişmez: Flutter SDK, `meta`, `collection`. Platform eklentisi gereken her şey (bağlantı durumu, depolama) bir arayüz olarak tanımlanır ve uygulamayı kullanıcı verir.
3. **Kanıtla başla.** Her modül, rakiplerdeki bir eksikle ya da dogfood'da çıkmış bir ihtiyaçla gerekçelenir ([research/gap-matrix.md](research/gap-matrix.md)). Gerekçesi olmayan özellik plana girmez.
4. **Her sürümün kapısı aynı:**
   - **Tasarım:** modülün ADR'si kabul edilmiş, yeni değişmezleri INVARIANTS.md'de.
   - **Testler:** her değişmez için bir senaryo ve bir property testi. Her biri mutasyonla doğrulanmış (kural bozulunca başarısız oluyor).
   - **Karşılaştırma:** aynı senaryo, en az bir rakip pakette, aynı davranış testiyle (`orvo_benchmarks/test/`).
   - **Benchmark:** modülün en az bir benchmark satırı RESULTS.md'de, ölçüm yöntemiyle. CI'daki benchmark işi bu satırı da koşuyor ve bir oran kapısıyla koruyor.
   - **Dogfood:** orvo news modülü kullanıyor; E2E testleri 6 platformda ve 3 tarayıcıda yeşil.
   - **Doküman:** README'de bir bölüm, bir rehber ve bir tarif. Kod blokları derlenen snippet'lerden geliyor.
5. **Ölçülmeden iddia yok** ([ADR-0013](adr/0013-olcum-kapisi.md)). Rakip yetenekleri kaynak koduyla doğrulanır (`paket@sürüm:dosya:satır`); doğrulanamayan `DOĞRULANAMADI` diye yazılır.

## Sürümler bir bakışta

| Sürüm | Tema | Ana içerik | Gerekçe |
|---|---|---|---|
| **1.0.1** | Yama | Çok sayıda anahtarlı node'u ve dinleyiciyi doğrusal sürede bırakma (`main`'de hazır) | keyed_async benchmark'ı, RESULTS round 4 |
| **1.1** | Sunucu verisi | `query.dart`: staleTime, cache süresi, SWR, dönüşte ve bağlantıda tazeleme, retry/backoff, görünmezken duran polling, invalidation | riverpod #1664 ve #1038; genel amaçlı rakiplerin hiçbirinde dönüşte tazeleme yok (sorgu paketi cached_query'de var, ADR-0023) |
| **1.2** | Listeler ve kalıcılık | `collection.dart` (sayfalama, sonsuz liste, optimistic update); `persist.dart` (Codec, şema sürümü, migrasyon, async codec) | Hiçbirinde sayfalama yok (riverpod #3602); hydrated_bloc'ta migrasyon yok (#4639) ve senkron JSON takılması var (#2639) |
| **1.3** | Süreç ölümü | Android ve iOS'ta `RestorationBucket` ile durum geri yükleme | Beş rakibin hiçbiri desteklemiyor; riverpod reddetti (#1313) |
| **1.4** | Alt ağaç scope'ları | İç içe `OrvoScope` ile alt ağaçta override (ADR-0005) | 1.0 iç içe scope'u reddediyor; eklemek kırıcı değil |
| **1.5** | Zamanda gezinme | DevTools'ta olay kaydı, geri alma ve yeniden oynatma; performans görünümü | bloc'un Transition kaydı ve replay_bloc'u (eşleşmemiz gereken güçlü yan) |
| **Sürekli** | `orvo_lint` | 3 kritik kural: callback'te `watch`, build'de tanım, `cancelSignal` iletmeme | Analyzer'a bağlı olduğu için ayrı paket |

**Sıra kuralı:** `persist`, query cache'in üzerine oturuyor, bu yüzden query'den önce gelemez. Restoration da persist'in Codec'ini kullanıyor, bu yüzden 1.2'den sonra geliyor.

## 1.0.1: yama (02.12.2026'da tamamlandı)

- **İçerik:** `main`'de bekleyen performans düzeltmesi. 10k anahtarı bırakmak 312 ms'den 6.4 ms'ye indi. Gözlemci listesinde swap ve konum indeksi, dinleyiciler için küme, toplu abonelik bırakma.
- **Açık ölçüm:** 10k'dan 20k anahtara izleme 2.2–3.4 kat, yazma 2.7–3.7 kat uzuyor; ikisi de doğrusaldan fazla. Gözlemci listesi değil; bellek baskısı tahmin ediliyor ama ölçülmedi. 1.0.1 öncesi AOT profilleme ile (`tool/aot_profile.sh`) sebep bulunur. Ya düzeltilir ya da sebebiyle RESULTS'a yazılır.
- **Çıkış:** CI yeşil; RESULTS round 4'teki sayılar CI artifact'ıyla tutarlı.

## 1.1: `query.dart`, sunucu verisi

**Durum (02.12.2026): uygulandı, yayın bekliyor.** Kesin tasarım [ADR-0023](adr/0023-query.md)'te; aşağıdaki taslaktan farkları:
- Action'a `invalidates:` parametresi eklenmedi: action gövdesinde `ref.invalidate(...)` aynı işi yapıyor, yeni bir kavram gerektirmiyor.
- Decode offload 1.1'e girmedi. Gerekçesi henüz ölçülmedi; büyük JSON için bir benchmark gösterirse ayrı bir ADR ile gelir.
- Retry'da jitter yok; `RetryPolicy(...)` ile kullanıcı ekleyebilir.
- Kapı:
  - INV-35..38 yazıldı. 23 senaryo testi ve 12.000 tohumluk property taraması var; değişiklikler mutasyonla doğrulandı.
  - 6 davranış testi ve 3 benchmark satırı riverpod, cached_query ve fquery_core'a karşı koşuyor (RESULTS round 5); CI oran kapısı ekli.
  - orvo news `query` kullanıyor.
- Yolda bulunan üç hata düzeltildi:
  1. Bekleyen bir retry, son izleyici gittikten sonra da ağa çıkıyordu (property testi).
  2. Yaratılırken kendini okuyan bir tanım ikinci bir node oluşturuyordu.
  3. 1.0 hatası: yeniden çalışan bir async değer, await'ten sonra izlediği anahtarları bir istek süresince bırakıyordu. Bu yüzden yenilemede her öğe iki kez isteniyordu (dogfood). Bir yenilemede 41 istek (20'si iptal) 21'e indi; `state.dart` 14 satır kısaldı.

**Problem.** Uygulamaların çoğu veriyi bir sunucudan alıyor. Bugün `asyncDerived` ve `family` ile:
- yükleme, iptal ve paylaşım var;
- tazelik, cache süresi ve dönüşte tazeleme yok.

Rakiplerde de yok:
- staleTime/cacheTime riverpod'da yok (#1664, 31 tepki, açık).
- Dönüşte ve bağlantıda tazeleme beş genel amaçlı rakibin hiçbirinde yok; riverpod'da 2021'den beri açık (#1038). Sorgu paketi cached_query'de ikisi de var, fquery'de yok (ADR-0023'te kaynakla).
- Genel amaçlı rakipler arasında retry yalnızca riverpod'da var. Eşleşmemiz gereken güçlü yan bu.

**Kapsam (taslak, ADR-0023'te kesinleşir):**
- `query((ref, key) => fetch(...), staleTime:, cacheTime:)`. `family` gibi anahtarlı; her anahtar paylaşılan, iptal edilebilir tek bir istek.
- **Tazelik:** `staleTime` dolmuş veri, izlendiğinde arka planda yeniden yüklenir (stale-while-revalidate). Ekranda eski veri kalır (INV-30 zaten bunu sağlıyor).
- **Cache süresi:** kimsenin izlemediği bir anahtar, 1.0'daki gibi hemen değil, `cacheTime` kadar bekledikten sonra bırakılır. 1.0'daki bırakma mekanizmasının (INV-34) süreli hâli.
- **Dönüşte tazeleme:** uygulama görünür olduğunda (`appLifecycle`) bayatlamış ve izlenen sorgular tazelenir. Bu, rakiplerde olmayan "yaşam döngüsüne duyarlı async".
- **Bağlantıda tazeleme:** orvo bağlantı eklentisine bağımlı olamaz. Bir `Connectivity` arayüzü tanımlanır, kullanıcı `connectivity_plus` gibi bir paketle bağlar. Bağlantı gelince bayat sorgular tazelenir.
- **Polling:** `refetchInterval`. Uygulama görünmezken durur, dönünce kaldığı yerden devam eder.
- **Retry:** üstel backoff ve jitter; neyin yeniden deneneceğini kullanıcı seçebilir. Davranışı riverpod'unkiyle karşılaştırılır.
- **Invalidation:**
  - `invalidate(query)` bütün anahtarları, `invalidate(query(key))` tek anahtarı bayat yapar.
  - Action'larla birleşir: `action(..., invalidates: [todos])`. Bir yazma bittiğinde ilgili sorgular tazelenir.
- **Decode offload:** büyük JSON'u native'de isolate'te, web'de ana thread'de çözer (ADR-0016'daki `Offloader` burada public olur).

**Değişmezler (taslak):**
- **INV-35:** aynı anahtar için aynı anda tek istek uçuşta.
- **INV-36:** `staleTime` dolmamış veri ağ isteği tetiklemez.
- **INV-37:** görünmezken polling ve retry zamanlayıcıları ilerlemez.
- **INV-38:** invalidation izlenen her anahtarın yeniden yüklenmesiyle, izlenmeyenlerin bayat işaretlenmesiyle sonuçlanır.

Hepsi sahte saat (`FakeClock`) ve `simulateLifecycle` ile property testine uygun.

**Karşılaştırma:** aynı senaryolar (cache hit, SWR, retry, dönüşte tazeleme, dedupe) riverpod 3.5.0, `cached_query` 3.7.1 ve `fquery` 3.1.0 ile. İki paketin yetenekleri kaynak kodundan doğrulandı (ADR-0023, 02.12.2026).

**Benchmark satırları:**
- 10k anahtar için cache hit okuma süresi;
- aynı anahtara 1000 eşzamanlı istekte gerçekleşen ağ çağrısı sayısı (hedef: 1);
- invalidation sonrası 1000 izlenen anahtarın tazelenme süresi.

**Dogfood:** orvo news'ün elle yazılmış bayatlık kontrolü (`feedNeedsReload`, `staleAfter`) ve `itemsEpoch` mekanizması `query` ile değiştirilir. Fark ölçülür: kod satırı ve istek sayısı.

**Riskler:**
- staleTime ile cacheTime'ın etkileşimi karışık; TanStack Query'nin kavramları referans alınır, ama tanımlar orvo'nun kendi değişmezleriyle yazılır.
- Retry ile iptalin etkileşimi: iptal edilen bir istek yeniden denenmemeli.

## 1.2: `collection.dart` ve `persist.dart`

### Çekirdek v3: bağlantı nesneleri (ADR-0025)
- **Rakipler (kullanıcı kararı, 03.12.2026):** riverpod, bloc, mobx, provider. alien_signals gibi yalın sinyal kütüphaneleri hedef değil. 02.12.2026'daki "önce en hızlıyı geç" hedefinin yerini aldı.
- **Kapsam:** ADR-0024'ün bellek, zincir ve node oluşturma gerilemelerini kapatmak. Bağımlılıklar liste yerine çift yönlü bağlantı nesneleriyle tutulur.
- **Durum:** uygulandı; ölçümler RESULTS round 7'de.
- **bloc ve provider (03.12.2026):** Flutter widget benchmark'ına eklendi (RESULTS round 8). Beş kütüphane aynı 1000 hücreli uygulamayı çalıştırıyor.
  - Bütün hücreler ve tek hücre güncellendiğinde fark küçük; kareyi layout belirliyor.
  - Karede 100 ayrı yazmada orvo en düşük süreye sahip: riverpod +%17, provider +%22, bloc 2.2×.

### Listeler

**Durum (03.12.2026):**
- **Sayfalı liste:** `paged` uygulandı (ADR-0026, INV-39, RESULTS round 9). orvo news'in feed'i `paged` ile yazıldı.
- **Öğe kimliği:** liste id tutar, satır öğesini izler. Bu tarif rehberde.
- **Optimistic update yardımcısı:** `ref.optimistic` uygulandı (ADR-0027, INV-44). Sunucu verisinde katman olarak tutulur.

**Problem:**
- Sayfalama beş rakipte de yok; riverpod'un resmi örneğinde bir dispose hatası var (#3602).
- orvo news'te sayfalama elle yazıldı: `shownCount` ve `loadMore`.

**Kapsam:**
- **Sayfalı liste:** `paged((ref, cursor) => fetchPage(cursor))`. İmleç ve ofset destekli; `loadMore`, `refresh`, sona gelindi bilgisi; sayfa başına hata ve yeniden deneme.
- **Öğe kimliği:** listedeki öğe, bir `family` ya da `query` anahtarıyla paylaşılır. Detay sayfasındaki değişiklik listede de görünür.
- **Optimistic update:** yardımcısı, hata olursa geri alır (bugün tarif olarak var).

**Değişmezler:**
- Sayfalar sıralı birleşir.
- Aynı sayfa iki kez istenmez.
- `refresh` eski sayfaları, yeni ilk sayfa gelene kadar ekranda tutar.

**Karşılaştırma:** `infinite_scroll_pagination` 6.0.0 ve riverpod ile elle sayfalama.

**Benchmark:** 10k öğede bir sayfa ekleme maliyeti; tek öğe değişince yeniden çizilen satır sayısı (hedef: 1).

### Kalıcılık ([ADR-0011](adr/0011-persistence-codec.md))

**Durum (03.12.2026):**
- `persisted` uygulandı (ADR-0028, INV-45, RESULTS round 10).
- orvo news'in yer imleri, okundu bilgisi ve teması `persisted` ile yazıldı. Eski anahtarlar sürüm 0 olarak devralındı.
- Offline kuyruk 1.3'e kaldı.

**Problem:**
- hydrated_bloc'ta şema migrasyonu yok (#4639) ve senkron JSON takılmaya yol açıyor (#2639).
- signals'ın `PersistedSignal`'ında sürümleme yok.
- orvo news'te kalıcılık elle yazıldı: `listen` ve `setString`.

**Kapsam:**
- **Tanım:** `persisted(state, key:, codec:, version:, migrate:)`.
- **Codec:** açık bir `Codec<T, String>`. Reflection ve codegen yok (ADR-0003).
- **Şema sürümü** ve sürümden sürüme migrasyon fonksiyonları.
- **Async codec:** büyük değerler offload ile çözülür, ana thread takılmaz.
- **Yazma zamanlaması:** yazmalar debounce edilir. `hidden` geçişinde bekleyen yazma hemen yapılır (INV-24 zaten bunu istiyor).
- **Depolama arayüzü:** `KeyValueStore`. Uygulamayı kullanıcı verir: shared_preferences, hive_ce, güvenli depolama.
- **Offline kuyruk:** bağlantı yokken çalıştırılan action'lar saklanır, bağlantı gelince sırayla yeniden oynatılır. Kapsamı geniş; 1.2'ye sığmazsa 1.3'e kalır.

**Değişmezler:**
- `hidden` sonrası yazılmamış değişiklik kalmaz.
- Migrasyon zinciri her eski sürümü yeni sürüme taşır.
- Codec hatası uygulamayı çökertmez: varsayılan değere düşülür ve hata gözlemciye iletilir (INV-31).

**Karşılaştırma:** hydrated_bloc 11.0.1. Migrasyon senaryosu ve 1 MB'lık değerde ana thread süresi.

**Benchmark:** başlangıçta 1 MB geri yükleme süresi; yazma fırtınasında disk yazma sayısı (debounce).

## 1.3: süreç ölümünden sonra geri yükleme

**Durum (03.12.2026):**
- `restorable` ve `OrvoScope(restorationId:)` uygulandı (ADR-0029, INV-46). Widget testleri `restartAndRestore` ile.
- Android'de gerçek süreç ölümü ile E2E: `example/tool/restore_probe.sh`, sonuç `0 1 2 3`. Async ilk kare yolunu kanıtlıyor; CI'da Android işinde.
- Offline kuyruk: `offlineQueue` uygulandı (ADR-0030, INV-47).

**Problem:** Android ve iOS, arka plandaki uygulamayı öldürüp geri getirebilir. Kullanıcı kaldığı yeri bekler. Beş rakipten hiçbiri bunu desteklemiyor (riverpod #1313 reddedildi, provider #564 2020'den beri açık).

**Kapsam:**
- `state(..., restorable: codec)`.
- **Geri yükleme:** `OrvoScope`, `RestorationManager.rootBucket` ile değerleri geri yükler. `RestorationBucket` widget'sız da kullanılabiliyor (gap-matrix bulgu 4).
- **Sınır:** yalnızca Android ve iOS; web ve masaüstünde Flutter restoration'ı desteklemiyor, orada persist kullanılır. Bu fark platform sözleşmesine yazılır (PLATFORMS.md).

**Test:**
- `flutter_test`'in `restartAndRestore`'u;
- Android'de "Don't keep activities" ile E2E;
- iOS fiziksel cihaz (Apple geliştirici hesabı gerekiyor; şu an süresi dolmuş).

**Karşılaştırma:** yok, rakip desteklemiyor. Bunun yerine Flutter'ın kendi `RestorationMixin`'iyle aynı senaryonun kod miktarı ölçülür.

## 1.4: alt ağaç scope'ları ([ADR-0005](adr/0005-hiyerarsik-scope-ve-ref.md))

**Durum: 1.4.0 olarak yayınlandı (03.12.2026).** Kesin tasarım [ADR-0031](adr/0031-alt-agac-scope.md)'de: bildirim yok, scope hangi tanımı hesaplayacağını bağımlılıkları izleyerek kendisi buluyor.
- **Kapı:**
  - INV-48 ve INV-49 yazıldı. 31 senaryo testi, 7 widget testi, örnek kod için 3 test ve iki property testi var. Property testlerinin oracle'ı her scope için bağımsız bir container.
    - Senkron property testi: dinamik bağımlılıklar, hatalar, bir family, üç seviyeye kadar scope'lar, dinleyiciler, override güncelleme, scope kaldırma.
    - Async property testi: `await` öncesi ve sonrası okumalar, birbirinin `.future`'ını bekleyen tanımlar.
    - İkisi de 50.000'er tohumla tarandı. Değişiklikler mutasyonla doğrulandı.
  - Widget testleri ve örnek kodun testleri var.
- **Property testlerinin bulduğu hatalar** (hepsi senaryo testine çevrildi):
  1. Vekil kendi doğrulaması sırasında yerele dönünce dinleyici yeni değeri duymuyordu.
  2. Yerele dönüş, oluşturulmakta olan bir node'u okuyan async işi hemen başlatıyordu; sahte döngü hatası çıkıyordu.
  3. Scope'un beklediği `.future`, ebeveynin işi override'ı `await`'ten sonra okuyunca ebeveynin sonucuyla tamamlanıyordu.
  4. Varsayılanı hata fırlatan scope'lanmış bir tanım ebeveynde node oluşturamadığı için bağımlılık görünmüyordu.
  5. **1.3.0'da da olan bir hata:** bir `.future` ilk kez okunurken, zamanlanmış başka bir async iş aynı future'ı okursa sahte döngü hatası (OV001) alıyordu. Flutter'ın kare zamanlayıcısı gibi effect'leri erteleyen zamanlayıcılarda oluşuyordu; `main`'de testle tekrarlandı ve düzeltildi.

**Problem:** Bir alt ağaçta bazı tanımları değiştirmek bugün mümkün değil. Örnekler: bir diyalogda farklı bir kullanıcı, bir önizlemede sahte veri. 1.0 iç içe `OrvoScope`'u OV010 ile reddediyor, böylece bu eklenebilir.

**Açık sorular (ADR'de karara bağlanacak):**
- Override edilmemiş bir türetilmiş tanım, override edilmiş bir tanımı okuyorsa hangi scope'ta yaşar?
- Alt scope kaldırılınca hangi node'lar bırakılır?

Riverpod'un "scoped providers" modeli ve sorunları referans alınır.

**Kapı:** iki seviyeli ve üç seviyeli scope'larda, rastgele override kümeleri üzerinde property testi. Oracle: her scope'un kendi bağımsız container'ı.

## 1.5: DevTools'ta zamanda gezinme

**Durum (04.12.2026): uygulandı, yayın bekliyor.** Plan, öneriler incelenerek genişletildi; beş parça, her biri kendi ADR'siyle:
1. Zamanda gezinme ve `history` ([ADR-0032](adr/0032-zamanda-gezinme-ve-history.md), INV-52, INV-53).
2. Query Inspector, hata enjeksiyonu, offline kuyruk gözlemcisi ([ADR-0033](adr/0033-query-inspector.md), INV-54).
3. `ref.optimisticAll` ([ADR-0034](adr/0034-cok-hedefli-optimistic.md), INV-55).
4. "Neden yeniden çizildi?" ve performans görünümü ([ADR-0035](adr/0035-neden-yeniden-cizildi-ve-performans.md)). `GraphEvent` mühürlü olduğu için yeni olay eklenmedi.
5. `ref.listenable`; GoRouter, Dio ve `http` tarifleri ([ADR-0036](adr/0036-listenable-ve-entegrasyonlar.md)). Ayrı adaptör paketleri reddedildi.

Ertelenen: `orvo_lint` ve quick-fix'leri (`StatelessWidget` → `OrvoWidget`, eksik `cancelSignal`) 1.6'ya.

**Problem:**
- bloc her değişikliği Transition olarak kaydediyor ve replay_bloc ile geri alma/yineleme sunuyor (eşleşmemiz gereken güçlü yan).
- orvo'nun gözlemcisi nedenleri zaten kaydediyor, ama geri gitmek mümkün değil.

**Kapsam:**
- **Uzantıda:** kaynak değerlerinin geçmişi; bir olaya tıklayınca o anki değerlerin gösterilmesi; isteğe bağlı olarak o duruma geri dönme (yalnızca debug).
- **Uygulamada:** opt-in bir `history` yardımcısı ile undo/redo.
- **Performans görünümü:** node başına yeniden hesaplama sayısı ve süresi, en sık yeniden çizilen widget'lar.

**Risk:** geri dönme, async işlerin ortasında tutarsızlık yaratabilir. Kapsam, kaynak (`state`) değerleriyle sınırlanır.

## Sürekli işler

- **Benchmark'lar:** her sürümde rakip sürümleri güncellenir; RESULTS'a yeni bir round eklenir; yeni modülün satırı CI kapısına girer. CI artifact'larındaki JSON'dan bir trend tablosu tutulur (sürüm sürüm orvo / preact_signals oranı).
- **Bilinen açıklar:**
  - 20k anahtarda doğrusaldan fazla büyüme (1.0.1);
  - iOS release testi (Apple hesabı yenilenince fiziksel cihazda).
- **Flutter'a katkılar:**
  - **Açık PR'lar:** #197717 (macOS'ta öne getirme), #197748 (TestTextInput). PR sınırı nedeniyle sırada.
  - **#197770:** `integration_test` hata ayrıntıları; düzeltme PR'ı, PR sınırında yer açılınca.
  - **#172006:** `flutter drive --wasm` yedeği; takip.
- **riverpod #4808:** bakıcıya önerilen dar kapsamlı PR'ın takibi.
- **Dogfood:** her modül orvo news'e girer. Uygulamada elle yazılmış bir mekanizma bir modülle değişince fark ölçülür ve dogfood.md'ye yazılır.
- **`orvo_lint`:** `analysis_server_plugin` tabanlı ayrı paket. İlk kurallar:
  - callback içinde `watch` (yerine `read`);
  - `build` içinde tanım oluşturmak (her build'de yeni node);
  - `asyncDerived` içinde `cancelSignal` iletmeden I/O çağırmak (uyarı).

  Her kural, kural metniyle birlikte bir test dosyasıyla gelir.

## 2.0'a aday (yalnızca kanıt olursa)

- Saf Dart çekirdeğin ayrı bir pakete taşınması (`lib/src/core/` zaten Flutter'sız; ADR-0004).
- Form durumu ve router entegrasyonu.
- 1.x'te biriken ve ancak kırıcı değişiklikle düzeltilebilen API sorunları. Her biri bir ADR ile listelenir.
