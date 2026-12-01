# ADR-0008: AsyncValue: sealed, 4 durum
- Durum: Önerildi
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
