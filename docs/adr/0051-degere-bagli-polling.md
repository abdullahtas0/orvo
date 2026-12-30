# ADR-0051: Değere bağlı polling: `refetchIntervalFor`
- Durum: Kabul
- Tarih: 2026-12-30
- Kod: `packages/orvo/lib/src/api/defs.dart` (`query`), `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner._pollInterval`)
- Dayandığı: [ADR-0023](0023-query.md) (polling), [ADR-0048](0048-setdata-ve-reload-false.md) (`setData`)
- Kapattığı issue: #86

## Bağlam
`query(refetchInterval:)` sabit bir süre. Sonucu bekleyen bir sorgu (ödeme, kimlik kontrolü, dışa aktarma işi) sonuç kesinleştikten sonra da izlendiği sürece istek atıyor. Bugünkü çözüm, polling yapan ikinci bir sorgu ve değeri `setData` ile kopyalayıp izlemeyi bırakan bir dinleyici. Yanlış yazması kolay.

## Karar
**`query(refetchIntervalFor: (value) => ...)`**: sonraki poll'a kadar beklenecek süreyi veriden seçer; null polling'i durdurur.
1. **Ne zaman sorulur.** Her yükleme sonuçlanınca, polling yeniden kurulurken (yeniden izlenme, görünür olma) ve veri yüklemesiz değişince (`setData`, `reload: false`). Son durumda bekleme baştan başlar: veri yeni yüklenmiş sayılır (ADR-0048).
2. **Hangi veriyle sorulur.** Onaylanmış veriyle. İsteği süren bir iyimser değişiklik sayılmaz: geri alınabilir, bu yüzden polling'i durduramaz.
3. **Hata.** Yükleme başarısız olursa korunan veri karar verir. Veri yoksa `refetchInterval` geçerlidir; o da yoksa poll yapılmaz.
4. **Yalnızca zamanlayıcıyı durdurur.** `invalidate`, `refetchOnVisible`, `refetchOnReconnect` ve yeniden izleme eskisi gibi çalışır. Gelen veri yeniden süre verirse polling yeniden başlar.
5. **Fonksiyon hata fırlatırsa** hata zone'a bildirilir ve sonraki veriye kadar poll yapılmaz.

## Değişmezler
- [INV-72](../INVARIANTS.md): onaylanmış veri için null dönen bir sorgu poll ile istek atmaz.

## Reddedilenler
- **`refetchInterval`'ın tipini genişletmek** (`Duration` ya da fonksiyon). Dart'ta birleşim tipi yok; `Object?` tip güvenliğini kaybettirir, tipi değiştirmek 1.x'i bozar (ADR-0022).
- **Fonksiyona `AsyncValue<T>` vermek.** Her çağıran yükleme ve hata durumlarını da ele almak zorunda kalır; istenen karar neredeyse her zaman veriye bağlı.
- **Okuma sayısı ya da toplam süre sınırı** (issue'da "faydalı olur" diye geçiyor). Sayacın ne zaman sıfırlanacağı (yeniden izleme, girdi değişimi, elle `refresh`) belirsiz. Şimdilik eklenmedi; bir başlangıç zamanı taşıyan veri, sınırı bu fonksiyonda kendisi uygulayabilir. İhtiyaç görülürse ayrı ADR.

## Sonuçlar
- Yeni public API: `query(refetchIntervalFor:)`. Vermeyen sorguların davranışı değişmez.
- `test/query/query_test.dart` (`refetchIntervalFor` grubu).
