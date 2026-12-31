# Uygulama planı: Herkese açık benchmark

**Dal**: `001-public-benchmark` | **Tarih**: 2026-12-31 | **Spec**: [spec.md](spec.md)

## Özet
Var olan `orvo_flutter_benchmarks` uygulaması iki yeni yazımla genişler. Yeni `benchmark.yml` onu 5 kez çalıştırır, bir betik koşulardan sayfayı üretir, sayfa `benchmark-results` dalına yazılır.

## Teknik bağlam
- **Dil**: Dart/Flutter (güncel stabil), Python 3 (standart kütüphane)
- **Bağımlılık**: Yeni yok
- **Test**: Uygulamanın kendi doğrulamaları, `unittest`
- **Platform**: `ubuntu-latest`, Linux masaüstü, xvfb, profil modu
- **Kısıt**: `main` korumalı, iş akışı oraya yazamaz

## Kural kontrolü (CLAUDE.md, ADR'ler)
| Kural | Durum |
|---|---|
| Ölçülmeden iddia yok ([ADR-0013](../../docs/adr/0013-olcum-kapisi.md)) | Uyar: README'ye sayı değil bağlantı konur |
| Ana pakete bağımlılık yok | Uyar: yalnızca yayınlanmayan paket değişir |
| Test önce | Uyar: rapor testleri koddan önce |
| Kullanıcı dokümanı İngilizce, tasarım Türkçe | Uyar |

## Araştırma ve kararlar
1. **Yöntem.** Flutter'ın [performans tarifi](https://docs.flutter.dev/cookbook/testing/integration/profiling) `traceAction`, `TimelineSummary` ve `flutter drive --profile` öneriyor. Uygulama zaten böyle ölçüyor. `benchmark_harness` saf Dart içindir; widget maliyetini ölçmez.
2. **Ayrı süreçler, dönen sıra.** Koşular ayrı süreçlerdir, tek sürecin heap'i sonrakini etkilemez. `BENCH_ROUND` sırayı döndürür, ilk çalışan hep aynı kütüphane olmaz.
3. **bloc'un iki yazımı.** Tek listeli `Cubit`, her değişiklikte listeyi kopyalar ve bütün `BlocSelector`'ları çalıştırır. Hücre başına `Cubit` bu maliyeti taşımaz. Yalnızca birincisini göstermek bloc'a haksızlık olur.
4. **Var olan ölçüm bozulmaz.** `BENCH_LIBS` verilmezse eski beş kütüphane koşar; `ci.yml` ve RESULTS.md tabloları karşılaştırılabilir kalır.
5. **"Fark var" ölçütü.** Koşuların [en düşük, en yüksek] aralıkları kesişmiyorsa fark yazılır. Basit ve okurun gözle denetleyebileceği bir kural.
6. **Yayın yeri.** `benchmark-results` dalı. Koşu özeti ve artifact'lar süreyle silinir, `main` korumalıdır, GitHub Pages ek ayar ister. Dalı GitHub doğrudan sayfa olarak gösterir ve fork'ta da çalışır.

## Yapı
```text
.github/workflows/benchmark.yml            ölçüm ve yayın
.github/scripts/benchmark_report.py        koşulardan sayfa ve JSON
.github/scripts/benchmark_report_test.py   ci.yml'deki betik testleriyle koşar
packages/orvo_flutter_benchmarks/          yeni yazımlar, BENCH_LIBS, BENCH_ROUND
benchmark-results (dal)                    README.md, latest.json, runs/
```
