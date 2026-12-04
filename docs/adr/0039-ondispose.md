# ADR-0039: `ref.onDispose` ve public `isDisposed`
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/container.dart` (`RefDispose`, `_NodeFactory`, `_AsyncRunner`, `_ActionRefImpl`), `packages/orvo/lib/src/flutter/widgets.dart`
- Dayandığı: [ADR-0005](0005-hiyerarsik-scope-ve-ref.md) (scope ve ref), [ADR-0021](0021-anahtarli-tanimlar.md) (anahtarlı tanımların bırakılması), INV-20
- Kapattığı issue: #37

## Bağlam
Bir `derived` kaynak tutan bir servis kurabilir: `StreamController`, soket, SSE bağlantısı, eklenti aboneliği. Bugün bu kaynakların bırakılacağı bir an yok: tanım yeniden hesaplanınca, anahtarlı node bırakılınca ya da container dispose edilince eski servis ortada kalıyor. riverpod'da bunun karşılığı `ref.onDispose`.

`OrvoContainer.addDisposer` ve `isDisposed` var ama `@internal`. Container tutan kod (yeniden bağlanma zamanlayıcısı, uzun ömürlü dinleyici) container'ın dispose edilip edilmediğine analyzer uyarısı almadan bakamıyor. Uygulama kendi `disposed` bayrağını tutuyor.

## Karar
**1. `ref.onDispose(callback)`:** Her `Ref`'te bir extension. Callback, ref'in ait olduğu şey kurduğu değerle işini bitirince çalışır:

| Nerede | Ne zaman çalışır |
|---|---|
| `derived` hesaplaması | Bir sonraki hesaplamadan önce; node bırakılınca ya da container dispose edilince |
| `state`'in ilk değeri | Node bırakılınca ya da container dispose edilince. Bir yazma yeni bir ilk değer değildir. |
| Async iş (`asyncDerived`, `query`, `paged`) | Bir sonraki çalışma başlayınca; node bırakılınca ya da container dispose edilince |
| Action | Çalışma bitince (değer, hata ya da iptal) |
| Widget | Widget dispose edilince |
| Container (bunların dışında) | Container (ya da scope) dispose edilince |

- O an geçmişse callback hemen çalışır. Örnek: async iş, yerine yenisi başladıktan sonra kayıt yapıyor.
- Callback'ler kayıt sırasıyla çalışır. Birinin hatası zone'a gider ve diğerlerini durdurmaz.

**2. Maliyet:** `derived` ref olarak container'ı almaya devam eder, node başına yeni bir ref nesnesi yok.
- `onDispose` o an hesaplanan node'u grafın `activeComputation`'ından bulur.
- Callback'ler container'da node'a göre bir haritada tutulur. Yeniden hesaplamadan önce onları grafın `beforeRecompute` kancası çalıştırır. Kanca, ilk `onDispose` kaydında bağlanır. O zamana kadar null'dır ve her hesaplamanın maliyeti tek bir null kontrolüdür. Hesaplamayı saran ilk sürüm Diamond benchmark'ında %5–12 yavaştı, kanca bu farkı gürültü seviyesine indirdi.
- `state`'in ilk değeri için container, ilk değer hesaplanırken geçici bir liste tutar.
- Async iş, action ve widget kendi ref nesnelerinde tutar (bunlar zaten çalışma ya da widget başına bir nesne).

**3. `container.isDisposed` public olur.** `addDisposer` iç API olarak kalır. Public karşılığı, container üzerinde çağrılan `onDispose`.

## Değişmezler
- **INV-59:** Bir hesaplamanın `onDispose` ile kaydettiği her callback tam bir kez çalışır: o hesaplamanın yerini yenisi aldığında ya da node gittiğinde (bırakma, container dispose). Hesaplama hâlâ node'un geçerli hesaplamasıyken çalışmaz. Container dispose edildikten sonra çalışmamış callback kalmaz.

## Reddedilenler
- **`derived`'e node başına bir ref vermek:** Her node için bir nesne daha demek, yani bellek ve oluşturma maliyeti. Benchmark'larda ölçülen yolda. Grafın zaten bildiği "şu an hesaplanan node" yeterli.
- **`Ref` arayüzüne üye eklemek:** `Ref`'i uygulayan dış kodu bozar (ADR-0037 ile aynı gerekçe).

## Sonuçlar
- Yeni public API: `RefDispose.onDispose`, `OrvoContainer.isDisposed`.
- Kaynak tutan servisler `derived` içinde güvenle kurulabilir. Değer değişince ya da node gidince eski servis kapanır.
