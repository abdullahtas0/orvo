# ADR-0046: İzlenmeyen async değer çalışmaz, bayatlar
- Durum: Kabul
- Tarih: 2026-12-17
- Kod: `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner._run`, `_deferChange`, `_rerun`, `reloadOnRead`, `onWatched`, `onResumed`, `OrvoContainer.read`, `wakeBeforeWatch`), `packages/orvo/lib/src/flutter/widgets.dart` (`_WidgetRef._onInvalidate`)
- Dayandığı: [ADR-0007](0007-phase-aware-scheduler.md) (okuma bayat değildir), [ADR-0020](0020-async-node-beklemek.md) (yükleme dönemi), [ADR-0023](0023-query.md) (query, INV-36/37), [ADR-0045](0045-gizli-widget-tetiklemez.md) (gizli izleyici)
- Kapattığı issue: #68, #69

## Bağlam
İzlenmeyen bir async değer için iki yarım kural vardı ve ikisi birbirine ters işliyordu.

- **#69, bağımlılık değişikliği.** Async değeri bir effect çalıştırır ve bu effect `Graph.maintain` ile kayıtlıdır. Bu yüzden değer, izleyen kalmasa da bağımlılığı her değiştiğinde hemen yeniden çalışıyordu: istek atıyor, ağır hesap yapıyordu. Aynı durumdaki bir `derived` ise tembeldir.
  - Kapalı ekranların değerleri her yazmada yeniden yükleniyordu.
  - Bir query'de bu INV-37'ye de aykırıydı: izlenmeyen query, bağımlılığı değişince ağa çıkıyordu. `query_test.dart`'taki "a run started otherwise replaces a pending retry" testi bunu kabul ediyordu.
- **#68, `invalidate`.** İzlenmeyen değer yalnızca işaretleniyor, çalışmıyordu.
  - `read(def)` düz bir `AsyncData(eski)` döndürüyordu; değerin bayat olduğunu gösteren hiçbir şey yoktu.
  - Düz `asyncDerived`'de `read(def.future)` de eski sonucu veriyordu. `reloadIfFailed` yalnızca query'ye bakıyordu.
  - Rehberin önerdiği kalıp (yazmadan sonra `invalidate`, sonraki action'da `await ref.read(def.future)`) `Concurrency.queue` ile güncelleme kaybettiriyordu.
- **Ölçerken bulunan iki kusur daha.**
  - Düz `asyncDerived` izlenmezken invalidate edilirse yeniden izlendiğinde de yüklenmiyordu. `onWatched` `options == null`'da dönüyordu ve `info.query` düz async değerde kayıtlı değildi. Rehberdeki "an unwatched one [reloads] when it is watched again" cümlesi düz değer için doğru değildi.
  - İzlenmezken invalidate edilen bir query'yi yeni mount edilen bir widget izlediğinde yükleme o widget'ın kendi build'i içinde başlıyordu. Element o sırada dirty olduğu için `markNeedsBuild` düşüyor, widget yeni veriyi hiç göstermiyordu (1.10.0'da da var).

## Karar
**1. Tek kural (INV-67).** Etkin izleyicisi olmayan bir async değer, bağımlılığı değişince ya da invalidate edilince çalışmaz, bayat işaretlenir. Sonraki şu olaylardan biri onu bir kez çalıştırır:
- okuma (`read(def)`, `read(def.future)`),
- izleme,
- gizli izleyicisinin yeniden görünmesi.

"Etkin" ADR-0045'teki anlamdadır: duraklatılmış (gizli) widget sayılmaz. Bir effect sayılır, başka bir async değerin effect'i de buna dahildir.

**2. Ertelemenin koşulları.** Bir bağımlılık değişikliğinin planladığı çalışma (`refresh`, ilk çalışma ya da retry değil) yalnızca şu koşulların hepsi sağlanınca ertelenir:
- değer `activelyWatched` değil,
- `.future`'ı beklenmiyor (`awaited`),
- değer yüklenmiyor.

Uçuştaki ya da beklenen bir yükleme eskisi gibi baştan başlar. Ertelenen çalışma gövdeyi koşmaz, bağımlılıklarını bırakır ve `_depsStale` işaretini koyar. Böylece izlenmeyen değer artık bağımlılıklarını da canlı tutmaz: anahtarlı bağımlılıklar bırakılabilir, query'ler `cacheTime` saymaya başlar.

