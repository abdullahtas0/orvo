# ADR-0041: Key'siz query'leri bırakmak, `AsyncLoading.refetch` ve `requireValue`
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/container.dart` (`_scheduleGlobalRelease`, `_AsyncRunner`), `packages/orvo/lib/src/api/async_value.dart`, `packages/orvo/lib/src/api/defs.dart` (`query`)
- Dayandığı: [ADR-0008](0008-asyncvalue-sealed-4-durum.md) (AsyncValue), [ADR-0022](0022-1.0-api-dondurma.md) (API dondurma), [ADR-0023](0023-query.md) (query)
- Kapattığı issue'lar: #41, #46

## Bağlam
**#46:** `query`'nin `cacheTime` parametresi yalnızca family üyelerinde uygulanıyordu. Key'siz bir query, kimse izlemese de container yaşadıkça bellekte kalıyordu. Parametre sessizce yok sayılıyordu. Yalnızca bir ekranda gereken veri (oturum listesi, giriş ekranındaki görseller) uygulama kapanana kadar bellekte duruyordu. riverpod'da `autoDispose` bunları bırakıyor. orvo'da tek yol sahte bir family anahtarıydı.

**#41:** Her yeniden yükleme değeri `AsyncLoading(previous: eski)` yapıyor. riverpod'dan taşınan ekranlar çoğu zaman yalnızca `AsyncData`'yı eşliyor, bu yüzden uygulama öne her gelişte spinner yanıp sönüyordu. Ayrıca iki durum ayırt edilemiyordu:
- aynı girdilerle yenileme (eski liste ekranda kalmalı);
- yeni girdilerle yükleme (yeni filtre: eski liste yanlış, yer tutucu gösterilmeli).

Nullable `T`'de `AsyncLoading(:final valueOrNull?)` deseni de "önceki değer null'dı" ile "ilk yükleme"yi ayırt edemiyordu.

## Karar
**1. İzlenmeyen her query `cacheTime` sonra bırakılır.** Family üyesi olsun olmasın.
- Son izleyici gidince (ya da yalnızca okunmuş, hiç izlenmemiş bir query'de oluşturulunca) query başına bir zamanlayıcı kurulur.
- Süre dolmadan yeniden izlenirse zamanlayıcı iptal edilir. Süre dolunca node'lar ve çalıştırıcı bırakılır. Sonraki okuma yükü baştan başlatır.
- Biri `.future`'ı bekliyorsa yükleme bitene kadar beklenir (INV-32).
- Alt scope'lardaki aracı node'lar da bırakılır. Scope bir sonraki okumada yeni node'u okur.
- `query(..., keepAlive: true)` hiç bırakılmaz, keyed üyelerde de.
- Düz `asyncDerived` query değildir: eskisi gibi tutulur.

Bu bir davranış değişikliği ve ADR-0022 "1.x'te anlam değişmez" diyor. Kullanıcı bunu bilerek seçti. Gerekçe: parametre zaten var ve belgesi onu tanımlıyordu, ama key'siz query'de sessizce yok sayılıyordu. Değişiklikten sonra parametre adının vaat ettiği şeyi yapıyor. CHANGELOG'da açıkça yazılı ve eski davranış `keepAlive: true` ile tek satırda geri alınıyor.

**2. `AsyncLoading.refetch`:** Bu yükleme aynı girdileri yeniden yüklüyorsa `true`. Bu şu tetikleyicileri kapsar: `refresh`, `invalidate`, görünür olma, yeniden bağlanma, yeniden izlenme, polling ve retry. Bunun için önceki verinin olması gerekir. İlk yüklemede ve izlenen bir şey değiştiğinde `false`'tur.
- Yeni bir alt tip değil, bir alandır. Sealed hiyerarşiye tip eklemek kullanıcıların exhaustive `switch`'lerini bozardı.
- Bilinen sınır: aynı flush'ta hem bağımlılık değişip hem `refresh` çağrılırsa `true` olur. Çalıştırıcı, effect'in hangi bağımlılık yüzünden kirlendiğini bilmiyor.

**3. `AsyncValue.requireValue`:** `hasValue` ise değeri döner, değilse `StateError` fırlatır. `valueOrNull!`'dan farkı, nullable `T`'de de doğru olması. `AsyncValue(hasValue: true, :final requireValue)` deseni veriyi ve veriyi koruyan yükleme/hata durumlarını tek kolda eşler.

**4. Doküman:** Göç rehberi ve async rehberi, yalnızca `AsyncData` eşleyen switch'in arka planda yeniden çekmede spinner göstereceğini ve önerilen deseni anlatır. `orvo_lint` için bunu yakalayan bir kural eklenir.

## Değişmezler
- **INV-61:** İzlenmeyen bir query, izlenmediği süre `cacheTime`'a ulaşınca bırakılır ve sonraki izleyici yeni bir yükleme görür. İzlenen ya da `.future`'ı beklenen bir query bırakılmaz. `keepAlive` bir query hiç bırakılmaz.

## Reddedilenler
- **`AsyncValue` ile `AsyncLoading` arasına "değeri var" diye bir sealed üst tip eklemek:** `AsyncLoading` hem değerli hem değersiz olabiliyor. Aynı sınıf iki tipe ayrılamaz, ayırmak da exhaustive switch'leri bozar.
- **`isRefreshing`'in anlamını riverpod'unki gibi daraltmak:** Mevcut kodun anlamını değiştirir.
- **Opt-in bırakma (`keepAlive: false`):** Kullanıcı varsayılan bırakmayı seçti (yukarıdaki gerekçe).

## Sonuçlar
- Yeni public API: `query(keepAlive:)`, `AsyncLoading.refetch`, `AsyncValue.requireValue`.
- DevTools query inspector'ı key'siz query'nin kalan önbellek süresini de gösterir.
