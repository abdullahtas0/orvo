# ADR-0026: `paged`: sayfalı liste, sonsuz kaydırma
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/collection.dart`, `packages/orvo/lib/src/api/paged.dart`, `packages/orvo/lib/src/api/container.dart`

## Bağlam
**Rakipler** ([research/gap-matrix.md](../research/gap-matrix.md)): Beş rakipte de yerleşik sayfalama yok.
- riverpod'un resmi sayfalama örneğinde bir dispose hatası var (#3602).
- bloc'ta yalnızca bir tutorial var.

**Dogfood.** orvo news'te sayfalama elle yazıldı:
- `shownCount` adında bir state;
- `loadMore` adında bir fonksiyon;
- bunları birleştiren bir `asyncDerived`.

Bu elle yazım her "daha fazla" isteğinde gösterilen bütün öğeleri yeniden izliyor. Öğeler anahtarlı node oldukları için ağdan yeniden yüklenmiyor, ama iş gösterilen öğe sayısıyla büyüyor. İki eksik de var:
- sayfa hatası ilk sayfa hatasından ayrılmıyor;
- sona gelindiği bilgisi ayrı hesaplanıyor.

**Kısıtlar:**
- 1.0 API'si donmuş (ADR-0022): yeni bir `NodeDef` alt türü ve `Ref`'e yeni üye eklenemez.
- `family`, override, `ref.watch`, `.future`, `refresh` ve DevTools çalışmalı. Arama terimine göre anahtarlı liste en sık kullanım.

## Karar
**1. Tanım.** `paged<C, T>((ref, cursor) => fetch(...), first: c0)` bir `AsyncDerivedDef<PagedList<T>>` döndürür.
- `query` gibi yeni bir tanım türü yok, sayfalama bilgisi olan bir async tanım (ADR-0023'teki yapı).
- `family((String term) => paged(...))`, `ref.watch`, `refresh`, override ve DevTools değişmeden çalışır.
- `package:orvo/collection.dart`'tan gelir.

**2. Sayfa.** Fonksiyon bir `PageResult<C, T>(items, next: c)` döndürür.
- `next: null` sona gelindiği demek.
- İmleç türü serbest: ofset (`int`), sunucu imleci (`String`), sayfa numarası.

**3. Değer.** `PagedList<T>` şunları taşır:
- `items`: yüklenen bütün sayfaların öğeleri, sırayla;
- `pageCount`, `hasMore`;
- `isLoadingMore`, `loadMoreError`.

İlk sayfanın durumu `AsyncValue`'nun kendisidir:
- ilk yükleme `AsyncLoading`;
- ilk sayfa hatası `AsyncError`;
- sonrası `AsyncData(PagedList)`.

Sonraki sayfaların yükleme ve hata durumu `PagedList` içindedir. Böylece liste ekrandayken bir sonraki sayfanın hatası listeyi silmez.

**4. Daha fazla.** `ref.loadMore(def)` (bir `Ref` extension'ı) bir sonraki sayfayı yükler. Yalnızca değer `AsyncData`, `hasMore` doğru ve başka bir sayfa yüklenmiyorsa çalışır; yoksa hiçbir şey yapmaz.
- Böylece kaydırma olayından her karede çağrılabilir.
- Hatalı bir sayfadan sonra yeniden çağırmak aynı imleci yeniden dener.

**5. Baştan başlama.** Fonksiyonun izlediği bir değer değişirse (örneğin arama terimi) ya da `refresh` çağrılırsa liste ilk sayfadan yeniden yüklenir.
- Yeni ilk sayfa gelene kadar eski sayfalar `AsyncLoading.previous` içinde ekranda kalır (INV-30).
- Yeni ilk sayfa gelince eski ek sayfalar atılır.
- Yolda olan bir sayfa yüklemesi iptal edilir (`cancelSignal`), sonucu yok sayılır.

**6. Sonraki sayfalarda izleme yok.** Listenin baştan başlama bağımlılıkları ilk sayfanın izledikleridir. Sonraki bir sayfanın yüklemesinde `ref.watch` bağımlılık kurmadan okur.
- **Neden:** dogfood'da bir hikâyenin "yeniden dene" düğmesi bütün öğeleri yeniden yüklüyor (`ref.invalidate(item)`). Sonraki sayfalar öğe verisine bağlı olsaydı, bu düğme feed'i ilk sayfaya döndürürdü.
- **Kendi başına değişen öğeler** (bir hikâyenin puanı) için liste anahtar tutar: `paged<int, int>` id döndürür, her satır öğesini izler (anahtarlı bir `query`). Fonksiyon öğeleri `ref.read(item(id).future)` ile sayfayla birlikte yükleyebilir. Anahtarlı sorgu `cacheTime` boyunca tutulduğu için satırın izlemesi cache'ten gelir.

**7. Yaşam döngüsü.**
- Anahtarlı bir listenin node'u bırakılınca (INV-34) sayfa yüklemesi iptal edilir.
- İzleyeni kalmayan bir listede yolda olan sayfa yüklemesi iptal edilir, `isLoadingMore` söner.

**8. Override.** Override, ilk sayfanın hesaplamasını değiştirir. Sonraki sayfalar tanımın fonksiyonuyla yüklenir. Testte doğru yol, fonksiyonun izlediği servisi override etmek. Bu, dokümanda yazılı.

## Değişmezler (INV-39)
- **Sıra:** Sayfalar istendikleri sırayla birleşir.
- **Tek istek:** Aynı anda en fazla bir sayfa yüklemesi yoldadır; aynı imleç iki kez istenmez (hatadan sonra yeniden deneme hariç).
- **Eski sonuç yok:** Baştan başlamadan önce başlamış bir sayfa yüklemesinin sonucu listeye girmez.
- **Önceki veri:** `refresh` eski sayfaları yeni ilk sayfa gelene kadar ekranda tutar.

## Reddedilen seçenekler
- **Ayrı bir `PagedDef` türü (`NodeDef` dışında):** `family`, override ve `ref.watch` ile kullanılamaz. Arama terimine göre liste en sık kullanım.
- **Sayfa sayısını bir state'te tutup her seferinde bütün sayfaları yeniden okumak** (bugünkü dogfood yolu): N. sayfada N istek atar, sayfa başına hata gösteremez.
- **Yenilemede bütün sayfaları yeniden yüklemek** (TanStack Query'nin `useInfiniteQuery`'si böyle yapar): N istek atar. Kullanıcı yenilediğinde zaten başa döner. Gerekirse sonra bir seçenek olarak eklenir.
- **`query` seçeneklerini (staleTime, tetikleyiciler) şimdi birleştirmek:** İki davranışın etkileşimi (örneğin bayat bir listede hangi sayfaların yenileneceği) ayrı bir karar. Bu sürümde `paged` düz bir async tanım.

## Doğrulama
- **Birim testleri:** her karar maddesi için.
- **Property testi:** rastgele `loadMore`, `refresh`, bağımlılık değişimi ve gecikme sırasında INV-39'un dört maddesini bir kâhine karşı sınar.
- **Dogfood:** orvo news'in feed'i `paged` ile yazılır.
- **Benchmark:** 10k öğede bir sayfa ekleme maliyeti.
