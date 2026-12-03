# ADR-0033: DevTools Query Inspector ve hata enjeksiyonu
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/container.dart` (`debugQueries`, `debugQueryAction`, `QueryFault`), `packages/orvo/lib/src/api/offline.dart`, `packages/orvo/lib/src/devtools/bridge.dart`, `packages/orvo_devtools_extension/lib/src/inspector.dart`
- Dayandığı: [ADR-0015](0015-gozlemci-api-cekirdekle-birlikte.md), [ADR-0023](0023-query.md), [ADR-0030](0030-offline-kuyruk.md)

## Bağlam
TanStack Query'nin DevTools'u, web'de kütüphanenin en çok gösterilen yüzü: hangi sorgu taze, hangisi bayat, ne zaman bırakılacak. Flutter tarafında:
- bloc'un resmi bir DevTools uzantısı yok.
- riverpod 3.5 bir uzantıyla geliyor (`riverpod@3.5.0:extension/devtools`). Tazelik, kalan süreler ya da tek tıkla invalidate gösteren bir query görünümüne kaynakta rastlanmadı: DOĞRULANAMADI.
- Yükleniyor ve hata ekranlarını test etmek için geliştiriciler sunucuyu bozuyor, ağı kesiyor ya da kodu geçici olarak değiştiriyor.

## Karar
**1. Queries sekmesi.** Container'daki (ve scope'larındaki) her async node için:
- tür (`query`, `paged`, `async`), anahtar, scope'ta mı;
- durum (yükleniyor, yenileniyor, veri, hata), izleniyor mu;
- tazelik: `staleTime`'ın ne kadarı kaldı; invalidate edildiyse bayat;
- bırakılan anahtarlı bir sorgunun cache süresinin ne kadarı kaldı;
- retry sayısı, hata, değer (INV-51 aynen: varsayılan yalnızca tip, hassas olan gizli), iyimser katman sayısı.

**2. İşlemler.** Invalidate, yeniden yükle, ve **hata enjeksiyonu**:
- "Sonrakini başarısız yap": bir sonraki çalışma `SimulatedFailure` ile biter. `SimulatedFailure` bir `Exception`'dır; retry politikası onu ağ hatası gibi yeniden dener.
- "Sonrakini geciktir": bir sonraki çalışmanın sonucu (veri ya da hata) gecikir.
- Hata işin kendisinin yerine geçmez: iş yine çalışır, böylece bağımlılıkları izlenmeye devam eder. Yalnızca sonucu değişir. Enjeksiyon tek seferliktir.
- "Çevrimdışı ol": `online` state'ine yazar. Bağlantıda tazeleme ve offline kuyruk bunu gerçek bir kopma gibi görür.

**3. Offline kuyruk gözlemcisi.** Bekleyen çağrılar, oynatılıyor mu, bloke mu, son hata; "yeniden dene" ve "baştakini at".

**4. Bakmak bir şey değiştirmez.** İnceleme yeni node oluşturmaz, bir hesaplamayı başlatmaz. Örneğin henüz okunmamış `online` node'u ilk değeriyle gösterilir.

## Değişmez
- **INV-54:** enjekte edilen hata yalnızca bir sonraki çalışmayı etkiler ve async node'un bağımlılıklarını değiştirmez. DevTools'un okuması uygulamada node oluşturmaz.

## Sonuçlar
- Yükleniyor, hata ve çevrimdışı ekranları sunucuya dokunmadan, birkaç tıkla görülebiliyor.
- Kod yalnızca debug'da çağrılıyor (köprü release'te yok). Release'teki maliyet, async çalışmasının başında bir null kontrolü.
