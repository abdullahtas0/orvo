# Vizyon

> Paket adı: `orvo` (+ `orvo_lint`). Bkz. [ADR-0002](adr/0002-paket-sayisi-ve-isim.md).

## Tek cümle

Flutter uygulamasının bütün durum katmanını, yani reaktif state, async veri ve cache, listeler, kalıcılık, uygulama yaşam döngüsü ve DevTools görünürlüğünü, Dart ve Flutter'ın güncel imkânlarıyla doğru çalıştıran tek bir temel.

## Lansman ve uzun vade

- **Lansman (1.0):** bir state management paketi. İnsanlar paketi bununla tanır, bununla dener.
- **Uzun vade:** uygulamanın durumla ilgili her ihtiyacı aynı çekirdeğe takılır. Query/cache, sayfalama, offline, restoration, lint ve DevTools ayrı ayrı yamalar değil, aynı grafın parçalarıdır.

## Neyi daha iyi yapacağız

Rakiplerin (riverpod, bloc, provider, signals, mobx) yapamadığı, yapmadığı ya da düzgün yapmadığı her şeyi daha doğru yapmak hedefimiz. Bunun ölçüsü iddia değil, kanıt:

- Rakiplerin bugün ne yaptığı kaynak koduyla doğrulanır: [gap-matrix](research/gap-matrix.md).
- Her "daha iyi" iddiası, aynı senaryonun rakip paketle yazılmış hâliyle karşılaştırılan bir benchmark ya da senaryo testiyle desteklenir ([ADR-0013](adr/0013-olcum-kapisi.md)).

Öne çıkan alanlar (araştırmadaki issue kanıtlarına dayanıyor; ayrıntı ve doğrulama için gap-matrix'e bakın):

| Alan | Neden önemli | Kanıt (ihtiyaç) | Doğrulama (bizim iddiamız) |
|---|---|---|---|
| Sadelik | Az kavram, tek okuma kuralı, aynı iş için daha az kod | riverpod #4008 (215 tepki, 202 yorum) | Aynı özellik (debounce'lu, iptal edilebilir arama) üç kütüphanede, aynı davranış testiyle: orvo 13 satır ve 0 tip; riverpod 22 satır ve 1 tip; bloc 41 satır, 3 tip ve 1 ek paket (`orvo_benchmarks/test/simplicity_test.dart`, `benchmark/RESULTS.md`). Öğrenme süresi ölçülemediği için iddia edilmiyor |
| Async doğruluğu | İptal, concurrency politikaları, yarış durumu yok | bloc #3069, state_beacon #194, riverpod mutation concurrency | Aynı senaryo üç kütüphaneyle: `orvo_benchmarks/test/async_scenarios_test.dart` (iptal: bloc restartable; çift tıklama: riverpod Mutation, bloc Cubit). Yarış ve önceki veri: `orvo/test/api/async_test.dart`. riverpod #4808 senaryosu: `bin/correctness.dart` |
| Performans | Rakiplerden yavaş olmamak | F0.7 ölçümü (aşağıdaki doğrulamayla aynı dosya) | `benchmark/RESULTS.md`: diamond ve zincirde preact_signals'la başa baş, riverpod'dan 23–27× hızlı; bellek ve kare süresi de ölçülmüş |
| Cache | staleTime/cacheTime, stale-while-revalidate | riverpod #1664 | 1.1 kapsamı (`query.dart`) |
| Görünürlük | Canlı bağımlılık grafı ve olay zaman çizelgesi | riverpod #1039, bloc #2748, mobx #215 | `orvo/test/devtools/` (gerçek VM service üzerinden protokol), `orvo_devtools_extension/test/`, `orvo/test/core/observer_test.dart` |
| Yaşam döngüsü | Arka plan, geri dönüş, Android process death | gap-matrix'te doğrulanacak | `hidden`'da kaydetme 6 platformun olay sırasıyla: `orvo/test/core/lifecycle_test.dart`, E2E 7 hedefte. Process death 1.3 kapsamı |
| AI ile kullanım | Agent skill dosyaları, `llms.txt` | riverpod #4758 | Skill ve README'deki her kod bloğu derleniyor: `orvo/test/docs_snippets_test.dart` |

## İlkeler

1. **Önce temel.** Bütün özellikler aynı çekirdeğe takılır. Çekirdek doğru ve ölçülmüş olmadan üstüne özellik eklenmez.
2. **Az kavram.** Ana import'ta beş kavram: kök scope, `ref.watch`, node tanımı (`state`, `derived`, `asyncDerived` ve anahtarlı hâlleri için `family`), `AsyncValue`, `Action`. Gerisi opsiyonel import yollarında durur.
3. **Platformun tamamı.** Android, iOS, web, Wasm, macOS, Windows, Linux. Hiçbir public yol `dart:io` veya `dart:isolate`'i koşulsuz import etmez.
4. **Sihir yok.** Codegen yok, reflection yok. Davranış koddan okunabilir.
5. **Görünür.** Her node, her hesaplama ve her action DevTools'ta izlenebilir.
6. **Hatalar yol gösterir.** Her runtime hatası bir kod (`OV0xx`) ve doküman linki taşır.
7. **Ölçülmeden iddia yok.**

## Kapsam dışı

- Rakip paketlere runtime köprüleri. Geçiş, doküman ve skill dosyalarıyla desteklenir ([ADR-0014](adr/0014-interop-yalnizca-dokuman.md)).
- Codegen tabanlı API'ler (Dart'ta augmentations gelene kadar).
- Kanıtlanmış ihtiyaç olmadan yeni modül.

## İlgili belgeler

- [ROADMAP.md](ROADMAP.md): fazlar ve çıkış kriterleri
- [PLATFORMS.md](PLATFORMS.md): platform sözleşmesi ve test matrisi
- [INVARIANTS.md](INVARIANTS.md): çekirdeğin asla bozmayacağı kurallar
- [adr/](adr/): mimari kararlar
- [research/](research/): kanıtlar
