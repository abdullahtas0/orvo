# ADR-0034: `ref.optimisticAll`: çok hedefli iyimser işlem
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/optimistic.dart`, `packages/orvo/lib/src/api/container.dart` (`optimisticAllOf`, `OptimisticChange`), `packages/orvo/lib/src/api/paged.dart` (`PagedList.withItems`)
- Dayandığı: [ADR-0027](0027-iyimser-guncelleme.md) (katmanlar, INV-44), [ADR-0026](0026-sayfali-liste.md)

## Bağlam
Gerçek bir "beğen" ya da "sepetten sil" birden çok yeri değiştirir: detay sorgusu, sonsuz listedeki satır, bir sayaç. `ref.optimistic` tek hedef alıyor; üç ayrı çağrı üç ayrı istek ya da elle senkronize edilen katmanlar demek. Hata olunca biri geri alınıp diğerleri kalabilir.

- **TanStack Query:** `onMutate`'te her sorgu için anlık görüntü alınır, `onError`'da her biri elle geri yazılır, çakışan istekler `cancelQueries` ile iptal edilir. Eşzamanlı değişikliklerde biri kaybolabilir (ADR-0027).
- **riverpod ve bloc:** yerleşik bir yardımcı yok.

## Karar
**1. İşlem.** `ref.optimisticAll(changes, request)`: tek istek, birden çok değişiklik.
- Değişiklikler tek bir `batch`'te birlikte görünür.
- İstek başarısız olursa hepsi birlikte geri alınır; başarılı olursa hepsi birlikte yerleşir (her hedef ADR-0027'deki gibi invalidate edilir, katman yeni veri gelince kalkar).
- Her hedef ADR-0027'nin katman kurallarına uyar: çakışan istekleri iptal etmek gerekmez, arada gelen sunucu verisi ezilmez.

**2. Değişiklikler.**
- `def.change(update)`: bir async tanım (`query`, anahtarlı bir üye, `paged`).
- `family.changeEach(update)`: işlem başladığında node'u olan her aile üyesi. Aynı varlık birden çok anahtarda görünüyorsa (her birinin verisinde) tek satırla değişir. Node'u olmayan üye oluşturulmaz; işlemden sonra oluşan üye işleme dahil değildir.
- `PagedList.withItems(update)`: sayfalı listede satırları değiştirir; sayfa, imleç ve yükleme durumu korunur.

**3. Yer.** `package:orvo/query.dart`'tan, `Ref` ve tanım extension'ları olarak (ADR-0022).

## Değişmez
- **INV-55:** bir işlemin değişiklikleri birlikte görünür ve birlikte geri alınır. İstek sürerken her hedefte görünür, başarısız olunca hiçbir hedefte kalmaz. Her hedef INV-44'e uyar.

## Sonuçlar
- Veri odaklı ekranlarda tek bir action, ilgili tüm yerleri anında ve tutarlı biçimde günceller; hata olunca hepsi birlikte geri döner.
- Normalize edilmiş bir cache yok: hangi yerlerin değişeceğini `change`/`changeEach` listesi söyler. Karşılığında tip güvenli ve öngörülebilir.
