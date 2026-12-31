# Uygulama planı: Hızla değil, doğru davranışla öne çıkmak

**Dal**: `002-correct-by-default` | **Tarih**: 2026-12-31 | **Spec**: [spec.md](spec.md)

## Özet
Her senaryo ayrı bir issue ve ayrı bir PR. Sıra: önce var olan ölçümleri doğru anlatmak (#96, #97), sonra yeni koruma ve ölçüm (#98, #99), en son altyapı (#100, #101).

## Kural kontrolü
| Kural | Durum |
|---|---|
| Ölçülmeden iddia yok ([ADR-0013](../../docs/adr/0013-olcum-kapisi.md)) | #96 eski iddiaları düzeltir, #99 ölçümden önce iddia yazmaz |
| Kararlar ADR ile | #98 ADR ile başlar |
| Test önce | #97, #98 ve #101 testle başlar |
| Analyzer'a bağlı kod yalnızca `orvo_lint`'te | #98 uyar |
| Ana pakete bağımlılık yok | Hiçbir senaryo ana paketi değiştirmez |

## Senaryo başına yaklaşım
1. **README (#96).** `packages/orvo/tool/doc_templates/README.md` bölüm sırası. Grafiğin yolu:
   - Bugün `orvo_benchmarks/tool/frame_chart.py` 8. turun ham koşu klasörlerini okur, `benchmark/latest/frames.json` ve `doc/benchmarks/flutter-*.{svg,png}` yazar.
   - 16. turun verisi başka yerde: `benchmark_report.py` onu `latest.json` olarak üretir, `benchmark.yml` `benchmark-results` dalına koyar (arşivi `runs/2026-12-31-52947156957.json`).
   - Yeni yol: `frame_chart.py`'nin tek girdisi yayınlanan rapor JSON'udur (`latest.json` ya da `runs/` altındaki bir arşiv). Çıktıları repodaki `benchmark/latest/frames.json` ve grafiklerdir; `frames.json` `benchmark-results` dalında yoktur ve orada aranmaz; tarih, makine ve sürümler JSON'dan gelir. Sonra `gen_docs.py` README'yi üretir. Grafik sürüm hazırlığında elle yenilenir, haftalık koşu `main`'e yazmaz.
   - `frames.json`'u `orvo_benchmarks/tool/bench_page.py` da okur ve provider, signals ile ayrı yazma/build sürelerini bekler. Aynı PR'da yeni biçime geçer; sabit yazılmış kütüphane açıklaması, görselin alt metni ve 8. tur bağlantısı da 16. tura göre değişir ve `packages/orvo/benchmark/README.md` yeniden üretilir; grafik ile tablo aynı turu gösterir.
   - provider ve signals raporda yok; yeni grafikte yer almaz, 8. turdaki sonuçları RESULTS.md'de kalır.
2. **Davranış sayfası (#97).** `bin/correctness.dart` ve `test/torture_test.dart` sonucu JSON yazar, `benchmark_report.py` tabloya çevirir. `benchmark.yml`'e ayrı iş olarak eklenir; ölçümle aynı makineyi paylaşmaz.
3. **Lint (#98).** Var olan `WatchInEventHandler` olay işleyicilerini zaten tanıyor. Yeni iş: çağrılan action'ın tanımına gidip `concurrency:` argümanına bakmak. Tanım başka dosyada olabilir; önce bunun analyzer eklentisinde yapılabildiği denenir.
4. **Yapay zekâ ölçümü (#99).** Görevler `orvo_benchmarks/lib/torture`'daki senaryolardan çıkar. Gizli testler araca verilmez.
5. **Telefon (#100).** `flutter create --platforms=android,ios` ile platform klasörleri; `benchmark.yml`'deki döngü bir betiğe taşınır ve iki yerden kullanılır.
6. **Lint yayını (#101).** `publish.yml`'deki adımların aynısı; paket workspace dışında olduğu için bağımsız kopya gerekmez.

## Riskler
| Risk | Önlem |
|---|---|
| Lint çok uyarır, kullanıcı hepsini kapatır | Gerçek uygulamada sayılır; eşik ADR'de |
| Yapay zekâ ölçümü orvo aleyhine çıkar | Yayınlanır; asıl değeri hataları göstermesi |
| Karşılaştırmayı orvo'nun yazarı yazıyor | Kod, ham sonuç ve sınırlar açık; düzeltme PR'ı kabul edilir |
