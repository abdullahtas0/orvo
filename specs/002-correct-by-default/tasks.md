# Görevler: Hızla değil, doğru davranışla öne çıkmak

**Girdi**: [spec.md](spec.md), [plan.md](plan.md). `[P]`: diğerlerini beklemeden yapılabilir.

## Senaryo 1: README (P1), #96
- [x] T001 [P] [S1] `frame_chart.py`: girdi `runs/2026-12-31-52947156957.json` (`benchmark-results` dalı), çıktı `packages/orvo/benchmark/latest/frames.json` ve grafikler
- [x] T001a [S1] `bench_page.py` yeni `frames.json` biçimini okur; açıklama metni, görselin alt metni ve tur bağlantısı 16. tura göre değişir; benchmark sayfası aynı PR'da yeniden üretilir
- [x] T002 [S1] README şablonunda sıra ve hız bölümü (FR-001), belgeler yeniden üretilir

## Senaryo 2: Davranış sayfası (P1), #97
- [x] T003 [P] [S2] `benchmark_report_test.py`: davranış tablosunun testleri; elle yazılan parça ve orvo'nun kaldığı senaryo dahil
- [x] T004 [S2] `correctness.dart` ve `torture_test.dart` JSON yazar: senaryolar, satır, tip, ek paket (FR-002)
- [x] T005 [S2] `benchmark.yml` ve `benchmark_report.py` sayfaya ekler

## Senaryo 3: Lint (P2), #98
- [x] T006 [P] [S3] Deneme: eklenti başka dosyadaki tanımın argümanını okuyabiliyor mu
- [x] T007 [S3] ADR: kapsam ve varsayılan (FR-003)
- [x] T008 [S3] Kural testleri, sonra kural ve hızlı düzeltme
- [x] T009 [S3] orvo news ve örnekte uyarıların değerlendirilmesi (FR-004)

## Senaryo 4: Yapay zekâ ölçümü (P2), #99
- [ ] T010 [P] [S4] Görevler ve gizli testler; testler doğru ve hatalı örnek kodla denenir **Kapsamdan çıktı** (repo sahibinin kararı, 2026-12-31).
- [ ] T011 [S4] Çalıştırıcı: görev başına birden çok koşu, `llms-full.txt` ile ve onsuz; model, sürüm ve koşu sayısı kayda girer (FR-005) **Kapsamdan çıktı** (repo sahibinin kararı, 2026-12-31).
- [ ] T012 [S4] Repo sahibinin bütçe onayından sonra ölçüm; sonuç RESULTS.md'ye **Kapsamdan çıktı** (repo sahibinin kararı, 2026-12-31).

## Senaryo 5: Telefon (P3), #100
- [x] T013 [P] [S5] Platform klasörleri ve ölçüm betiği; rapor cihazı ve işletim sistemini yazar
- [ ] T014 [S5] Orta seviye bir Android telefonda ölçüm; sonuç RESULTS.md'ye (ara sonuç: tur 17, Huawei P40 Pro; 2020'nin üst seviye telefonu olduğu için şartı karşılamaz) **Kapsamdan çıktı** (repo sahibinin kararı, 2026-12-31).

## Senaryo 6: Lint yayını (P3), #101
- [x] T015 [P] [S6] Yayın iş akışı: testler, etiket ve sürüm denetimi, yayınlanmış sürümü atlama; PR'da deneme yayını
- [x] T016 [S6] Repo sahibi pub.dev'de otomatik yayını açar; ilk sürüm etiketle çıkar

## Bağımlılıklar
- T005, T003 ve T004'ü bekler. T008, T006 ve T007'yi bekler.
- #101'in #98'den önce bitmesi iyi olur: yeni kural etiketle yayınlanır.
