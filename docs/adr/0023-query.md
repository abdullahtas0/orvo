# ADR-0023: `query`: tazelik, cache süresi, tazeleme tetikleyicileri, retry, invalidation
- Durum: Kabul
- Tarih: 2026-12-02

## Bağlam
Uygulamaların çoğu veriyi bir sunucudan alıyor. 1.0'da `asyncDerived` ve `family` ile:
- yükleme, iptal, paylaşım ve önceki veriyi koruma var;
- tazelik, cache süresi ve tazeleme tetikleyicileri yok.

Rakipler ([research/gap-matrix.md](../research/gap-matrix.md)):
- staleTime/cacheTime riverpod'da yok (#1664, açık).
- Dönüşte ve bağlantıda tazeleme beş rakibin hiçbirinde yok (riverpod #1038, 2021'den beri açık).
- Retry riverpod'da var ve varsayılan olarak açık: en fazla 10 deneme, 200 ms'den başlayıp ikiye katlanan, 6.4 s'de sınırlanan bekleme; `Error` alt sınıflarını (programlama hataları) yeniden denemiyor (`riverpod@3.5.0:lib/src/core/provider_container.dart:1057-1071`). Yeniden denenirken yükleme durumu hatayı da taşıyor (`element.dart:812-840`).

Sunucu verisine özel iki paket bu yetenekleri sunuyor (kaynaktan doğrulandı, 02.12.2026):
- **cached_query 3.7.1:** `staleDuration` (varsayılan 4 s), `cacheDuration` (5 dk), `refetchOnResume`, `refetchOnConnection` (uygulamanın verdiği bir akışla), `pollingInterval`, `RetryConfig` (varsayılan kapalı), `invalidateCache` (`lib/src/query_config.dart:33-143`, `lib/src/query_config.dart:199`, `lib/src/query/query_controller.dart:275-296`, `lib/src/cached_query.dart:201`).
  - Retry döngüsü yalnızca sorgu silinince durur; son dinleyici gittikten sonra da ağa çıkar (`lib/src/query/query_controller.dart:258-296`).
  - Ayrı bir `CachedQuery` nesnesi; bayatlık `DateTime.now()` ile hesaplanır, sahte saatle test edilemez (`lib/src/query/query_controller.dart:88`).
- **fquery_core 3.1.0:** `staleDuration` (varsayılan 0), `cacheDuration` (5 dk), `refetchInterval`, sabit aralıklı retry (3 deneme, 1.5 s), `invalidateQueries` (`lib/src/query_cache.dart:43-52`, `lib/src/query_cache.dart:282`).
  - Görünür olma ya da bağlantı tetikleyicisi yok (fquery 3.1.0'da da yok).
  - Bayatlık `DateTime.now()` ile (`lib/src/observer.dart:310`).
  - `freezed`'i (kod üreteci) runtime bağımlılığı olarak listeliyor. Bu yüzden güncel `package:test` (analyzer 13+) ile aynı projede çözülemiyor; karşılaştırma testleri ayrı bir pakette.

Dogfood (orvo news):
- bayatlık elle yazıldı: `feedNeedsReload`, `staleAfter`;
- tazeleme bir sayaçla yapıldı: `itemsEpoch`;
- dönüşte tazeleme bir yaşam döngüsü kancasıyla elle kuruldu.

## Karar
**Tanım.** `query((ref) => fetch(..., cancel: ref.cancelSignal), staleTime:, cacheTime:, retry:, refetchInterval:, refetchOnVisible:, refetchOnReconnect:)` bir `AsyncDerivedDef<T>` döndürür.
- Yeni bir tanım türü yok, sadece seçenekleri olan bir async tanım. `ref.watch`, `.future`, `refresh`, `family`, override ve DevTools değişmeden çalışır.
- Anahtarlı sorgular `family((id) => query(...))` ile yazılır.
- `package:orvo/query.dart`'tan gelir; ana import değişmez.

**Tazelik.**
- Bir sorgunun verisi, son başarılı yüklemeden (`AsyncData.updatedAt`, container saati) `staleTime` geçince bayattır. Varsayılan `Duration.zero`: veri hemen bayatlar, ama yalnızca aşağıdaki tetikleyicilerden biri olursa yeniden yüklenir.
- Bayat veri ekranda kalır, yeniden yükleme arkada yapılır (INV-30).

**Tazeleme tetikleyicileri.** İzlenen ve bayat bir sorgu şu durumlarda yeniden yüklenir:
- **izleyen yokken yeniden izlenince;**
- **uygulama görünür olunca** (`refetchOnVisible`, varsayılan açık; `appLifecycle` üzerinden);
- **bağlantı gelince** (`refetchOnReconnect`, varsayılan açık):
  - `online` tanımı (`state<bool>`, varsayılan `true`) `false`'tan `true`'ya geçince tetiklenir.
  - orvo bağlantı eklentisine bağımlı değil. Uygulama `online`'ı bir eklentiden besler (ör. `connectivity_plus` akışı ile `ref.set(online.to(...))`).

İzlenmeyen bir sorgu hiçbir tetikleyicide ağa çıkmaz.

Bağımlılık değişikliği bir tetikleyici değil, verinin tanımıdır. Bir sorgu `ref.watch` ile okuduğu bir girdi değişince, izlenmese de yeniden yüklenir. Sebebi: okumalar asla bayat değildir (ADR-0007, ADR-0020); eski girdinin verisini göstermek yanlış olur. İzlenmeyen anahtarlı sorgular `cacheTime` sonra zaten bırakılır.

**Polling.**
- `refetchInterval` verilirse sorgu, izlendiği ve uygulama görünür olduğu sürece bu aralıkla yeniden yüklenir.
- Uygulama gizlenince zamanlayıcı durur. Görünür olunca, bayatsa hemen yüklenir, değilse bir aralık sonra.

**Retry.**
- `retry` bir `RetryPolicy`: `RetryPolicy.exponential(...)` ya da `RetryPolicy((retryCount, error) => Duration?)`.
  - Adı `Retry` değil: `package:test` de bir `Retry` export ediyor ve kullanıcıların test dosyalarında çakışıyordu. Bu, ilk derlemede yakalandı.
- Varsayılan: en fazla 3 yeniden deneme, 200 ms'den başlayıp ikiye katlanan, 6.4 s'de sınırlanan bekleme. `Error` alt sınıfları yeniden denenmez. riverpod'dan iki farkı var:
  - 10 değil 3 deneme: kalıcı bir hata kullanıcıya en fazla yaklaşık 1.4 s sonra görünür.
  - Davranış testte kapatılabilir ve değiştirilebilir (`RetryPolicy.none`).
- Yeniden denenirken durum `AsyncLoading`'dir; önceki veriyi, son hatayı (`lastError`) ve deneme sayısını (`retryCount`) taşır. Bu, `AsyncLoading`'e eklenen isteğe bağlı iki alan; mevcut kodu bozmaz.
- Son deneme de başarısız olursa `AsyncError`'a geçilir.
- İptal edilen bir çalışma yeniden denenmez. Bir bağımlılık değişince sayaç sıfırlanır.
- Son izleyici retry beklerken giderse retry iptal edilir; bir sonraki izleyici yüklemeye baştan başlar (aşağıda "İzleyici gidince"). Bu kural property testinde bulundu: zamanlayıcı son izleyici gittikten sonra da ağa çıkıyordu.
- Başka bir sebeple başlayan çalışma (invalidate, bağımlılık değişikliği) bekleyen retry'ın yerini alır.
- Container'ın bir varsayılanı olabilir: `OrvoContainer(retry:)` ve `OrvoScope(retry:)`, kendi politikası olmayan sorgulara uygulanır. Testler için `RetryPolicy.none`. Bu ihtiyaç dogfood'da çıktı: uygulamanın testleri bir isteği bir kez düşürüp hata bekliyordu. riverpod'da da container düzeyinde `retry` var.

**Cache süresi.**
- Kimsenin izlemediği **anahtarlı** bir sorgu hemen değil, `cacheTime` sonra bırakılır (INV-34'ün süreli hâli). Varsayılan 5 dakika.
- Bu sürede yeniden izlenirse bırakılmaz ve tazelik kurallarına göre davranır: taze ise ağa çıkmaz.
- Global sorgular, global tanımlar gibi bırakılmaz.

**İzleyici gidince.**
- Kimse izlemiyorsa ve `future`'ını bekleyen yoksa, süren yükleme ya da bekleyen retry iptal edilir.
- Önceki değer geri gelir (veri varsa veri, yoksa `AsyncIdle`). Bir sonraki izleyici, veri taze olsa bile yeniden yükler.
- Sayfadan çıkmak isteklerini durdurur (INV-34'ün sorgudaki karşılığı).
- Kontrol, anahtar bırakma gibi olayın sonunda yapılır, hemen değil. Aynı olayda yeniden izlenen sorgu etkilenmez.

**Yeniden çalışan bağımlılar.**
- Bir async değer yeniden çalışınca, önceki çalışmanın await'ten sonra izlediği node'lar yeni çalışma bitene kadar izlenmiş sayılır.
- Yeni çalışma onları genelde ancak kendi await'lerinden sonra, bir istek süresi sonra yeniden izliyor. Arada sorgu "izlenmiyor" görünür, yüklemesi iptal edilir ve yeniden istenirdi.
- Bu bir 1.0 hatasıydı: anahtarlı node'lar o süre içinde bırakılıp yeniden yükleniyordu. Dogfood'da bulundu: haber akışını yenilemek her öğeyi iki kez istiyordu (41 istek, 21'e indi).

**Invalidation.**
- `ref.invalidate(def)` (`query.dart`'taki bir extension) bir sorguyu bayat yapar: izleniyorsa hemen yeniden yüklenir, izlenmiyorsa bir sonraki izlemede.
- `ref.invalidate(family)` ailenin bütün anahtarlarına uygulanır.
- Birlikte yeniden yüklenen anahtarlar (aile invalidation'ı, görünür olma, bağlantı) tek bir batch'te başlar. Hepsine bağlı bir değer bir kez yeniden hesaplanır.
- Bir action'ın gövdesinden çağrılır: yazma bitince ilgili sorgular tazelenir.

**Paylaşım.** Aynı anahtar için tek node var (INV-33). Bu yüzden aynı anda gelen istekler tek bir ağ çağrısında birleşir.

## Değişmezler
- **INV-35:** aynı sorgu ve anahtar için aynı anda en fazla bir çalışma uçuşta.
- **INV-36:** taze veri (son başarıdan bu yana `staleTime` geçmemiş, invalidate edilmemiş) hiçbir tetikleyicide ağa çıkmaz.
- **INV-37:** uygulama görünmezken polling yüklemesi başlamaz; izlenmeyen bir sorgu hiçbir tetikleyicide yüklenmez.
- **INV-38:** retry, iptal edilmiş bir çalışmadan sonra yapılmaz ve politikanın verdiği sayıyı aşmaz. Son hata `AsyncError` olarak görünür (INV-31).

## Reddedilen seçenekler
- **Ayrı bir `QueryClient` nesnesi (TanStack Query, `cached_query`):** container zaten o rol. İkinci bir merkez, iki yaşam süresi ve iki override modeli demek.
- **Bağlantı eklentisine bağımlılık:** ana paketin bağımlılık kuralına aykırı (CLAUDE.md). Eklenti uygulamadan `online` tanımına bağlanır.
- **riverpod gibi 10 deneme:** kalıcı bir hatanın görünmesi yaklaşık 30 saniyeye uzar. 3 deneme, bekleme sürelerinin toplamı 1.4 s.

## Doğrulama
- `test/query/query_test.dart` (senaryo) ve `test/query/query_property_test.dart` (INV-35..38, sahte saat ile).
- Karşılaştırma: riverpod 3.5.0, `cached_query` 3.7.1, `fquery_core` 3.1.0 ile aynı altı davranış testi, gerçek zamanla (`orvo_benchmarks/query_compare/test/query_scenarios_test.dart`, workspace dışında: yukarıdaki `freezed` sorunu).
  - Hepsi: eşzamanlı istekleri birleştirme, bayat veride yeniden izlemede yükleme, invalidate.
  - Taze veride yeniden izleme: riverpod yeniden yükler (stale time yok), diğerleri yüklemez.
  - Bağlantı gelince: orvo ve cached_query yükler, riverpod ve fquery'de tetikleyici yok.
  - Son izleyici gittikten sonra bekleyen retry: cached_query ağa çıkmaya devam eder (500 ms'de 4 çağrı), diğerleri çıkmaz.
- Benchmark: 10k anahtarda cache isabeti; 1000 eşzamanlı istekte ağ çağrısı sayısı; invalidation sonrası 1000 izlenen anahtarın tazelenmesi.

## Ek (03.12.2026): başarısız bir sorgunun `future`'ını okumak
- **Bulgu:** `paged`'in dogfood'unda (ADR-0026) bulundu. Başarısız olmuş bir sorgunun `.future`'ını okumak, izleyen olmadıkça yeni bir yükleme başlatmıyordu; eski hatayla tamamlanmış future'ı döndürüyordu. Sayfanın öğelerini okuyan bir liste, hatalı sayfayı yeniden denediğinde aynı hatayı yeniden alıyordu. `await ref.read(todo.future)` yapan bir action da öyle.
- **Karar:** başarısız ya da invalidate edilmiş, yüklenmeyen bir sorgunun `.future`'ı okununca yeni bir yükleme başlar ve okuma onun future'ını döndürür.
  - Taze ve yalnızca bayat veri olduğu gibi döner. INV-36 değişmez.
  - INV-37 de değişmez: okumak bir tetikleyici değil, kodun açık isteği.
  - Türetilmiş bir hesaplamanın içinden okununca yükleme başlatılmaz; oradan yazılamaz.
- **Uygulama:** `refresh` yeni yükleme dönemini istendiği anda açar, iş zamanlayıcıyla sonra çalışsa da. Ardından yapılan bir `.future` okuması yeni sonucu alır.
- **Testler:** `test/query/query_test.dart`, "reading the future" grubu.
