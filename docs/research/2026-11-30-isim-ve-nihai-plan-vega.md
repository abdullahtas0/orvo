> Kaynak: Orca koordinatör oturumu (opencode), 30.11.2026. 01.12.2026'da oturum veritabanından olduğu gibi çıkarıldı.
>
> Bu plandan önceki kullanıcı kararı (aynen): "nova adı alınmışsa farklı bir ad bulalım nova gibi tek kelimelik ve okunuşu kolay olmalı v1 hedef değil test paketi içermesin dokumantasyonu sağlam olmalı, readmesi sağlam olmalı"
>
> 01.12.2026 tekrar kontrolü: `vega` ve `vega_lint` pub.dev'de hâlâ 404 (boş).

Kararlarını uyguladım. Ad için pub.dev'den doğruladım: **`vega` boş (404)** ve **`vega_lint` de boş (404)**. `nova` ise alınmış (0.0.1+3, 2023, SDK `<3.0.0`, 50/160) — kullanılamaz.

⚠️ Not: pub.dev uygunluğu doğrulandı; **ticari marka/hukuki tarama yapılmadı** ("Vega" farklı sektörlerde kullanılan bir ad). Alternatif boş adlar: `braid`, `strand`, `rill`, `fluxion`, `axis`, `pivot`.

---

# Nihai plan — `vega`

## 1. Paket yapısı (2 paket, kesinleşti)

| Paket | Tür | İçerik |
|---|---|---|
| **`vega`** | Flutter runtime paketi | Graf, scope/DI, Flutter binding, `AsyncValue`, action, query/cache, liste state'i, persist arayüzü, background adaptörü, interop, diagnostics, **DevTools eklentisi**, skill dosyaları |
| **`vega_lint`** | Saf Dart **dev-dependency** | Analyzer plugin (`lib/main.dart`) + `bin/` altında codemod CLI |

- **Pure-Dart core v1 hedefi değil** → `nova_state_core`/`vega_core` yok; `lib/src/core` Flutter import etmeden yazılır, ihtiyaç kanıtlanırsa v2'de ayrılır.
- **Test paketi yok** → `vega_test` yayınlanmayacak; runtime'da `package:test`, `flutter_test`, `mocktail` bağımlılığı **olmayacak**. Yalnızca repo içi `test/` (kendi CI'ımız) ve istersen sıfır bağımlılıklı `vega/testing.dart` yardımcıları (fake clock, `flush()`, override) durur — kararını "hiç sunma" şeklinde de uygulayabiliriz.
- **DevTools ayrı paket değil** — `extension/devtools/` içinde (Riverpod arşiviyle doğrulandı).
- Pub puanı gerekçesi doğrulandı: `flutter_riverpod` 140/160 (web yok), `riverpod_lint` 130/160, `signals_lint` 140/160, `flutter_bloc` 160/160 (web + wasm-ready). Analyzer runtime'a girerse web/Wasm puanı kaybolur.

## 2. İç yapı ve API kataloğu

Ana import: `package:vega/vega.dart` — **beş kavram**: `VegaScope`, `ref.watch`, `State/Node`, `AsyncValue`, `Action`.

Opsiyonel girişler: `query.dart`, `collection.dart`, `persist.dart`, `background.dart`, `interop.dart`, `diagnostics.dart` (test girişi isteğe bağlı, bağımlılıksız).

```
vega/
├── lib/vega.dart + opsiyonel barrel'lar
├── lib/src/{core, async, action, scope, flutter, query, collection,
│            persist, background, diagnostics, interop, errors}
├── extension/devtools/        (config.yaml + build/)
├── skills/vega-core, vega-async, vega-query, vega-migrate  (SKILL.md)
├── example/  doc/  test/  benchmark/  tool/
└── README.md  CHANGELOG.md  LICENSE  pubspec.yaml
vega_lint/
├── lib/main.dart + lib/src/{rules,fixes}
└── bin/migrate
```

Bağımlılık yönü: `flutter → scope/core`; `query → async/core`; `core` → Flutter/analyzer **yok**; tooling → runtime **yok**. "Optional export ≠ optional dependency" kuralı korunuyor.

## 3. Doğruluk sözleşmeleri (v1.0 çıkışı için zorunlu)

