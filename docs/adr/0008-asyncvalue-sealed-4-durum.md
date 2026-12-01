# ADR-0008: AsyncValue: sealed, 4 durum
- Durum: Kabul (0.x P3)
- Tarih: 2026-12-01

## Karar
`AsyncValue<T>` sealed bir sınıf ve 4 alt tipi var:
- `Idle`: henüz başlamamış (manuel tetiklenen işler için)
- `Loading(previous)`
- `Data(value, updatedAt)`
- `Error(error, stackTrace, previous)`

`StackTrace` ve `updatedAt` eşitlik (`==`) hesabına girmez.

## Sonuçlar
- Pattern matching ile exhaustive `switch` mümkün (riverpod #4172'deki istek).
- Önceki veri korunur ([INV-30](../INVARIANTS.md)).

## Açık sorular
- `Idle` gerçekten gerekli mi, yoksa `Action` durumuna mı ait? Dogfood'da netleşecek.
- Yenileme bilgisi (`isRefreshing`/`isReloading`) ayrı alan mı olacak, yoksa `Loading(previous)`'tan mı türetilecek?

## Uygulama (0.x P3, 01.12.2026)
- `lib/src/api/async_value.dart`: sealed `AsyncValue` ve `AsyncIdle`, `AsyncLoading(previous)`, `AsyncData(value, updatedAt)`, `AsyncError(error, stackTrace, previous)`. Yardımcılar: `valueOrNull`, `hasValue`, `isLoading`, `isRefreshing`, `error`. `updatedAt` ve `stackTrace` eşitliğe girmiyor.
- **Açık sorular:**
  - `Idle` tipte duruyor ama `asyncDerived` onu kullanmıyor (iş ilk kullanımda hemen başlıyor). Talep üzerine çalışan işlerde (P4 action) kullanılacak.
  - Yenileme bilgisi ayrı bir alan değil: `isRefreshing`, `AsyncLoading(previous: ...)`'tan türetiliyor.
