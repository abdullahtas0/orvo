# ADR-0050: `paged` için retry, cacheTime ve keepAlive
- Durum: Kabul
- Tarih: 2026-12-22
- Kod: `packages/orvo/lib/src/api/defs.dart` (`PagedRequest`, `pagedDef`), `packages/orvo/lib/src/api/paged.dart`, `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner`, bırakma)
- Dayandığı: [ADR-0026](0026-sayfali-liste.md) (sayfalı liste), [ADR-0023](0023-query.md) (retry), [ADR-0041](0041-query-birakma-ve-refetch.md) (bırakma), [ADR-0044](0044-query-varsayilanlari.md) (varsayılanlar)
- Kapattığı issue: #78

## Bağlam
`paged` yalnızca `first`, `name` ve `sensitive` alıyordu; container'ın `retry` ve `queryDefaults` ayarları ona uygulanmıyordu.
- **Retry yok.** Tek bir kararsız cevap liste için hata gösteriyor; aynı ekrandaki bir `query` kendiliğinden toparlanıyor.
- **Ara yok.** 1.7'den beri izlenmeyen bir `query` `cacheTime` sonra bırakılıyor. Aile dışındaki bir `paged` liste bütün sayfalarını container ömrü boyunca tutuyor, ailedeki ise kimse izlemeyince hemen bırakılıyor.

ADR-0026 tazelik seçeneklerini, çok sayfalı bayat bir listeyi yeniden yüklemek ayrı bir karar gerektirdiği için dışarıda bırakmıştı. Retry ve bırakma o karara bağlı değil.

## Karar
1. `paged(retry:, cacheTime:, keepAlive:)`.
   - `retry` verilmezse container'ın politikası (`OrvoContainer(retry:)`), o da yoksa `RetryPolicy.exponential()`, query'deki gibi.
   - `cacheTime` verilmezse container'ın `QueryDefaults.cacheTime`'ı (varsayılan 5 dakika).
   - `keepAlive: true` hiç bırakılmaz.
2. **Yalnızca ilk sayfa retry edilir.** `loadMore` hatası `loadMoreError`'da kalır ve tekrar `loadMore` çağrısı aynı sayfayı yeniden dener; otomatik retry yoktur.
3. **Tazelik yok (ADR-0026 değişmedi).** `staleTime`, `refetchInterval`, görünür olma ve yeniden bağlanma tetikleyicileri `paged`'a uygulanmaz.

## Değişmezler
- [INV-71](../INVARIANTS.md): sayfalı listenin ilk sayfası retry edilir, izlenmeyen liste `cacheTime` sonra bırakılır.

## Reddedilenler
- **`paged`'ı bir `query` olarak kaydetmek.** Retry ve bırakmayı bedavaya getirir ama tazelik tetikleyicilerini de getirir; ADR-0026'ya aykırı.
- **`loadMore`'u da retry etmek.** Kullanıcı kaydırınca zaten yeniden deniyor; arka planda kendiliğinden tekrar eden sayfa isteği, liste sonunda sonsuz bir hata döngüsü gibi görünebilir.

## Sonuçlar
- Yeni public API: `paged(retry:, cacheTime:, keepAlive:)`.
- Davranış değişikliği: aile dışındaki bir `paged` liste kimse izlemeyince artık `cacheTime` (5 dakika) sonra bırakılır; ailedeki liste hemen değil `cacheTime` sonra bırakılır. Eskisi için `keepAlive: true` ya da `cacheTime: Duration.zero`. İlk sayfa hatası artık retry edilir; testlerde `testContainer(retry: RetryPolicy.none)`.
- `test/collection/paged_options_test.dart`.
