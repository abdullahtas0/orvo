# ADR-0048: `setData` ve `optimistic(reload: false)`
- Durum: Kabul
- Tarih: 2026-12-22
- Kod: `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner.setData`, `settleLayer`, `setDataOf`), `packages/orvo/lib/src/api/optimistic.dart`
- Dayandığı: [ADR-0023](0023-query.md) (query), [ADR-0026](0026-sayfali-liste.md) (sayfalı liste), [ADR-0027](0027-iyimser-guncelleme.md) ve [ADR-0034](0034-cok-hedefli-optimistic.md) (iyimser güncelleme)
- Kapattığı issue: #76

## Bağlam
Çoğu yazma güncellenmiş nesneyle cevap verir: "okundu işaretle" satırı, "profili güncelle" profili döndürür. Bu cevabı önbellekteki veriye koymanın yolu yoktu:
- `invalidate` uygulamanın zaten elinde olan veri için yeni bir istek atar;
- `optimistic` başarıdan sonra hedefi invalidate eder. `paged` listede yeniden yükleme ilk sayfadan başlar, yani bir satırın onaylanması yüklü diğer sayfaları düşürür.

Riverpod `AsyncNotifier`'da `state = AsyncData(...)`, TanStack Query `setQueryData` ile yapar.

## Karar
1. **`ref.setData(def, (current) => next)`**, `package:orvo/query.dart`'tan. Async bir tanımın verisini yükleme başlatmadan değiştirir; uygulandıysa true döner.
   - **Veri var, yükleme yok:** değer `AsyncData(next)` olur ve `updatedAt` şimdi olur, yani `staleTime`'a göre tazedir. Bekleyen bir invalidate kalkmaz: invalidate edilmiş veri, üzerine yazılsa da bir sonraki tetikleyicide yeniden yüklenir.
   - **Sayfa yüklemesi uçuşta:** değişiklik yerleşmiş bir katman olur, çünkü sayfanın sonucu eski listeden kurulur.
   - **Yükleme uçuşta ve önceki veri var:** değişiklik o yüklemenin sonucuna da uygulanır. Uygulama: üretimi şimdiki çalışma olan yerleşmiş bir iyimser katman (ADR-0027). Sonra başlayan bir yüklemenin verisi gelince kalkar. Önceki veri yerinde değiştirilmez, yoksa değişiklik iki kez uygulanırdı.
   - **Hata ve önceki veri var:** önceki veri güncellenir, değer `AsyncError` kalır.
   - **Veri yok ya da tanım hiç oluşturulmamış:** hiçbir şey olmaz, false döner. Tanım oluşturulmaz.
   - Bir `derived` içinde çağrı, diğer yazmalar gibi OV003 fırlatır.
2. **`optimistic(..., reload: false)`** ve **`optimisticAll(..., reload: false)`.** İstek başarılı olunca değişiklik sunucu verisine işlenir ve hedef yeniden yüklenmez. Katman yalnızca en eski bekleyen katmansa ve uçuşta yükleme yoksa veriye katılır; değilse katmanların sırası (INV-44) bozulmasın diye yerleşmiş katman olarak kalır. Yükleme uçuştaysa katman, INV-44'teki gibi sonra başlayan bir yüklemenin verisine kadar kalır. Başarısızlıkta davranış aynıdır: yalnızca o değişiklik geri alınır.

## Değişmezler
- [INV-69](../INVARIANTS.md): `setData` ve `reload: false` yeniden yüklemez ve değişikliği kaybetmez.

## Reddedilenler
- **`optimistic(settle: (current, response) => ...)`.** Daha az genel. Cevabı yerleştirmek `await ref.optimistic(..., reload: false)` ardından `ref.setData(...)` ile yazılabiliyor; `setData` iyimser olmayan yazmalarda da işe yarıyor.
- **Veri yokken `setData`'nın `AsyncData` yazması.** İlk yükleme uçuştayken onun sonucunu ezer ya da ondan ezilir; "veri yoksa uygulanmaz" kuralı açık ve sınanabilir.

## Sonuçlar
- Yeni public API: `QueryData.setData`, `optimistic(reload:)`, `optimisticAll(reload:)`.
- `test/query/set_data_test.dart`.
