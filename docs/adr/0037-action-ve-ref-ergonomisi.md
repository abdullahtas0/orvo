# ADR-0037: Action ve ref ergonomisi (`reset`, `attempt`, `task`, `refresh`, tipli `invalidate`)
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/container.dart`, `packages/orvo/lib/src/api/defs.dart`
- Dayandığı: [ADR-0010](0010-iptal-modeli.md) (action eşzamanlılığı ve iptal), [ADR-0019](0019-tip-guvenli-yazma.md) (tipli yazma), [ADR-0023](0023-query.md) (query ve invalidate)
- Kapattığı issue'lar: #33, #40, #42, #43, #44

## Bağlam
orvo 1.6.0 ile 25 ekranlık bir uygulama yazılınca action ve ref çevresinde beş eksik çıktı:
- **#42:** Bir action'ın durumu container başına tektir ve sıfırlanamaz. A kaydında başarılı olan "iptal et", B kaydını açınca da `AsyncData` görünür. Giriş formundaki önceki hata, ekrana dönünce hâlâ oradadır.
- **#43:** `run` başarısızlıkta da, düşürülen çağrıda da (`Concurrency.drop`) null döner. `runOrThrow` ise çift dokunuşta `ActionCancelled` fırlatır. Her çağrı yerine `try/on ActionCancelled/on Object` yazılıyor.
- **#44:** Argümansız action'lar (çıkış, temizle, yeniden dene) `action<Object?, void>((ref, _) ...)` ve `ref.run(signOut, null)` gerektiriyor.
- **#40:** `refresh` yalnızca `OrvoContainer`'da var, `Ref`'te yok. Aşağı çekip yenilemede `ref.container.refresh(x)` ve ardından `await ref.read(x.future)` gerekiyor.
- **#33:** `invalidate(Object)` her şeyi kabul ediyor. `ref.invalidate(counter)` derleniyor ve çalışma zamanında `ArgumentError` atıyor. Ayrıca `invalidate` için `package:orvo/query.dart` import edilmesi gerekiyor, düz bir `asyncDerived` için bile.

## Karar
Hepsi `Ref` üzerinde extension olarak eklenir, `Ref` arayüzüne üye eklenmez. `Ref`'i kendisi uygulayan kod (mock'lar, test yardımcıları) bozulmaz. `OrvoContainer` da `Ref` olduğu için aynı çağrılar container'da da çalışır.

**1. `ref.reset(action)`:** Action'ın durumunu `AsyncIdle`'a döndürür.
- Süren bir çalışma iptal edilmez. Çağıran sonucunu yine alır, ama sonuç artık duruma yazılmaz (`ActionRef.isCurrent` false olur).
- Eşzamanlılık politikası etkilenmez. `drop` politikasında süren bir çalışma varken yeni çağrı yine düşer.
- Bir scope'ta, action'ı sahiplenen container'ın durumunu sıfırlar. Durumu paylaşan herkes `AsyncIdle` görür.

**2. `ref.attempt(action, argument)`:** Sealed bir `ActionResult<T>` döner:
- `ActionDone(value)`: çalıştı ve bitti.
- `ActionFailed(error, stackTrace)`: çalıştı ve hata verdi. Hata action'ın durumunda da durur.
- `ActionSkipped(reason)`: çalışmadı ya da sonucu bırakıldı. Sebep (`dropped`, `superseded`, `debounced`, `disposed`) `ActionCancelReason`'dur.

`attempt` asla fırlatmaz. `switch` ile üç sonuç da açıkça ele alınır.

**3. `task((ref) async {...})` ve `ref.trigger(task)`:** Argümansız action.
- `task` bir `ActionDef<Null, T>` döner, gövdesi yalnızca `ref` alır.
- `ref.trigger(def)` `run(def, null)` demektir, `triggerOrThrow` ise `runOrThrow`.
- Tip olarak `ActionDef<Null, T>` istenir, `ActionDef<void, T>` değil. Dart'ta generic'ler kovaryanttır: `ActionDef<Note, T>`, `ActionDef<void, T>`'nin alt tipidir. `void` kabul edilseydi `trigger(save)` derlenir ve gövdeye null verirdi. `Null` ile yalnızca argümanı gerçekten null olabilen action'lar kabul edilir.
- Açık argümanlı yol değişmez: `task` ile tanımlanmış bir action `ref.run(def, null)` ile de çalıştırılabilir.

**4. `ref.refresh(def)`:** `Future<AsyncValue<T>>` döner.
- Async tanımı yeniden çalıştırır ve yükleme bitince oluşan değeri verir: başarıda `AsyncData`, hatada `AsyncError`. Asla fırlatmaz.
- `RefreshIndicator(onRefresh: () => ref.refresh(catalog))` doğrudan çalışır. Fırlatmadığı için, sonucu beklenmeyen bir çağrı da yakalanmamış hata üretmez. Hata zaten durumdadır (INV-31).
- `OrvoContainer.refresh` artık aynı `Future`'ı döner. Önceden `void` dönüyordu; dönüş tipini genişletmek çağıranları bozmaz.

**5. Tipli `invalidate`:** Parametre tipi `Object` yerine `Invalidatable` olur.
- `Invalidatable`, `AsyncDerivedDef` ve `Family`'nin uyguladığı sealed bir arayüzdür.
- `ref.invalidate(counter)` (state) ve `ref.invalidate(doubled)` (derived) artık derlenmez.
- Bir `Family` hâlâ kabul edilir. Async olmayan üyeler için `invalidate` bir şey yapmaz, bugünkü gibi.
- `invalidate`, `refresh`, `reset`, `attempt` ve `trigger` hepsi `package:orvo/core.dart` (dolayısıyla `orvo.dart`) ile gelir. `query.dart` aynı extension'ı export etmeye devam eder.

**`invalidate` mi `refresh` mi?**
- `refresh`: şimdi yeniden yükle (aşağı çekip yenileme). İzlenmiyor olsa bile çalışır ve beklenebilir.
- `invalidate`: bayat say. İzleniyorsa hemen, değilse ilk izlendiğinde yeniden yükler. Bir yazmadan sonra "bu veri artık eski" demek içindir (bir action'ın sonu).

## Değişmezler
- **INV-56:** `attempt` ile `runOrThrow` aynı sonucu farklı biçimde verir. Aynı çalıştırma dizisinde `ActionDone(v)` olan çağrı, `runOrThrow`'da `v` ile biter; `ActionFailed(e)` olan, `e` ile fırlar; `ActionSkipped(r)` olan, `ActionCancelled(r)` ile fırlar.
- **INV-57:** `reset`'ten sonra action'ın durumu, yeni bir çalışma başlayana kadar `AsyncIdle`'dır. `reset`'ten önce başlamış çalışmaların sonucu (değer ya da hata) duruma yazılmaz.

## Reddedilenler
- **`run`'ın argümanını isteğe bağlı yapmak** (`[A? argument]`): `ref.run(save)` derlenir ve null'ı `Note` parametresine verir. ADR-0019'un derleme zamanı güvencesini bozar.
- **`ActionDef<void, T>` alan `trigger`:** yukarıdaki kovaryans yüzünden güvenli değil.
- **Action'ları `family` içinde kullanmak** (#42'de önerildi): family üyesi izlenmediği anda bırakılır, süren çalışması iptal olur. Kimse izlemeden çalışan bir action'ın işi yarıda kesilir. Kayıt başına durum gerekirse ekranı açarken `reset` yeterli. Çağıran başına durum için widget kendi `setState`'ini kullanabilir, ya da [ADR-0038](0038-stateful-widget-ve-listen.md)'deki `OrvoState`.
- **`Ref` arayüzüne üye eklemek:** `Ref`'i uygulayan dış kodu bozar. Extension aynı sözdizimini verir.

## Sonuçlar
- Yeni public tipler: `ActionResult`, `ActionDone`, `ActionFailed`, `ActionSkipped`, `Invalidatable`. Yeni fonksiyon: `task`.
- `invalidate`'e `Object` tipinde bir değişken veren kod artık derlenmez. Bugün bu kod ya geçerli bir hedef veriyordu (tip yazılarak düzelir) ya da çalışma zamanında hata atıyordu.
- `orvo_lint`, `task`'ı tanım fabrikası ve iptal edilebilir gövde olarak tanır.

## Ek (2026-12-06, issue #58)
`task` için `ref.attemptTrigger(task)` eklendi: `ref.attempt(task, null)` ile aynı sonucu (`ActionDone`, `ActionFailed`, `ActionSkipped`) döner ve asla throw etmez. `trigger`/`triggerOrThrow` ikilisinin `attempt` karşılığı eksikti. INV-56 (attempt ile runOrThrow aynı sonucu söyler) bunu da kapsar.
