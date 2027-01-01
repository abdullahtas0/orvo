# Değişmezler (invariants)

Bu kurallar çekirdeğin sözleşmesidir. Her kural bir test kimliğine (`INV-xx`) bağlanır. Her biri en az bir property-based test ve bir senaryo testiyle korunur. Hiçbir değişiklik bu testleri kırarak birleştirilemez.

Bir kural değişecekse önce bir ADR yazılır, sonra test, en son kod değişir.

## Graf ve hesaplama

| ID | Kural |
|---|---|
| INV-01 | **Glitch yok.** Bir okuyucu hiçbir zaman tutarsız bir ara durum görmez. Diamond bağımlılıkta (A→B, A→C, B+C→D) D, A'nın tek bir değişikliği için en fazla bir kez yeniden hesaplanır ve B ile C'nin aynı sürümünü görür. |
| INV-02 | **Tembel ve gereksiz hesaplama yok.** Dinleyicisi olmayan bir türetilmiş node, okunmadıkça hesaplanmaz. Değeri değişmeyen bir bağımlılık, bağımlılarını yeniden hesaplatmaz. |
| INV-03 | **Bağımlılıklar dinamiktir.** Bir hesaplama artık okumadığı node'a bağlı kalmaz. Koşullu dallar değiştiğinde eski bağımlılıklar bırakılır. |
| INV-04 | **Döngü tespit edilir.** Döngüsel bağımlılık sonsuz döngüye ya da kilitlenmeye yol açmaz. Kodlu bir hata (`OV0xx`) fırlatılır ve döngüdeki node'lar hata mesajında listelenir. Node'u oluşturulurken (ilk değerinde ya da ilk çalışmasının senkron kısmında) kendini okuyan bir tanım da döngüdür; ikinci bir node oluşmaz. |
| INV-05 | **Eşitlik sözleşmesi açıktır.** Değişiklik algılama `==` ile yapılır. `List`/`Map`/`Set` referans eşitliği kullanır; bu durum dokümanda ve hata mesajlarında açıkça belirtilir. |

## Zamanlama (scheduler)

| ID | Kural |
|---|---|
| INV-10 | **Build sırasında yan etki yok.** Build/layout fazında tetiklenen yazmalar o frame'i bozmaz. Postframe'e ertelenir ya da kodlu bir hata verir. Hangisi olacağı ADR-0007'de belirlenir. |
| INV-11 | **Bir frame'de bir rebuild.** Bir widget, aynı frame içindeki birden çok değişiklik için en fazla bir kez yeniden çizilir. |
| INV-12 | **Kuyruk her koşulda temizlenir.** Bir hesaplama hata fırlatsa bile scheduler kuyruğu tutarlı kalır (try/finally) ve sonraki flush çalışır. |
| INV-13 | **Kilitlenme yok.** Hiçbir node sırası, scheduler'ı sonsuza kadar bekletemez (riverpod #4808 senaryosu bir regresyon testine dönüşür). |

## Yaşam döngüsü ve bellek

| ID | Kural |
|---|---|
| INV-20 | **Dispose edilmiş hiçbir şey çalışmaz.** Dispose edilmiş bir scope veya node, callback, listener, timer ya da async devamı çalıştırmaz. |
| INV-21 | **Sızıntı yok.** Bir container'da bırakılan (dispose edilen) node'lar bağlantılarını koparır ve hiçbir şey tarafından tutulmaz. Dinleyicisi kalmayan anahtarlı node'lar bırakılır (INV-34). Çekirdek grafta okunan türetilmiş node'lar bağımlılıklarına bağlı kalır ([ADR-0024](adr/0024-cekirdek-v2-hassas-isaretleme.md)). Dispose edilmeden terk edilen bir node kaynaklarıyla birlikte çöp toplanır. |
| INV-22 | **Async sonuç yarışı yok.** Eski bir isteğin sonucu, daha yeni bir isteğin sonucunu ezmez (generation counter, ADR-0010). |
| INV-23 | **Uygulama yaşam döngüsü deterministik.** Arka plana alma, geri dönme ve kapanma olayları her node'a tanımlı bir sırayla iletilir ve testte simüle edilebilir (ADR-0012). |
| INV-24 | **Kaydetme her platformda tetiklenir.** Kalıcılaştırma politikası olan node'lar, `hidden`'a geçişte yazılır. Android, iOS, web, macOS, Windows ve Linux olay sıralarının her biri için test vardır ([PLATFORMS.md](PLATFORMS.md)). |

