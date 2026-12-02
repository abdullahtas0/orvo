# Sürüm yayınlama

`orvo`'yu pub.dev'e yayınlama adımları. Bir sürüm yayınlandıktan sonra silinemez; en fazla 7 gün içinde geri çekilebilir (retract). Bu yüzden her adım sırayla ve eksiksiz yapılır.

## Ön koşullar
- `main` dalında `ci` ve `e2e` iş akışlarının ikisi de yeşil.
- [ROADMAP.md](ROADMAP.md)'deki 1.0 çıkış kriterleri işaretli. İşaretli olmayan her kriterin gerekçesi yazılı.
- Yayını yapacak kişi pub.dev'de paketin sahibi. İlk yayında paket henüz yok; ilk sürümü yayınlayan hesap sahip olur. Hesap kişisel hesap olmalı (CLAUDE.local.md).

## Adımlar
1. **Sürüm numarası.** `packages/orvo/pubspec.yaml`'daki `version` güncellenir. `CHANGELOG.md`'deki `## Unreleased` başlığı `## X.Y.Z` olur. DevTools uzantısının sürümü `packages/orvo/extension/devtools/config.yaml`'da güncellenir.
2. **DevTools uzantısı.** Derleme repoya girmiyor (yaklaşık 44 MB), yayından hemen önce üretilir:

   ```sh
   cd packages/orvo_devtools_extension
   dart run devtools_extensions build_and_copy --source=. --dest=../orvo/extension/devtools
   dart run devtools_extensions validate --package=../orvo
   ```

   `packages/orvo/.pubignore` bu derlemeyi pakete dahil eder. `.pubignore` olmadan pub `.gitignore`'daki `build/` kuralını uygular ve uzantı boş yayınlanır. Bu hata 02.12.2026'da `--dry-run` ile yakalandı.
3. **Kuru çalıştırma.** `packages/orvo` içinde `dart pub publish --dry-run` uyarısız bitmeli. Arşivde `extension/devtools/build/` olmalı.
4. **Puan.** pana CI'da koşuyor (`pana (pub.dev score)` işi). Yerelde aynı komut: `.github/workflows/ci.yml` içindeki adım. Hedef 160/160 ve `is:wasm-ready`.
5. **Yayın.** `packages/orvo` içinde `dart pub publish`. pub.dev hesabıyla giriş gerekir; bunu proje sahibi kendisi yapar.
6. **Etiket.** Yayınlanan commit `vX.Y.Z` olarak etiketlenir ve etiket push edilir.
7. **Sonrası.**
   - pub.dev'deki sayfada puan ve platform rozetleri kontrol edilir.
   - ROADMAP'teki "pub.dev'de 160/160" kriteri işaretlenir.
   - Bir sonraki sürüm için `CHANGELOG.md`'ye yeni bir `## Unreleased` başlığı açılır.

## Otomatik yayın (ilk sürümden sonra)
pub.dev, GitHub Actions'tan OIDC ile yayına izin veriyor. Bu ancak paket pub.dev'de var olduktan sonra, sahibi paketin Admin sayfasında açınca çalışır. Ayar: repository `abdullahtas0/orvo`, etiket deseni `v{{version}}`.

Açıldıktan sonra yayın, `vX.Y.Z` etiketini push etmekle olur: `.github/workflows/publish.yml` uzantıyı derler, doğrular ve yayınlar. Etiketten önce 1–3. adımlar aynen yapılır (sürüm numarası, CHANGELOG, kuru çalıştırma).
