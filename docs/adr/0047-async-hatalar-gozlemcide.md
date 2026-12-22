# ADR-0047: Başarısız async iş gözlemciye bildirilir
- Durum: Kabul
- Tarih: 2026-12-22
- Kod: `packages/orvo/lib/src/core/observer.dart` (`ComputationFailed`, `FailureSource`), `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner`, `_ActionRunner._execute`), `packages/orvo/lib/src/devtools/bridge.dart`
- Dayandığı: [ADR-0015](0015-gozlemci-api-cekirdekle-birlikte.md) (gözlemci), [ADR-0023](0023-query.md) (retry), [ADR-0026](0026-sayfali-liste.md) (sayfalı liste)
- Kapattığı issue: #75

## Bağlam
`ComputationFailed` yalnızca graf hesaplaması (bir `derived` ya da effect) fırlatınca gönderiliyordu. Bir query, `asyncDerived` ya da `stream` yüklemesi, bir action gövdesi ya da `loadMore` sayfası başarısız olunca değer `AsyncError` (ya da `loadMoreError`) oluyordu. Gözlemci ise yalnızca türüyle özetlenmiş bir `SourceWritten` görüyordu.

Hata ekranda ele alındığı için `FlutterError.onError`'a ya da zone'a da ulaşmıyor. Riverpod'un `ProviderObserver.providerDidFail`'ini bir `GraphObserver`'a taşıyan uygulama derleniyor, çalışıyor ve çökme servisine hiçbir şey göndermiyordu. ADR-0015 "hata olayları gözlemciden geçer" diyordu; bu async işler için doğru değildi (INV-31'in "gözlemci API'sine iletilir" kısmı da).

## Karar
1. **Aynı olay, yeni alanlar.** `ComputationFailed`'a geriye uyumlu üç alan eklenir:
   - `source`: `FailureSource.computation` (varsayılan), `load`, `page` ya da `action`;
   - `willRetry`: hata bir retry ile yeniden denenecekse true;
   - `retryCount`: bu denemeden önce yapılmış retry sayısı.
2. **Gönderen yollar.** Olayın düğümü tanımın değer düğümüdür (`state`).
   - **load:** query, `asyncDerived` ve `paged` ilk sayfasının yüklemesi başarısız olur. Retry edilecekse de gönderilir (`willRetry: true`); son deneme `willRetry: false` taşır. `stream` hata olayı verir ya da olay vermeden biter.
   - **page:** `loadMore` sayfası başarısız olur.
   - **action:** action gövdesi fırlatır ve hata çağırana döner.
3. **Gönderilmeyenler.** İptal edilmiş ya da yerine yenisi geçmiş bir çalışmanın hatası değerde görünmez, olay da üretmez: girdisi değişen yükleme, yeniden başlayan sayfalı liste, iptal sonucu dönen action.
4. **Gizlilik değişmez.** `sensitive` düğümün olayı `node.sensitive` taşır; DevTools köprüsü hatayı maskeler (INV-51).

## Değişmezler
- [INV-68](../INVARIANTS.md): başarısız async iş gözlemciye bildirilir.

## Reddedilenler
- **Yeni bir event sınıfı (`AsyncFailed`).** `GraphEvent` sealed; yeni bir alt sınıf, kullanıcıların exhaustive `switch`'lerini derleme hatasıyla kırar. Issue'daki repro da zaten `ComputationFailed` bekliyor.
- **Yalnızca son denemeyi bildirmek.** Retry'ları görmek isteyen bir gözlemci (DevTools, log) onları kaybederdi. `willRetry` ile raporlayıcı son denemeyi kendisi seçiyor.

## Sonuçlar
- Yeni public API: `FailureSource`, `ComputationFailed.source`, `.willRetry`, `.retryCount`.
- Davranış değişikliği: mevcut gözlemciler artık async hatalar için de `ComputationFailed` alır; retry'lı query'de deneme başına bir olay.
- `test/core/async_failure_observer_test.dart`.
