# ADR-0049: `keepPrevious: false` ve `AsyncError.refetch`
- Durum: Kabul
- Tarih: 2026-12-22
- Kod: `packages/orvo/lib/src/api/async_value.dart` (`AsyncError.refetch`), `packages/orvo/lib/src/api/defs.dart` (`asyncDerived`, `query`), `packages/orvo/lib/src/api/paged.dart`, `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner._run`)
- Dayandığı: INV-30 (önceki veri korunur), [ADR-0041](0041-query-birakma-ve-refetch.md) (`AsyncLoading.refetch`)
- Kapattığı issue: #77

## Bağlam
Bir async değerin izlediği girdi değişince eski veri, yeni yükleme başarılı olana kadar `previous`'ta kalır; yeni yükleme başarısız olursa da kalır (INV-30). Bir filtre için iyi bir davranış. Ama "bu veri kimin" için değil: hesap değişince önceki hesabın verisi sonraki hesap yüklenirken `valueOrNull`/`requireValue`'da duruyor, yükleme başarısız olursa da duruyor.

`AsyncLoading.refetch` iki tür yüklemeyi ayırıyor, ama:
- her ekran kontrol etmek zorunda ve unutmak normal testte görünmüyor;
- `AsyncError`'da böyle bir bayrak yok;
- async rehberinin "spinner'sız yenileme" için önerdiği kollar eski hesabın verisini gösteriyor.

## Karar
1. **`keepPrevious: false`**, `query`, `asyncDerived` ve `paged` tanımlarında (varsayılan true). False iken yalnızca izlenen bir girdinin değişmesiyle başlayan çalışma önceki veriyi düşürür: değer `AsyncLoading()`, hata olursa `AsyncError(previous: null)` olur. Aynı yüklemenin retry'larında da önceki veri yoktur. `refresh`, `invalidate`, retry ve tetikleyiciler (aynı girdiler) veriyi eskisi gibi tutar. Kimse izlemezken girdisi değişmiş (ADR-0046) bir değerin sonraki `refresh`'i de girdi değişimi sayılır: önceki veriyi düşürür ve `refetch` false olur.
   - **Düzeltme (2026-12-30, #85):** Veri, sonraki yüklemede değil, girdi değiştiği anda düşer: değer `AsyncIdle()` olur. Build sırasında yükleme başlatılamadığı için yeni açılan (ya da yeniden görünen) bir widget ilk karede eski hesabın verisini gösteriyordu.
2. **`AsyncError.refetch`**: hatayı veren çalışma bir yenilemeyse (aynı girdiler) true. `AsyncLoading.refetch`'in karşılığı; `==`'ye dahil.
3. `stream` bu seçeneği almaz. Akışta "girdi değişti" ile "yenile" ayrımı yüklemedeki gibi değil; gerekirse ayrı bir karar.

## Değişmezler
- [INV-70](../INVARIANTS.md): `keepPrevious: false` iken girdi değişiminden sonra eski veri görünmez. INV-30 varsayılan için geçerli kalır.

## Reddedilenler
- **Bağımlılık başına seçenek** (`ref.watch(account, keepPrevious: false)`). Tek tanımda filtre için tut, hesap için düşür ayrımı yapar, ama her `watch` çağrısına yeni bir parametre ve kuralı zor bir birleşim (birden fazla girdi aynı anda değişirse) getirir. İhtiyaç görülürse ayrı ADR.
- **Varsayılanı false yapmak.** INV-30'u ve 1.x davranışını bozar.

## Sonuçlar
- Yeni public API: `query/asyncDerived/paged(keepPrevious:)`, `AsyncError.refetch`.
- `test/api/keep_previous_test.dart`, `test/flutter/keep_previous_widget_test.dart`.
