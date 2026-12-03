# ADR-0035: "Neden yeniden çizildi?" ve performans görünümü
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/core/graph.dart` (`WatcherNode.trackCount`, snapshot), `packages/orvo/lib/src/core/observer.dart` (`NodeSnapshot.runs`), `packages/orvo_devtools_extension/lib/src/model.dart` (`lastRunCause`, `costs`), `inspector.dart`
- Dayandığı: [ADR-0015](0015-gozlemci-api-cekirdekle-birlikte.md), [ADR-0022](0022-1.0-api-dondurma.md)

## Bağlam
Bir widget'ın neden yeniden çizildiğini bulmak Flutter'da zor. riverpod ve bloc'ta bunu cevaplayan bir araç yok; geliştiriciler `print` ekliyor. orvo'nun gözlemcisi her değişikliğin nedenini zaten kaydediyor (write id ve değişen bağımlılık).

**Kısıt:** `GraphEvent` mühürlü (sealed) ve 1.0'da donduruldu (ADR-0022). Yeni bir olay tipi eklemek, olayları `switch` ile işleyen kullanıcı kodunu kırar.

## Karar
**1. Yeni olay yok.** "Neden yeniden çizildi?", mevcut olaylardan ve widget'ın bağımlılıklarından çıkarılır: bağımlılıklarından en son değişeni bulunur, onun neden zinciri (ADR-0015) yazmaya kadar geriye izlenir. Uzantıda bir widget, effect ya da türetilmiş node seçilince gösterilir: `count yazıldı: 21 → doubled değişti → label değişti → bu widget`.

**2. Çalışma sayıları.** `NodeSnapshot.runs` eklendi (isteğe bağlı, varsayılan 0; kırıcı değil): türetilmiş node için hesaplama, effect için çalışma, widget izleyicisi için build sayısı.

**3. Performance sekmesi.**
- Kaydedilen olaylardan node başına hesaplama sayısı, toplam, ortalama ve en yavaş süre; toplam süreye göre sıralı.
- En çok yeniden çizilen widget'lar (build sayısı).
- Satıra tıklayınca grafikte o node seçilir; neden zinciri orada.

## Sonuçlar
- Widget başına bir sayaç (bir alan); olay akışı ve gözlemci maliyeti değişmez.
- Neden zinciri, kayıt açıkken toplanan olaylara dayanır; kayıttan önceki bir değişikliği göstermez.
