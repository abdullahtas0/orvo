# ADR-0044: Container geneli query varsayılanları ve `invalidate(restartLoading:)`
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/defs.dart` (`QueryDefaults`, `QueryRequest`), `packages/orvo/lib/src/api/container.dart`, `packages/orvo/lib/src/flutter/widgets.dart`
- Dayandığı: [ADR-0023](0023-query.md) (query), [ADR-0041](0041-query-birakma-ve-refetch.md) (bırakma)
- Kapattığı issue'lar: #48, #49

## Bağlam
Aynı uygulama hem riverpod hem orvo ile yazılıp telefonda ölçüldü (#48). Sonuç eşitlik çıktı, tek fark istek sayısındaydı: orvo sürümü aynı senaryoda 18 istek atarken riverpod sürümü 14 attı. İki sebep vardı:
- `select` yoktu. Bunu ADR-0043 çözüyor.
- Yeniden çekme tetikleyicileri, uygulamanın kendi yenilemesiyle üst üste biniyordu (#49).

Uygulama, SSE hattı her yeniden bağlandığında listeleri `invalidate` ediyor. Uygulama öne gelince önce `refetchOnVisible` yüklemeyi başlatıyor. Bir an sonra hat bağlanıyor ve `invalidate` süren yüklemeyi yeniden başlatıyor. Sonuç: her liste için iki istek. Ayarı kapatmanın tek yolu her query'ye `refetchOnVisible: false, refetchOnReconnect: false` yazmaktı. Container geneli tek seçenek `retry`'dı.

## Karar
**1. `QueryDefaults`:** `OrvoContainer(queryDefaults:)` ve `OrvoScope(queryDefaults:)` ile verilir.
- Kapsadığı ayarlar: `staleTime`, `cacheTime`, `refetchOnVisible`, `refetchOnReconnect`.
- `query`'nin bu parametreleri nullable olur. Null, container'ın varsayılanı demektir. Bir query'nin kendi değeri her zaman kazanır.
- Varsayılanlar verilmezse değerler eskisi gibidir: sıfır, 5 dakika, true, true. Yani davranış değişmez.
- Scope'lar kökün varsayılanlarını kullanır. İç içe bir `OrvoScope`'ta `queryDefaults` vermek, `retry` gibi OV010'dur.
- Parametre tipini `bool`'dan `bool?`'a genişletmek çağıranları bozmaz.

**2. `ref.invalidate(def, restartLoading: false)`:** Yükleme sürerken gelen `invalidate`, varsayılan olarak yüklemeyi yeniden başlatır. Çünkü yükleme, veriyi eskiten şeyden önce başlamış olabilir ve bu durumda sonucu da eski olabilir. Doğruluk varsayılanı bu.
- Yüklemenin sonradan başladığını bilen çağıran (öne gelişten hemen sonra yeniden bağlanan bir hat) `restartLoading: false` verir.
- Bu durumda süren yükleme yenileme sayılır. Bayatlık işareti, yüklemenin verisi gelince kalkar.
- Yükleme yoksa davranış aynıdır.

**3. Doküman:**
- Query rehberine bir bölüm eklendi: push, SSE ya da WebSocket ile yenilenen veride tetikleyicileri kapatmak.
- DevTools rehberine "query'm neden yeniden yüklendi?" tarifi eklendi. Tarifteki gözlemci, her async çalışmanın sebebini (ilk yükleme, değişen bağımlılık ya da `refresh(ad)`) `EffectRan` olayının `cause`'undan okur.

## Değişmezler
- **INV-64:** Bir query'nin ayarı, kendi verdiği değerdir. Vermediyse container'ın `QueryDefaults`'u, o da yoksa `query`'nin kendi varsayılanıdır.

## Reddedilenler
- **`invalidate`'i kısa bir pencere içinde kendiliğinden birleştirmek:** Pencere içindeki gerçek bir sunucu değişikliği sessizce kaybolur. Birleştirme yalnızca bunu bilen çağıranın kararı olabilir.
- **Tetikleyicilerin varsayılanını değiştirmek:** Push kanalı olmayan uygulamalar için doğru varsayılan bugünkü.

## Sonuçlar
- Yeni public API: `QueryDefaults`, `OrvoContainer(queryDefaults:)`, `OrvoScope(queryDefaults:)`, `testContainer(queryDefaults:)`, `invalidate(restartLoading:)`.