**3. Uyandırma.**
- **Okuma.** `OrvoContainer.read`, async değerin kendisini ya da future'ını okurken `reloadOnRead` çağırır.
  - Bağımlılığı değişmiş değer yeniden çalışır. Bu bir `refetch` değildir, girdiler değişmiştir.
  - Invalidate edilmiş değer `refresh` edilir. Bu her async değer için geçerlidir, yalnızca query için değil.
  - Hatalı query'nin future okuması eskisi gibi yeniden yükler.
  - Senkron okuma, yeni çalışmayı `catchUp` ile hemen başlatır ve `AsyncLoading(previous: eski)` görür.
  - Türetilmiş hesaplamanın içindeki okuma yazamaz, bu yüzden yüklemeyi başlatmaz.
- **İzleme.** Container'ın ve async ref'in `watch`'u okumadan önce `wakeBeforeWatch` çağırır. Böylece bağımlı değer önce eski sonucu, ardından yenisini görmez. Kök container'daki `_staleAsync` sayacı sıfırken bu çağrı hiçbir şeye bakmaz; olağan yol bundan etkilenmez.
  - Widget'ın `watch`'u uyandırmaz: yükleme o widget'ın kendi build'inde yazardı. Widget `onWatched` ya da `onResumed` ile uyandırır.
  - `onWatched` ve `onResumed` bağımlılığı değişmiş değeri yeniden çalıştırır. Invalidate edilmiş düz async değeri `refresh` eder.
  - Bunun için her runner `info.query` olarak kaydedilir.
- **Kendi build'inde değişen widget.** `_WidgetRef._onInvalidate` widget kendi build'indeyken çağrılırsa yeniden çizimi bir microtask'a bırakır. Bu, query'deki eski hatayı da kapatır.

**4. Zincir.** İzlenmeyen bir async değer başka bir async değeri izliyorsa, ilk değişiklikte üstteki değer bir kez daha çalışır. Alttakinin effect'i hâlâ ona aboneydi ve effect etkin izleyici sayılır. Alttaki değer o değişiklikte erteler ve aboneliği bırakır; sonraki değişikliklerde ikisi de çalışmaz. Graph'a, effect'in yazdığı node'un izlenip izlenmediğine bakan bir yürüyüş eklemek bu tek çalışmayı da önlerdi, ama `isActivelyObserved`'in hızlı yolunu bozardı. Bu yüzden eklenmedi.

## Sonuçlar
- Bu bir davranış değişikliğidir (1.11.0). İzlenmeyen bir değeri okuyup bir bağımlılığını değiştiren ve sonucun kendiliğinden gelmesini bekleyen kod, artık sonucu bir sonraki okumada başlatır. Ekranda gösterilen (izlenen) değerlerde bir şey değişmez.
  - Repodaki testlerden altısı buna dayanıyordu ve izleyerek test edecek şekilde güncellendi: `async_test.dart`'ta 3, `optimistic_test.dart`'ta 1, `query_test.dart`'ta 1 ve orvo_news'in `load` yardımcısı.
- "Reads are never stale" artık izlenmeyen değerler için de geçerli: `invalidate`'ten sonraki okuma yeni yüklemeyi görür.
- staleTime'ı geçmiş ama invalidate edilmemiş bir query okumada yüklenmez. INV-36 aynen kalır.
- Maliyet: her çalışmada bir bayrak, ertelemede `activelyWatched` (gizli izleyici yoksa gözlemci sayısı), izlemede bir sayaç kontrolü. Ölçülmedi, performans iddiası yok ([ADR-0013](0013-olcum-kapisi.md)).

## Reddedilen seçenekler
- **Yalnızca belgelemek (#68'in ikinci seçeneği).** `invalidate` + `read` eski sonucu vermeye devam ederdi; tuzak, belgelenmiş bir tuzak olarak kalırdı.
- **Senkron okumada `AsyncData` ama "bayat" işaretli bir değer.** `AsyncValue`'ya yeni bir alan gerekirdi (API dondurması, [ADR-0022](0022-1.0-api-dondurma.md)), üstelik değeri getiren yükleme yine başlamazdı.
- **Bayat değeri izleyen widget'ın build'inde uyandırmak.** Yükleme widget'ın zaten izlediği node'a kendi build'i sırasında yazar ve bildirim düşer (yukarıdaki query hatası). Uyandırma `onWatched`'a bırakıldı.
