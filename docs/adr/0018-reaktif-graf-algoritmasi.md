# ADR-0018: Reaktif graf algoritması
- Durum: Kabul
- Tarih: 2026-12-01
- Kod: `packages/orvo/lib/src/core/graph.dart`

## Bağlam
F0.3, INV-01..05, INV-20 ve INV-21'i karşılayan bir çekirdek istiyor. Property testleri (rastgele graflar, kâhinle adım adım karşılaştırma) ilk uygulamada üç gerçek hata buldu. Bu ADR, bu hataların çözümünden çıkan kararları da kayda geçiriyor.

## Karar

1. **Graf bir örnektir, global değil.** Her `Graph` kendi sürüm sayacını, batch derinliğini ve effect kuyruğunu tutar. Scope'lar (ADR-0005) ve testler birbirinden izoledir.

2. **Push-pull, sürüm sayaçlarıyla.**
   - Her node'un bir `version`'ı var. Yalnızca değer, node'un eşitliğine göre gerçekten değiştiğinde artar (INV-05).
   - Yazma, gözlemcilere "kontrol et" işareti iter ve effect'leri kuyruğa alır.
   - Okuma, bağımlılıkları son okuma sırasına göre doğrular ve yalnızca bir bağımlılığın sürümü değiştiyse yeniden hesaplar (INV-01, INV-02).

3. **Gözlemcisi olmayan türetilmiş node abone değildir.** *([ADR-0024](0024-cekirdek-v2-hassas-isaretleme.md) ile değişti: okunan her türetilmiş node bağlı kalır.)* Okunduğunda grafın global sürümüyle doğrulanır. Böylece tembel çalışır (INV-02) ve kaynaklar ona referans tutmaz, çöp toplanabilir (INV-21). İlk gözlemci geldiğinde bağımlılıklarına bir kez abone olur, son gözlemci gidince aboneliği bırakır.

4. **Kaynak yazmaları "bekleyen değer" olarak tutulur.** Yazma değeri hemen işlemez. Değer, kaynak okunduğunda veya doğrulandığında işlenir, ve sürüm yalnızca işlenen değer öncekinden farklıysa artar.
   - *Neden:* property testi (tohum 141), batch içinde `37 → 53 → 37` yazmasının bir effect'i boşuna çalıştırdığını buldu. Bu yaklaşımla net değişikliği olmayan bir yazma dizisi değişiklik sayılmaz.

5. **Bir node, doğrulamanın ve hesaplamanın tamamı boyunca "işlemde" sayılır.** Döngü tespiti (INV-04) bu işarete bakar.
   - *Neden:* yalnızca hesaplama sırasında işaretlemek, doğrulanan bir node'un kendisine geri okunmasını kaçırıyor ve döngü yolunu yanlış raporluyordu ("y → y" yerine "x → y → x").

6. **Effect kendi okuduğunu yazarsa kendini yeniden kirli işaretler.** Her çalışmadan sonra, okuduğu bir bağımlılık o çalışma sırasında değiştiyse effect tekrar kuyruğa girer.
   - *Neden:* ilk çalışmada effect henüz abone olmadığı için kendi yazdığını duymuyor ve eski bir değerde takılı kalıyordu. Kendini sonsuza kadar tetikleyen bir effect artık `OV004` hatasıyla durdurulur.

7. **Türetilmiş node yazamaz** (`OV003`). Hesaplamalar saf olmalı; yazma effect'lere ve action'lara aittir.

8. **Hatalar önbelleğe alınır ve her okumada yeniden fırlatılır** (INV-31). Bir hata her zaman değişiklik sayılır. Bağımlılıklar değişince node yeniden denenir. Başarısız bir effect diğerlerini durdurmaz (INV-12).

## Sonuçlar
- Doğrulama, sürüm karşılaştırmasına dayanıyor: kirli işaretlenen her node, bağımlılık başına bir sürüm karşılaştırması yapıyor. Bunun maliyeti F0.7 benchmark'larında ölçülecek.
- Bağımlılık tekrarı her çalışmada bir kimlik kümesiyle önleniyor. Bu da bir ayırma (allocation) maliyeti; F0.7'de ölçülüp gerekirse optimize edilecek.
- Scheduler (F0.4) şimdilik eşzamanlı: effect'ler batch bitince hemen çalışıyor. Phase-aware zamanlama bu flush noktasına takılacak.

## Doğrulama
- `test/core/graph_test.dart`: her değişmez için senaryo testleri
- `test/core/graph_property_test.dart`: rastgele graflar. Yerelde VM'de 2 farklı başlangıç tohumuyla 5000'er tohum; CI'da VM, DDC, dart2js ve dart2wasm'da 200'er tohum
