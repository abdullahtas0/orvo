# ADR-0032: Zamanda gezinme (DevTools) ve `history` (undo/redo)
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/src/api/history.dart`, `packages/orvo/lib/history.dart`, `packages/orvo/lib/src/api/container.dart`, `packages/orvo/lib/src/devtools/bridge.dart`, `packages/orvo_devtools_extension/`
- Dayandığı: [ADR-0015](0015-gozlemci-api-cekirdekle-birlikte.md) (gözlemci ve DevTools), [ADR-0022](0022-1.0-api-dondurma.md)

## Bağlam
- **bloc'un güçlü yanı:** her değişiklik bir `Transition` olarak gözlemlenebiliyor; replay_bloc geri alma ve yineleme veriyor. orvo'nun gözlemcisi değişikliklerin nedenini zaten kaydediyor, ama geçmişe dönmek mümkün değil.
- **Gözlemci olayları gerçek değeri taşımıyor:** varsayılan olarak yalnızca tipi (INV-51). Geri dönmek için değerlerin kendisi gerekir.
- **Async işler:** bir sorgunun ortasına dönmek tutarsızlık yaratır. Kaynak gerçek olan `state` değerleridir; hesaplananlar onlardan yeniden çıkar.

## Karar
**1. Kayıt yalnızca `state` yazmaları.** Container, `set` ve `update` ile yapılan her state yazmasını (container, tanım, önceki değer, yeni değer) olarak bir kaydediciye bildirir.
- Kaydedici yalnızca DevTools geçmişi açtığında takılır; yokken maliyet bir null kontrolü.
- Scope'ta yerel bir state, kendi container'ıyla kaydedilir; dönüş o container'a yazılır.

**2. DevTools'ta zamanda gezinme** (yalnızca debug; köprü release'te yok):
- `ext.orvo.history`: son 500 yazma, zaman, tanım ve tarif edilmiş eski/yeni değerle (INV-51 aynen geçerli).
- `ext.orvo.travel?to=<n>`: kaydedilmiş her state'i n. yazmadan hemen sonraki değerine getirir. Değeri, o tanımın n'den önceki son yazmasının yeni değeri; yoksa n'den sonraki ilk yazmasının eski değeri. Yazmalar tek bir `batch`'te yapılır ve geçmişe eklenmez; hesaplanan değerler ve async işler normal kurallarla güncellenir.
- `ext.orvo.travel?to=now`: en son duruma döner. Geçmişteyken uygulama yeni bir state yazarsa, ilerideki kayıtlar silinir ve yeni yazma eklenir (düzenleyicilerdeki geri alma gibi).
- Uzantıda **History** paneli: yazmaların listesi, birine tıklayınca o ana dönme, "şimdiye dön".

**3. Uygulama içi `history`** (`package:orvo/history.dart`):
- `history([title, body], limit: 100)` izlenecek state'leri sayar.
- `ref.undo(h)`, `ref.redo(h)`, `ref.clearHistory(h)`; `h.canUndo` ve `h.canRedo` izlenebilir.
- **Adım:** aynı flush'ta (aynı olayda) değişen state'ler tek adımdır. Bir action'ın senkron yazmaları birlikte geri alınır.
- Geri alma yeni bir adım oluşturmaz; geri almadan sonra yapılan yeni bir değişiklik yineleme yığınını siler.
- Geçmiş, izlenen state'lerin container'ında yaşar (scope'ta override edilmemiş state'ler ebeveynin).

## Değişmezler
- **INV-52 (history):** `undo`, son adımdaki her state'i adımdan önceki değerine; `redo` adımdan sonraki değerine getirir. Herhangi bir undo/redo/yazma dizisinden sonra değerler, aynı işlemleri uygulayan bir model yığınının verdiği değerlerle aynıdır.
- **INV-53 (zamanda gezinme):** n. yazmaya dönünce kaydedilmiş her state, gerçek çalışmada n. yazmadan hemen sonra sahip olduğu değere eşittir; "şimdiye dön" son değerleri geri getirir.

## Sonuçlar
- bloc'un `Transition` kaydı ve replay_bloc'un geri alması karşılanıyor. orvo'da bunun için state'in bir `Bloc` sınıfı olması gerekmiyor: her `state` kaydedilir.
- Async durumlar ve hesaplanan değerler geri sarılmaz, yeniden hesaplanır. Bir query'ye dönmek istek atabilir.
- Kayıt bellekte gerçek değerleri tutar (son 500). Yalnızca debug'da ve DevTools açıkken.
