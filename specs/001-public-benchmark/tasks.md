# Görevler: Herkese açık benchmark

**Girdi**: [spec.md](spec.md), [plan.md](plan.md)

## Aşama 1: Ölçüm uygulaması
- [x] T001 `packages/orvo_flutter_benchmarks/lib/main.dart`: riverpod `Notifier` ve hücre başına `Cubit` yazımları (FR-004)
- [x] T002 `integration_test/rebuild_test.dart`: `BENCH_LIBS` ve `BENCH_ROUND` (FR-003)

## Aşama 2: Senaryo 1, sonucu görmek (P1)
- [x] T003 [S1] `.github/scripts/benchmark_report_test.py`: sıralama, aralık, eksik sonuç, sürümler; önce düştüğü görülür
- [x] T004 [S1] `.github/scripts/benchmark_report.py` (FR-005, FR-006, FR-007)
- [x] T005 [S1] `.github/workflows/benchmark.yml`: ölçüm işi, özet, artifact (FR-001, FR-002, FR-008)

## Aşama 3: Senaryo 2, tekrarlamak (P2)
- [x] T006 [S2] Workflow'da repo adı ve secret yok; sayfada tekrarlama adımları

## Aşama 4: Senaryo 3, güncel kalmak (P3)
- [x] T007 [S3] Haftalık, etiket ve elle tetikleme; `benchmark-results` dalına yazan iş; PR'da yayın yok

## Aşama 5: Bitiş
- [x] T008 README şablonunda bağlantı (FR-009), paket README'si
- [ ] T009 PR'da kısa ölçüm yeşil; birleştikten sonra 5 koşuluk ölçüm ve yayınlanan sayfa kontrol edilir (SC-001, SC-003)