1. `ref` sahibi belli bir evaluation'a bağlı; await/callback sonrası disposed olursa typed hata.
2. Veri `==` aynı kalsa da yeni `revision` → freshness bildirimi.
3. `watchAll` bileşen snapshot'ları korunur; bilinen `AsyncError` gizlenmez.
4. Scheduler exception sonrası `finally` ile tam temizlik (#4808).
5. Event teslimi ile value equality ayrımı (#4310).
6. Dispose/generation kontrolü (#507).

## 4. Yol haritası

| Faz | Giren | Ertelenen | Çıkış kriteri |
|---|---|---|---|
| **v1.0** | Graf + scope + Flutter binding + `AsyncValue` + temel action + küçük query/cache + interop + diagnostics + sağlam README/docs iskeleti + örnek uygulama | Lint, codemod, DevTools UI, persist motoru, background orchestration | Diamond/cycle/late-result/dispose fixture'ları geçmeli; native + web JS/Wasm build; **runtime bağımlılık grafında analyzer yok**; pana 160/160 hedefi; publish dry-run temiz |
| **v1.1** | `vega_lint` (3 kritik kural + codemod), gömülü DevTools build, saf `Codec` persist, gelişmiş query/list, `llms.txt` + skill'ler + sürümlü docs sitesi | Agresif AST codemod, isolate state sharing | En düşük/en yüksek SDK–analyzer kombinasyonlarında plugin + lint fix + codemod fixture'ları; extension arşivden discover; analyzer çatışması runtime'ı etkilememeli |
| **v2.0** (gerektiğinde) | Pure-Dart core ayrımı, offline/replay, isolate köprüsü, backend adaptörleri | Makrolar/augmentations (stabil olana kadar) | v1 fixture'larına migration; kaldırma bildirimi + göç rehberi; WASM/veri bozulması testleri olmadan kapsam vaadi yok |

## 5. Dokümantasyon ve README — öncelikli iş

**README (pub.dev ana sayfası) bölümleri:**
1. Tek cümlelik değer önerisi + "Neden Vega?" problem→çözüm tablosu (issue numaralarıyla: #1664, #3069, #4310, #4808).
2. **60 saniyede başlangıç:** 3 satır kurulum + ilk reaktif çıktı.
3. **5 dakikada gerçek ekran:** async veri (`refresh` vs `reload`), liste/sayfalama, bir action ile mutation.
4. Beş çekirdek kavramın kısa tanımı + her biri için çalışan örnek.
5. Tarifler: pagination, optimistic update, concurrency stratejileri, offline, background, mevcut paketlerle birlikte yaşama.
6. Opsiyonel import haritası (`vega/query.dart` vb.) — kullanıcı ihtiyaç duymadığı şeyi görmez.
7. **Doğruluk garantileri ve ölçüm protokolü** — pazarlama sayısı yok, neyin nasıl ölçüldüğü var.
8. Hata kodu kataloğu `VG0xx`: her hata = kod + neden + nasıl düzeltilir + link.
9. Rosetta Stone (Provider/Riverpod/Bloc → Vega), sürüm politikası, yönetişim, lisans.

**Docs sistemi:**
- README kod blokları `example/` dosyalarından üretilir ve CI'da derlenir.
- API docs: public sembollerin %100'ü belgeli (pub eşiği %20), `{@example}` gerçek dosyalardan.
- `doc/` → sürümlü rehber sitesi; `llms.txt` docs build'inden otomatik üretilir.
- `skills/vega-*/SKILL.md` — Dart'ın resmi skill yolu (`dart run skills@ get`); kod blokları CI'da analiz edilir.
- Tek kaynaktan üretilen hata kodu listesi; kırık link kontrolü; `dart doc` uyarısı sıfır; `pana` 160/160 kontrolü.
- Migrasyon rehberi `skills/vega-migrate` ile eşlenir.

## 6. Doğruluk sınırı

**Doğrulanan:** `vega`/`vega_lint` pub.dev'de boş; `nova` alınmış; pub puanları; analyzer plugin ve DevTools dağıtım kuralları; skill dosyası standardı; Dart 3.14.1 / Flutter 3.50; tüm issue numaraları. **Öneri:** paket sayısı, API kataloğu, faz sınırları, README yapısı. **DOĞRULANAMADI:** ticari marka durumu, performans çarpanları, AI skill dosyalarının benimseme etkisi, 120 FPS hedefinin gerçek cihaz sonucu.

İstersen bir sonraki adımda README'nin gerçek içeriğini ve `vega_lint`'in ilk 3 kuralının spesifikasyonunu yazabilirim — yine kod uygulaması değil, doküman/kural tanımı olarak.