## Async durum

| ID | Kural |
|---|---|
| INV-30 | **AsyncValue önceki veriyi korur.** Yükleme ve hata durumları, varsa önceki başarılı veriyi taşır. Yenileme sırasında UI boşa düşmez. |
| INV-31 | **Hata kaybolmaz.** Async bir hata ya `AsyncValue.error` olarak görünür ya da gözlemci API'sine iletilir. Sessizce yutulmaz. |
| INV-32 | **`def.future` her zaman sonuçlanır.** Bir yükleme dönemine ait Future, dönemin sonundaki ilk veri ya da hatayla tamamlanır, aradaki çalışmalar iptal edilse bile. Container dispose edilince `DisposedNodeError` ile tamamlanır ([ADR-0020](adr/0020-async-node-beklemek.md)). |
| INV-33 | **Aynı aile ve eşit anahtar tek node'dur.** Bir container'da `story(1)` her çağrıda aynı node'a çözülür ([ADR-0021](adr/0021-anahtarli-tanimlar.md)). |
| INV-34 | **İzlenmeyen anahtarlı node bırakılır.** Hiçbir şeyin izlemediği anahtarlı bir node, o olayın sonunda bırakılır ve async işi iptal edilir. Yükleme dönemi sürerken `future`'ı izlenmeden okunmuşsa dönem bitince bırakılır. Yeniden çalışan bir async değerin önceki çalışmada await'ten sonra izlediği node'lar, yeni çalışma bitene kadar izlenmiş sayılır. Sorgularda bırakma `cacheTime` sonra olur ([ADR-0021](adr/0021-anahtarli-tanimlar.md), [ADR-0023](adr/0023-query.md)). |
| INV-35 | **Bir sorgu anahtarı için tek istek.** Aynı sorgu ve anahtar için aynı anda en fazla bir çalışma uçuştadır ([ADR-0023](adr/0023-query.md)). |
| INV-36 | **Taze veri ağa çıkmaz.** Son başarıdan bu yana `staleTime` geçmemiş ve invalidate edilmemiş bir sorgu hiçbir tetikleyicide (yeniden izleme, görünür olma, bağlantı, polling) yeniden yüklenmez. Bir retry, bayatken başlamış yüklemenin devamıdır ([ADR-0023](adr/0023-query.md)). |
| INV-37 | **İzlenmeyen ya da görünmeyen sorgu tetiklenmez.** İzlenmeyen bir sorgu hiçbir tetikleyicide ve retry'da ağa çıkmaz; zamanı gelen retry bir sonraki izlemeyi bekler. Uygulama görünmezken polling ve tetikleyici yüklemesi başlamaz ([ADR-0023](adr/0023-query.md)). |
| INV-66 | **Gizli widget sorguyu tetiklemez.** Yalnızca `TickerMode`'u kapalı widget'ların izlediği bir sorgu `invalidate`'te, görünür olmada, yeniden bağlanmada ve polling'de ağa çıkmaz, ama bırakılmaz da. Gizliyken `invalidate` edildiyse, izleyicilerinden biri yeniden görününce bir kez yüklenir; edilmediyse görünmek tek başına yükletmez ([ADR-0045](adr/0045-gizli-widget-tetiklemez.md)). |
| INV-67 | **İzlenmeyen async değer çalışmaz, bayatlar.** Etkin izleyicisi olmayan (gizli widget'lar sayılmaz) bir async değer, bağımlılığı değişince ya da `invalidate` edilince çalışmaz, bayat işaretlenir. Bir sonraki okuma (`read(def)`, `read(def.future)`), izleme ya da gizli izleyicinin görünmesi onu bir kez çalıştırır. Okuma bu yeni çalışmayı görür, eski sonucu değil. Uçuştaki ya da `.future`'ı beklenen bir yükleme değişiklikte eskisi gibi baştan başlar. Kimse izlemezken uçuştayken `invalidate` edilen bir yüklemeyi sonraki okuma baştan başlatır, sonucu bayat sayılır ([ADR-0046](adr/0046-izlenmeyen-async-bayatlar.md)). |
| INV-38 | **Retry sınırlıdır.** İptal edilmiş bir çalışmadan sonra retry yapılmaz, retry sayısı politikanın verdiğini aşmaz, son hata `AsyncError` olarak görünür ([ADR-0023](adr/0023-query.md)). |
| INV-39 | **Sayfalı liste tutarlıdır.** Sayfalar istendikleri sırayla birleşir. Aynı anda en fazla bir sayfa yüklemesi yoldadır; aynı imleç hatadan sonraki yeniden deneme dışında iki kez istenmez. Baştan başlamadan (`refresh`, izlenen değer değişimi) önce başlamış bir sayfa yüklemesinin sonucu listeye girmez. `refresh` eski sayfaları yeni ilk sayfa gelene kadar tutar ([ADR-0026](adr/0026-sayfali-liste.md)). |
| INV-44 | **İyimser katmanlar birbirini ezmez.** Görünen değer her an sunucu verisinin üzerine bekleyen iyimser değişikliklerin sırayla uygulanmasıdır. Başarısız bir isteğin değişikliği yalnızca kendisini geri alır. Başarılı bir isteğin değişikliği, ondan sonra başlamış bir yüklemenin verisi gelmeden kalkmaz; izleyeni olmayan hedefte hemen kalkar ([ADR-0027](adr/0027-iyimser-guncelleme.md)). |
| INV-55 | **İyimser işlem ya hep ya hiç.** `optimisticAll`'ın değişiklikleri birlikte görünür ve birlikte geri alınır: istek sürerken her hedefte görünür, başarısız olunca hiçbirinde kalmaz; her hedef INV-44'e uyar ([ADR-0034](adr/0034-cok-hedefli-optimistic.md)). |
| INV-61 | **İzlenmeyen query bırakılır, izlenen bırakılmaz.** İzlenmeyen bir query, izlenmediği süre `cacheTime`'a ulaşınca bırakılır; sonraki izleyici yeni bir yükleme görür. İzlenen ya da `.future`'ı beklenen bir query bırakılmaz; `keepAlive` bir query hiç bırakılmaz ([ADR-0041](adr/0041-query-birakma-ve-refetch.md)). |
| INV-64 | **Query ayarı önce kendi değeridir.** Bir query'nin ayarı kendi verdiği değerdir; vermediyse container'ın `QueryDefaults`'u, o da yoksa `query`'nin varsayılanıdır ([ADR-0044](adr/0044-query-varsayilanlari.md)). |
| INV-56 | **`attempt` ile `runOrThrow` aynı sonucu söyler.** Aynı çağrı dizisinde `ActionDone(v)` olan çağrı `runOrThrow`'da `v` ile biter, `ActionFailed(e)` olan `e` ile fırlar, `ActionSkipped(r)` olan `ActionCancelled(r)` ile fırlar ([ADR-0037](adr/0037-action-ve-ref-ergonomisi.md)). |
| INV-57 | **`reset` geçmişi siler.** `reset`'ten sonra action'ın durumu, yeni bir çalışma başlayana kadar `AsyncIdle`'dır; `reset`'ten önce başlamış çalışmaların sonucu duruma yazılmaz ([ADR-0037](adr/0037-action-ve-ref-ergonomisi.md)). |
| INV-58 | **Widget'ın dinleyicileri widget'ı izler.** Widget dispose edilince hiçbiri çağrılmaz. `build`'de yapılan bir dinleme, build çağrıyı tekrarladıkça her değişiklikte tam bir kez ve son build'in callback'iyle çağrılır; çağrıyı yapmayan bir build'den sonra çağrılmaz ([ADR-0038](adr/0038-stateful-widget-ve-listen.md)). |
| INV-65 | **Dispose'dan sonra widget'ın `ref`'i okur ve yazar, izlemez.** `OrvoState` dispose edildikten sonra, scope'un container'ı yaşadıkça `ref.read`, yazmalar, `ref.run` ve `ref.container` çalışır; `ref.watch` ve `ref.listen` `StateError` atar, sessizce okumaz ya da kapanmayacak bir abonelik açmaz ([ADR-0038](adr/0038-stateful-widget-ve-listen.md)). |
| INV-59 | **Kurulan her şey bir kez bırakılır.** Bir hesaplamanın `onDispose` ile kaydettiği her callback tam bir kez çalışır: yerini yeni bir hesaplama aldığında ya da node gittiğinde. Hesaplama node'un geçerli hesaplamasıyken çalışmaz; container dispose edildikten sonra çalışmamış callback kalmaz ([ADR-0039](adr/0039-ondispose.md)). |
| INV-62 | **Akış izlendiği sürece abonedir.** Bir `stream` tanımı tam olarak izlendiği (ya da ilk olayı beklendiği) sürece abonedir; değeri yürürlükteki aboneliğin son olayıdır, iptal edilmiş bir aboneliğin olayı yansımaz ([ADR-0042](adr/0042-stream.md)). |
| INV-63 | **Seçim yalnızca seçilen parça değişince tetikler.** Bir seçimi izleyen hesaplama tam olarak seçilen parça değişince yeniden çalışır ve her an kaynağın güncel değerinin seçimini görür ([ADR-0043](adr/0043-select.md)). |
| INV-45 | **Kalıcı değer kaybolmaz ve karışmaz.** `hidden`'dan sonra başlamamış yazma kalmaz. Bir anahtarın diske son yazılan değeri onun son değeridir; yazmalar anahtar başına sıralıdır ve başarısız bir yazma bir sonraki değişiklikte, `hidden`'da ya da dispose'da yeniden denenir. Okuma, çözme ya da migrasyon hatası saklı veriyi kullanıcı değeri değiştirmeden ezmez. Migrasyon zinciri her eski sürümü güncel sürüme taşır; eksik adım bir hatadır. Async bir depo cevap vermeden yapılan `update`'ler saklı değere sırayla yeniden uygulanır ve o zamana kadar hiçbir şey kaydedilmez; `set` saklı değeri geçer. Kapanan bir state'in kaydı sürerken aynı anahtarı açan, async okumada o kaydı bekler ve ondan sonra yazar ([ADR-0028](adr/0028-kalicilik.md)). |
| INV-46 | **Geri yüklenen değer ilk karede oradadır; restoration yalnızca desteklenen yerde çalışır.** `OrvoScope(restorationId:)` altında, restoration'ı destekleyen bir platformda bir `restorable` state'in ilk okunuşu saklı değeri verir. Desteklemeyen platformda (web, masaüstü) ya da `restorationId` yokken değer `initial`'dır ve hata yoktur. Okunamayan saklı değerde INV-45'in kuralı geçerlidir ([ADR-0029](adr/0029-surec-olumunden-sonra-geri-yukleme.md)). |
| INV-47 | **Offline kuyruk sırayı bozmaz, çağrı kaybetmez, bağlantı yokken göndermez.** Çağrılar eklendikleri sırayla ve birer birer çalışır; bir çağrı, öncekilerin hepsi başarıyla bitmeden sunucuya gitmez. `enqueue`'nun future'ı tamamlandığında çağrı depodadır ve ancak başarıyla bittikten sonra (ya da `discardHead` ile) kuyruktan çıkar: en az bir kez. Depo eşzamansız okunuyorsa da böyledir: önceki oturumun çağrıları okunmadan hiçbir çağrı başlamaz ve yenileri onların arkasına eklenir. Okunamayan kaydın üstüne yalnızca `discardHead` ile yazılır. `online` false iken hiçbir çağrı başlamaz ([ADR-0030](adr/0030-offline-kuyruk.md)). |
| INV-60 | **Kalıcı değer her açılışta son değerle başlar.** İlk değere dönüş (`deleteWhenInitial` ile silme) dahil, son yazılan değer bir sonraki açılışta okunur; önceden yüklenmiş bir depo üzerinde ilk okumada oradadır ([ADR-0040](adr/0040-persist-silme-ve-onyukleme.md)). |
| INV-69 | **`setData` yeniden yüklemez ve değişikliği kaybetmez.** Verisi olan bir async tanıma `setData` ya da `reload: false` ile başarılı bir iyimser değişiklik yükleme başlatmaz; değişiklik, o an uçuşta olan yüklemenin sonucunda da görünür ve ancak ondan sonra başlamış bir yüklemenin verisiyle kalkar. Verisi olmayan ya da oluşturulmamış tanımda hiçbir şey yapmaz ([ADR-0048](adr/0048-setdata-ve-reload-false.md)). |
| INV-70 | **`keepPrevious: false` iken eski girdinin verisi görünmez.** Böyle bir tanımın izlediği girdi değişince, yeni girdinin ilk verisi gelene kadar hiçbir ara değer (yükleme, retry, hata) önceki veriyi taşımaz. Girdi kimse izlemezken değişse de böyledir: sonradan açılan ya da yeniden görünen bir widget ilk build'inde eski veriyi görmez. Aynı girdilerle yenileme (`refresh`, `invalidate`, retry, tetikleyiciler) veriyi INV-30'daki gibi tutar ([ADR-0049](adr/0049-keepprevious.md)). |
| INV-71 | **Sayfalı listenin ilk sayfası retry edilir, izlenmeyen liste bırakılır.** `paged` listenin ilk sayfası query ile aynı retry politikası sırasıyla (kendi, container, varsayılan) yeniden denenir; `loadMore` otomatik denenmez. İzlenmeyen liste `cacheTime` (kendi, yoksa container'ın `QueryDefaults`'u) sonra bırakılır; `keepAlive` liste bırakılmaz ([ADR-0050](adr/0050-paged-retry-ve-birakma.md)). |
| INV-72 | **Sonucu kesinleşen sorgu poll yapmaz.** `refetchIntervalFor` onaylanmış veri için null dönerse sorgu, veri değişene kadar zamanlayıcıyla istek atmaz; süre dönerse sonraki poll o süre sonradır. İsteği süren bir iyimser değişiklik onaylanmış sayılmaz ([ADR-0051](adr/0051-degere-bagli-polling.md)). |
| INV-73 | **Anahtarlı politika yalnızca kendi anahtarını etkiler.** `concurrencyKey` verilen bir action'da hangi çağrının çalıştığı, beklediği, iptal edildiği ya da yok sayıldığı, her anahtar için ayrı bir action olsaydı olacağı gibidir. İşi biten anahtar için bir şey tutulmaz ([ADR-0053](adr/0053-anahtar-basina-eszamanlilik.md)). |
| INV-74 | **Kuyruktaki çağrının değişikliği hep görünür.** `queued(changes:)` ile bildirilen bir hedefin görünen verisi her an, sunucu verisinin üzerine kuyruktaki çağrıların değişikliklerinin çağrı sırasıyla uygulanmasıdır; hedefin node'u çağrıdan sonra ya da yeniden başlatmadan sonra oluşsa da. `discardHead` yalnızca attığı çağrının değişikliğini kaldırır; başarılı çağrının değişikliği INV-44'e uyar ([ADR-0054](adr/0054-kuyruktaki-cagrinin-degisikligi.md)). |

## Scope

| ID | Kural |
|---|---|
| INV-48 | **Scope doğruluğu.** Bir scope'taki her tanımın değeri, bağımsız bir container'daki değerle aynıdır: o container'da scope'un ve atalarının override'ları geçerlidir, override edilmemiş state'ler scope'un gördüğü değeri taşır. Bir tanım sonradan override'a bağlanırsa (dal değişir, `await` döner) scope bunu, override'sız hesaplanmış bir değeri görmeden önce fark eder ([ADR-0031](adr/0031-alt-agac-scope.md)). |
| INV-49 | **Scope paylaşımı ve belleği.** Override'a bağlı olmayan hesaplanan bir tanım scope'ta yeniden hesaplanmaz; ebeveynin node'u kullanılır. Scope kaldırılınca atalardaki hiçbir node dispose edilmez ve scope'un oluşturduğu hiçbir node canlı kalmaz ([ADR-0031](adr/0031-alt-agac-scope.md)). |

## Platform ve paket

| ID | Kural |
|---|---|
| INV-40 | `lib/src/core/` altındaki hiçbir dosya `package:flutter` import etmez (ADR-0004). |
| INV-41 | Hiçbir public import yolu `dart:io` veya `dart:isolate`'i koşulsuz import etmez. Web ve Wasm derlemesi CI'da doğrulanır. |
| INV-42 | Ana paketin runtime bağımlılıkları yalnızca Flutter SDK, `meta` ve `collection`'dır. `flutter_test`, `package:test` ve `mocktail` runtime bağımlılığı olamaz (flutter_riverpod bu yüzden web uyumsuz sayılıyor). Yeni bağımlılık ADR gerektirir. |
| INV-43 | **Her hedefte aynı test seti.** Çekirdek ve binding testleri VM, Chrome (JS) ve Chrome (Wasm) üzerinde koşar ve geçer. Platforma özgü kod yalnızca `lib/src/platform/` altında, conditional import ile durur (ADR-0017). |

## Gözlemlenebilirlik

| ID | Kural |
|---|---|
| INV-50 | Her node oluşturma, hesaplama, değişiklik, dispose ve action olayı gözlemci API'sinden geçer. Gözlemci yokken bunun maliyeti benchmark'la ölçülür ve sıfıra yakın tutulur. |
| INV-51 | Gözlemci varsayılan olarak değerleri değil, değerlerin özetini taşır. Hassas veri (PII) filtrelenebilir (signals #512). |
| INV-52 | **`history` bir model yığınını izler.** `undo` son adımdaki her state'i adımdan önceki değerine, `redo` sonraki değerine getirir; herhangi bir yazma/undo/redo dizisinden sonra değerler bir model geri alma yığınının verdiği değerlerdir ([ADR-0032](adr/0032-zamanda-gezinme-ve-history.md)). |
| INV-53 | **Zamanda gezinme gerçeği geri getirir.** DevTools'ta n. yazmaya dönünce kaydedilmiş her state, gerçek çalışmada n. yazmadan hemen sonraki değerine eşittir; "şimdiye dön" son değerleri getirir ([ADR-0032](adr/0032-zamanda-gezinme-ve-history.md)). |
| INV-54 | **Hata enjeksiyonu yalnızca bir çalışmayı etkiler.** DevTools'un enjekte ettiği hata ya da gecikme yalnızca bir sonraki çalışmayı değiştirir, async node'un bağımlılıklarını değiştirmez; DevTools'un okuması uygulamada node oluşturmaz ([ADR-0033](adr/0033-query-inspector.md)). |
| INV-68 | **Başarısız async iş gözlemciye bildirilir.** Bir yüklemenin (query, `asyncDerived`, `stream`, `paged` ilk sayfası), `loadMore` sayfasının ya da çağırana hata dönen action'ın her başarısızlığı, tanımın değer düğümü için bir `ComputationFailed` (`source`: `load`, `page`, `action`) üretir; yeniden denenecekse `willRetry` true'dur. İptal edilen ya da yerine yenisi geçen çalışmanın hatası olay üretmez ([ADR-0047](adr/0047-async-hatalar-gozlemcide.md)). |
