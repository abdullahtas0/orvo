# vega araç zinciri doğrulaması (01.12.2026)

Ortam: yerel **Flutter 3.50.0 / Dart 3.14.0** (`/Users/abdullahtas/Development/flutter`). Komutlar scratchpad'de açılan geçici paketlerde (`dt/`, `fpkg/`, `lintp/`, `unpack/`) çalıştırıldı. Repoya dokunulmadı. GitHub API çağrılarının hepsi `GH_TOKEN=$(gh auth token --user abdullahtas0) gh api ...` ile yapıldı.

---

## 0. Dokümanlarımızdaki yanlış veya eskimiş iddialar

| # | Dosya | İddia | Doğrusu ve kaynağı |
|---|---|---|---|
| 1 | `docs/adr/0002-paket-sayisi-ve-isim.md` (gerekçe 2) | "Analyzer'a bağlı paketler web/Wasm puanı alamıyor (riverpod_lint 130/160, signals_lint 140/160). Ana pakete girerse ana paket de 160'ı kaybeder." | **Yanlış.** pana'da web desteği olmayan bir paket Platform kategorisinden **20/20** alıyor. Kaynak: pana `lib/src/report/multi_platform.dart`; ayrıca riverpod_lint ve signals_lint skor sayfalarında "Platform support 20 / 20, Supports 5 of 6". riverpod_lint 30 puanı dokümantasyondan (0/20: örnek yok, `main`/`plugin` belgesiz) ve statik analizden (40/50) kaybediyor. signals_lint ise pubspec'ten (0/10) ve bağımlılıklardan (0/10) kaybediyor. Analyzer `vega`'ya girerse puan düşmez, ama `platform:web` ve `is:wasm-ready` etiketleri kaybolur. ROADMAP 1.0 kriterini bozan şey bu. Paketi ayırma kararı doğru, yalnızca gerekçe "puan" değil "web desteği ve wasm-ready etiketi" olmalı. |
| 2 | `docs/adr/0002-paket-sayisi-ve-isim.md` | "flutter_riverpod'un 140/160'ta kalmasının ve web uyumsuz sayılmasının sebebi `flutter_test`'i normal bağımlılık olarak alması" | **Yarısı yanlış.** Web uyumsuzluğunun sebebi gerçekten bu (`flutter_riverpod/src/core.dart → flutter_test → … → dart:io`). Ama 20 puanlık kayıp **statik analizden** geliyor: "Pass static analysis 30 / 50 … Found 5 issues". Platform yine 20/20 (pub.dev/packages/flutter_riverpod/score). |
| 3 | `docs/research/2026-11-30-isim-ve-nihai-plan-vega.md` §1 | "Analyzer runtime'a girerse web/Wasm puanı kaybolur." | 1 ile aynı düzeltme: kaybolan puan değil, web ve wasm-ready etiketi. |
| 4 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` (bulgular ve §5) | "Analyzer'a bağlı paketler web/Wasm puanını alamıyor"; §5 tablosunda "Web **alamaz** … kabul edilen maliyet" | Puan maliyeti **0**. Bkz. 1. |
| 5 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` §5 | "Puanlama 6 kategoriden oluşur, toplam 160. Kategori başına puan dağılımını sayfadan çıkaramadım." | Yardım sayfası "six categories" diyor, ama pana raporunda **5 bölüm** var: Conventions 30, Documentation 20, Platform 20, Static analysis 50, Up-to-date deps 40 (toplam 160). "Modern toolchains" ayrı bir kategori değil, Platform bölümünün içinde. Ayrıntı §3'te. |
| 6 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` (bulgular) | Plugin bağımlılıkları "`analysis_server_plugin ^0.3.0`, `analyzer_plugin ^0.13.0`, `analyzer ^8.0.0`" | **Eskimiş.** Bu sürümler dart.dev'deki örnekten geliyor (sayfa en son 2026-06-24'te güncellenmiş). Bugün `analysis_server_plugin` **0.3.26** (2026-10-29). Bu sürüm **`analyzer: 14.7.0`** ve **`analyzer_plugin: 0.14.20`** sürümlerini birebir sabitliyor, SDK aralığı `^3.13.0`. Dart 3.14 analysis server'ı da kendi içinde `analysis_server_plugin: ^0.3.21-dev` kısıtını koyuyor (snapshot'taki gömülü pubspec'ten). `analyzer ^8.0.0` ile çözümleme başarısız olur. |
| 7 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` §4.3 | "`dev_dependencies`'e `nova_state_lint` eklenir" | **Gerekmiyor.** `analysis_options.yaml` içindeki `plugins:` yeterli. Analysis server, bu plugin'lere bağımlı sentetik bir paket oluşturup `dart pub upgrade` ile çözüyor (`analysis_server_plugin/doc/using_plugins.md`). Eklemenin zararı yok. |
| 8 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` §5 ve `…-isim-ve-nihai-plan-vega.md` §6 | "Son stabil Dart (3.14.1)", "Dart 3.14.1 / Flutter 3.50 doğrulandı" | Bugün son stabil **Dart 3.14.2**. dart-archive `stable/release/latest/VERSION`: `"version": "3.14.2", "date": "2026-12-01"`. Flutter stable **3.50.1** (releases_macos.json, 2026-11-20). Yerelde 3.50.0 kurulu ve `flutter` güncelleme uyarısı veriyor. pub.dev'in skor sayfaları şu an "Pana 0.23.19, Flutter 3.50.0, Dart 3.14.0" ile analiz ediyor. |
| 9 | `docs/PLATFORMS.md` §6 | `flutter test --platform chrome` ve `--platform chrome --wasm` her PR'da | Komutlar **çalışıyor** (§1'de çıktısı var). Ama `--platform` gizli bir seçenek ve yardım metni şöyle: "**(deprecated)** Run tests using the Google Chrome web browser. This value is intended for testing the Flutter framework itself and **may be removed at any time**." Kaynak kod yorumu da: "--platform is not supported to be used by Flutter developers" (`flutter_tools/lib/src/commands/test.dart:217-233`). Bu bir risk olarak işaretlenmeli. Flutter'sız çekirdek için `dart test -p chrome` ve `-c dart2wasm` yedek olarak kullanılmalı. |
| 10 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` §2 | "`background.dart` için `dart.library.isolate` koşullu importu gerekir, çünkü … dart2wasm'de bu değer `false`" | Eksik. `dart.library.isolate` **dart2js'te de** `false`. Önerilen kalıp: varsayılan dosya + `if (dart.library.io)` / `if (dart.library.js_interop)`. Flutter de bunu kullanıyor: `import '_isolates_io.dart' if (dart.library.js_interop) '_isolates_web.dart'`. `dart.library.html` **asla** kullanılmamalı (bkz. §2). ADR-0016'daki ifade doğru. |
| 11 | `docs/research/2026-11-30-urun-yapilandirma-raporu.md` §4.4 | "Arşivin içine konan build çıktısının boyuta ve puana etkisini doğrulamadım" | Artık doğrulandı. `riverpod-3.5.0` arşivi 49 MB'lık bir `extension/devtools/build/` içeriyor ve paket yine **160/160** ve `is:wasm-ready` (`dart pub unpack riverpod`, `/api/packages/riverpod/score`). |
| 12 | `docs/ROADMAP.md` 1.0 ("Chrome/Safari/Firefox") ve `docs/PLATFORMS.md` §6 | Örtük olarak Safari ve Firefox'ta da Wasm varsayılıyor | Not eklenmeli. Flutter 3.50'de `--wasm` ile derlenen uygulama Safari (26.2+) ve Firefox'ta (147+) **varsayılan olarak dart2js'e düşüyor** (`wasmAllowList.webkit/gecko: false`). Wasm yolunu bu tarayıcılarda test etmek için `wasmAllowList` açılmalı (docs.flutter.dev/platform-integration/web/wasm, 2026-11-30). |

Doğrulanıp **doğru** çıkanlar: `kIsWasm` `constants.dart:95`'te const; `compute` web'de ana thread'de çalışıyor; skill dizin düzeni ve `dart run skills@ get`; plugin girişi `lib/main.dart` ve `plugin` değişkeni; `plugins:` sözdizimi; DevTools `extension/devtools/` (config.yaml + build/); `topics` en fazla 5; `vega`/`vega_lint` için 2 paket gerekçesinin özü.

---

## 1. Test ve derleme komutları

**`flutter test` (yerel `--help`):**
```
--wasm    Compile to WebAssembly rather than JavaScript.
          See https://flutter.dev/to/wasm for more information.
```
`--platform` yalnızca `flutter test -v --help` ile görünüyor:
```
--platform    Selects the test backend.
      [tester] (default)    Run tests using the VM-based test environment.
      [chrome]              (deprecated) Run tests using the Google Chrome web browser. This value is intended for testing the Flutter framework itself and may be removed at any time.
```
Kaynak: `test.dart:651-652`: `if (!isWeb && useWasm) throwToolExit('--wasm is only supported on the web platform');`. Yani tam bayrak **`flutter test --platform chrome --wasm`**. `--wasm` tek başına hata verir.

**Gerçek çalıştırma** (scratchpad'deki `fpkg`, `flutter create --template=package`):
```
flutter test                          → RESULT io=true  isolate=true  js_interop=false html=false kIsWeb=false kIsWasm=false  All tests passed!
flutter test --platform chrome        → RESULT io=false isolate=false js_interop=true  html=true  kIsWeb=true  kIsWasm=false  All tests passed!
flutter test --platform chrome --wasm → RESULT io=false isolate=false js_interop=true  html=false kIsWeb=true  kIsWasm=true   All tests passed!
```

**`flutter build web --help`:**
```
--wasm                 Compile to WebAssembly (with fallback to JavaScript).
--[no-]strip-wasm      Whether to strip the resulting wasm file of static symbol names. (defaults to on)
--[no-]wasm-dry-run    Compiles wasm in dry run mode during JS only compilations. (defaults to on)
```
docs.flutter.dev/platform-integration/web/wasm: "add the `--wasm` flag to the existing `flutter build web` command". Bu derleme komutu bir uygulama gerektirir, yani `example/` üzerinde koşar. Derlemeyi yerelde çalıştırmadım, yalnızca bayrağı doğruladım.

**`dart test --help`** (package:test 1.33.0):
```
-p, --platform   [vm (default), vm-asan, vm-msan, vm-tsan, chrome, firefox, safari, edge, node]
                 [chrome]: dart2js (default), dart2wasm
                 [firefox]: dart2js (default), dart2wasm
                 [safari]: dart2js (default)
                 [node]: dart2js (default), dart2wasm
-c, --compiler   [dart2js, dart2wasm, exe, cli, kernel, source]  ([<platform-selector>:]<compiler>)
```
Komutlar `dart test`, `dart test -p chrome` ve `dart test -p chrome -c dart2wasm`. Üçü de çalıştırıldı ve geçti (§2). **Flutter paketi içinde** (`fpkg`) Flutter import etmeyen `lib/src/core` testleri `dart test` ve `dart test -p chrome -c dart2wasm` ile geçti. Tek koşul `package:test`'in dev_dependency olması (`flutter pub add dev:test`). PLATFORMS §6'daki "Dart VM: `dart test` (core)" satırı uygulanabilir.

## 2. Conditional import değerleri

`bool.fromEnvironment` ile ölçüldü (`dt/test/libs_test.dart`, `fpkg/test/libs_test.dart`):

| Anahtar | VM | dart2js (`-p chrome`) | dart2wasm (`-c dart2wasm`) |
|---|---|---|---|
| `dart.library.io` | true | false | false |
| `dart.library.isolate` | true | false | false |
| `dart.library.js_interop` | false | true | true |
| `dart.library.html` | false | **true** | **false** |
| `dart.library.ffi` | true | false | false |
| `dart.tool.dart2wasm` | false | false | true |

SDK `lib/libraries.json` ile tutarlı: `_dart2js_common` ve `wasm_common` altında `io` ve `isolate` için `"support_conditional_import": false` var; `html` yalnızca dart2js ve dartdevc'de tanımlı. dart.dev/web/wasm (2026-11-10): "`dart.library.isolate` evaluates to `false` in conditional imports."

**Önerilen kalıp** (dart.dev/tools/pub/create-packages, 2026-11-18):
```dart
export 'src/hw_none.dart' // Stub implementation
    if (dart.library.io) 'src/hw_io.dart' // dart:io implementation
    if (dart.library.js_interop) 'src/hw_web.dart'; // package:web implementation
```
Flutter framework de aynı kalıbı kullanıyor (varsayılan io dosyası + `if (dart.library.js_interop)`): `foundation/isolates.dart:13`, `platform.dart:9`, `timeline.dart:10`. `dart.library.html` dart2js'te true, Wasm'da false olduğu için Wasm'da yanlış dosyayı seçer. pana da `wasm` runtime'ında eski web kütüphanelerini (`html`, `js`, `js_util`, …) `disallowedConfigurationLibs` olarak işaretliyor (`pana/lib/src/tag/_specs.dart`). Ek olarak `flutter test --no-deprecated-js-interop` ile bu kütüphaneler dart2js'te de "resolve to false" olur (gizli yardım metni).

**`kIsWasm` const mı?** Evet. `packages/flutter/lib/src/foundation/constants.dart:95`: `const bool kIsWasm = bool.fromEnvironment('dart.tool.dart2wasm');` ve `:83`: `const bool kIsWeb = bool.fromEnvironment('dart.library.js_interop');`. Testte `const wasmConst = kIsWasm;` derlendi. docs.flutter.dev önerisi: `const isRunningWithWasm = bool.fromEnvironment('dart.tool.dart2wasm');`.

## 3. pub.dev puanlaması (160)

pub.dev/help/scoring: "Pub points are awarded in six categories", ama sayfada puan değeri yok. Puanlar pana raporlarından (`pub.dev/packages/flutter_bloc/score`, Pana 0.23.19) ve pana kaynağından alındı:

| Bölüm | Puan | Alt kalemler |
|---|---|---|
| Follow Dart file conventions | 30 | geçerli pubspec 10, README 5, CHANGELOG 5, OSI lisansı 10 |
| Provide documentation | 20 | public API'nin en az %20'si dartdoc'lu: 10; örnek: 10 |
| Platform support | 20 | aşağıya bakın |
| Pass static analysis | 50 | "code has no errors, warnings, lints, **or formatting issues**" (`lints_core` ile; flutter_riverpod 5 sorunla 30/50, riverpod_lint 16 sorunla 40/50) |
| Support up-to-date dependencies | 40 | bağımlılıkların hepsi en son sürümde 10, en son stabil Dart/Flutter 10, **"Compatible with dependency constraint lower bounds" 20** (`pub downgrade` sonrası statik analiz hatası olmamalı) |

**Platform ve Wasm** (pana `multi_platform.dart`):
```dart
if (officialTags.where((tag) => tag.startsWith('platform:')).isEmpty) { score = 0; }
else if ((hasWebPlatform && !isWasmReady) || isDarwinLegacyNativeBuild) { score = 10; } // partial
else { score = 20; }
```
- Platform, "transitive import graph of the top-level libraries" ile tespit ediliyor (scoring sayfası).
- Web desteklenip **Wasm-ready değilse 10/20**. Web hiç desteklenmezse **20/20**. vega web destekleyeceği için wasm-ready olmak zorunlu, yoksa 10 puan kaybeder.
- Wasm-ready tanımı: pana'nın `wasm` runtime'ı `{async, collection, convert, core, developer, math, typed_data, ui, ui_web, js_interop, js_interop_unsafe}` kütüphanelerine izin veriyor ve eski web kütüphanelerini konfigürasyonda yasaklıyor. dart.dev/web/wasm: "A package is wasm-ready when it doesn't import legacy web or interop libraries such as dart:html, dart:js, or package:js."
- SwiftPM yalnızca iOS/macOS plugin'leri için geçerli, vega'yı etkilemez.
- Referanslar: flutter_bloc 160 (`platform:web`, `is:wasm-ready`); riverpod (saf Dart) 160 ve wasm-ready; flutter_riverpod 140; riverpod_lint 130; signals_lint 140.

**vega_lint için ders:** riverpod_lint, `example/` olmadığı ve `main`/`main.plugin` belgesiz olduğu için 20 puan kaybetti. vega_lint'te `example/` (ör. `example/README.md`) olmalı, `lib/main.dart` ve `plugin` değişkeni belgelenmeli.

## 4. Analyzer plugin

- **Asgari Dart:** "Support for analyzer plugins was added in Dart 3.10." (dart.dev/tools/analyzer-plugins, 2026-06-24). Paketteki doküman: "Analyzer plugins are supported starting in Dart 3.10 (Flutter 3.38)." Dart 3.13.2 "Deprecates the legacy analyzer plugin system" (SDK CHANGELOG).
- **Sürümler (pub.dev API, bugün):** `analysis_server_plugin` 0.3.26 (sdk `^3.13.0`, `analyzer: 14.7.0` ve `analyzer_plugin: 0.14.20` birebir sabit), `analyzer` 14.7.0, `analyzer_plugin` 0.14.20. CHANGELOG her yamada analyzer'ı birebir yeniden sabitliyor (0.3.25 → 14.6.0, 0.3.24 → 14.5.0, …). Dart 3.14 server'ının gömülü kısıtı `analysis_server_plugin: ^0.3.21-dev`. Paketin kendi dokümanı: "The version of the analyzer package needs to move lockstep with the Dart SDK." Örnek: riverpod_lint `analysis_server_plugin ^0.3.0`, `analyzer >=13.0.0 <15.0.0`, `analyzer_plugin ^0.14.0` kullanıyor.
- **Giriş noktası:** "One source file is required, at `lib/main.dart`" ve "a top-level variable in this file called `plugin`". Sınıf `Plugin`'den türetilir ve `register(PluginRegistry)` override edilir.
- **`analysis_options.yaml`** (yalnızca kökte; iç içe dosyalarda "cannot be enabled, disabled, or otherwise specified"):
  ```yaml
  plugins:
    vega_lint: ^1.0.0        # veya  path: /abs/path   veya git
    # lint'ler varsayılan kapalı, warning'ler varsayılan açık:
    # vega_lint:
    #   diagnostics:
    #     rule_1: true
  ```
  `plugins` en üst seviye bir anahtar (eski sistemde `analyzer:` altındaydı). Bastırma: `// ignore: vega_lint/some_code`. `plugins` değiştikten sonra analysis server yeniden başlatılmalı.
- **Quick fix ve assist:** Destekleniyor. `PluginRegistry` API'si: `registerWarningRule`, `registerLintRule`, `registerFixForRule(DiagnosticCode, ProducerGenerator)`, `registerAssist(ProducerGenerator)` (`analysis_server_plugin-0.3.26/lib/registry.dart`). Fix'ler IDE'de görünür. Diagnostic'ler `dart analyze` / `flutter analyze`'da da raporlanır. `CorrectionApplicability.singleLocation` ve `acrossSingleFile` kullanılabiliyor. `dart fix` CLI desteği **DOĞRULANAMADI** (dokümanda geçmiyor).
- Test rehberi: `doc/testing_rules.md`. Plugin isolate'inde `print` çalışmaz.

## 5. DevTools uzantıları

- `devtools_extensions` **0.5.1** (2026-05-04, sdk `>=3.6.0`, flutter `>=3.27.1`).
- Yerleşim: `extension/devtools/config.yaml` ve `extension/devtools/build/`.
- `config.yaml` alanları (README): `name` **(required)**, `issueTracker` **(required)**, `version` **(required)**, `materialIconCodePoint` **(required)**, `requiresConnection` (optional, varsayılan `true`). "It is important that you use the exact file name and field names as shown". riverpod 3.5.0'daki örnek: `name: riverpod`, `version: 1.0.0`, `materialIconCodePoint: '0xf39f'`, `requiresConnection: true`.
- Derleme: `dart run devtools_extensions build_and_copy --source=. --dest=../vega/extension/devtools`. Doğrulama: `dart run devtools_extensions validate --package=../vega`. Uzantı bir Flutter web uygulaması (`flutter create --template app --platforms web`). Önerilen yapıda uzantının kaynağı yayınlanan paketin **dışında** durur, `build/` ise içine kopyalanır. `build/` gitignore edilirse `extension/devtools/.pubignore` içine `!build` yazılmalı.
- **Saf Dart paket uzantı taşıyabilir mi?** Evet, fiilen. `riverpod` 3.5.0'ın Flutter bağımlılığı yok ve `extension/devtools/` taşıyor. README de "In the Dart package that will provide the DevTools extension" diyor. Resmi dokümanda açık bir cümle yok.
- **Kullanıcı nasıl açar?** "If your app depends on a package that provides a DevTools extension, the extension automatically shows up in a new tab" ve "You need to manually enable the extension before it loads for the first time". Durum `devtools_options.yaml`'a yazılıyor (`extensions: - provider: true`). docs.flutter.dev/tools/devtools/extensions, 2026-05-05.

## 6. Paket agent skill'leri (dart.dev/tools/pub/package-skills, 2026-11-02)

- Düzen: paket kökünde `skills/`. Her alt dizin bir skill, içinde `SKILL.md` var; isteğe bağlı `scripts/`, `references/`, `assets/` olabilir. Dizin adı paket adıyla başlamalı, alt çizgiler isteğe bağlı olarak tireye çevrilebilir, ardından `-` gelir: `my_package-routing` veya `my-package-routing`. `routing` geçersiz. vega için `skills/vega-core/SKILL.md` doğru.
- Frontmatter: `name` (`<package_name>-<skill_name>`) ve `description`. Sayfa bunları açıkça "required" diye işaretlemiyor. `SKILL.md` 500 satırın altında tutulmalı.
- Kurulum: `dart run skills@ get` (`--all`, `get <package>`, `list`, `prune`, `remove`). Yazar tarafı: `dart run skills@ create -n <ad> -d "<açıklama>"`. Hedef dizin tüketicinin `.agents/skills/` dizini. `dart pub publish`, `skills/`'i arşive otomatik ekliyor. Lint için `dart pub add dev:skills_lint`. `skills` paketi 1.0.4 (sdk `^3.10.0`).
- **Asgari Dart:** sayfada yazmıyor. `dart run <package>@<descriptor>` sözdizimi **Dart 3.12.0**'da eklendi (SDK CHANGELOG 3.12.0: "Added support for running remote package executables directly using the `dart run <package>@<descriptor>` syntax"). Yani `dart run skills@ get` için Dart 3.12+ gerekiyor. `skills` paketinin kendisi 3.10+ istiyor. Bu, CHANGELOG'dan yapılmış bir çıkarım; skills sayfasında açıkça yazmıyor.

## 7. Dil özellikleri ve `package:listen`

| Özellik | Kararlı olduğu sürüm | Kaynak |
|---|---|---|
| Dot shorthands | **3.10** | SDK CHANGELOG 3.10.0: "Dart 3.10 adds dot shorthands" |
| (3.11'de yeni dil özelliği yok) | — | evolution sayfası: "Dart 3.11 introduces no new language features" |
| Private named parameters | **3.12** | CHANGELOG 3.12.0: "Dart now supports private named parameters" |
| Primary constructors (+ gövdede `new`/`factory` ile kısa yapıcı sözdizimi) | **3.13** | CHANGELOG 3.13.0: "Dart 3.13 adds primary constructors to the language" |
| (3.14'te yeni dil özelliği yok; `dart migrate` komutu eklendi) | — | evolution: "Dart 3.14 introduces no new language features" |
| 3.15 (yayınlanmadı): `this` promotion, tek `show`/`hide` | — | evolution, "tentative" |

Yerel test: `class Point(final int x, final int y);`, `Box({required this._size})`, `Color c = .red;` ve `[1, ?maybe]` sdk `^3.14.0` ile çalıştı. sdk `^3.12.0` ile primary constructor şu hatayı verdi: "requires the 'primary-constructors' language feature … minimum SDK constraint to 3.13.0". Private named parameter hata vermedi. Augmentation ve makro: dil sayfalarında yok, **stabil değil**.

**`package:listen`:** mevcut. pub.dev API: sürüm **1.0.1** (2026-07-31), yayıncı **flutter.dev**, açıklama "A package to notify state changes to interested listeners in pure Dart.", repo `github.com/flutter/core-packages/tree/main/packages/listen`. Yerel SDK `packages/flutter/lib/foundation.dart:14`: `export 'package:listen/listen.dart' show ChangeNotifier, Listenable, ValueListenable, ValueNotifier;`. Flutter pubspec'inde `listen: ^1.0.1`. Saf Dart çekirdek, `Listenable`/`ValueNotifier` için Flutter'a bağlanmadan `listen`'i kullanabilir. riverpod 3.5.0 da buna bağımlı.

## 8. CI (GitHub Actions)

- **subosito/flutter-action:** son sürüm **v2.23.0** (2026-03-25), major `@v2`. README: "It works on Linux, Windows, and macOS." Girdiler (`action.yaml`): `channel` (stable), `flutter-version`, `flutter-version-file` (pubspec/.fvmrc; Windows'ta `yq` otomatik kurulur), `architecture`, `cache`, `cache-key`, `cache-path`, `pub-cache`, `pub-cache-key`, `pub-cache-path`, `dry-run`, `git-source`.
- **reactivecircus/android-emulator-runner:** **v2.38.0** (2026-07-05), `@v2`. Girdiler: `api-level`, `target`, `arch`, `profile`, `script`, `disable-animations`, `emulator-options`, `ram-size`, `disk-size`, `avd-name`, `force-avd-creation`, `emulator-boot-timeout`, `pre-emulator-launch-script` ve diğerleri. README `ubuntu-latest` öneriyor ve önce KVM'nin açılmasını istiyor (`/etc/udev/rules.d/99-kvm4all.rules` + `udevadm trigger --name-match=kvm`). "Don't keep activities" için `script` içinde `adb shell settings put global always_finish_activities 1` kullanılabilir. Bu komut resmi kaynakta doğrulanmadı.
- **iOS simülatör:** `macos-latest` = macOS 26 arm64 (runner-images README). Görüntüde Xcode ve iOS 26 SDK var. Simülatör `xcrun simctl` ile başlatılır veya üçüncü taraf `futureware-tech/simulator-action@v6` (2026-10-03) kullanılır. Ardından `flutter test integration_test -d <sim-id>`. Belirli simülatör runtime listesi **DOĞRULANAMADI**.
- **Linux masaüstü:** docs.flutter.dev/platform-integration/linux/setup (2026-09-10): `sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev`. Entegrasyon testi X server ister: "set the integration test to work with the xvfb-run tool", örnek `flutter test integration_test -d linux -r github` (docs.flutter.dev/testing/integration-tests, 2026-09-29). Yani `xvfb-run flutter test integration_test -d linux`. Aksi halde "Error waiting for a debug connection".
- **Windows:** `windows-latest` = Windows Server 2025 + VS 2026; `windows-11-arm` da var. Görüntüde Chrome, ChromeDriver, Firefox ve GeckoDriver var. Komut `flutter test integration_test -d windows`.
- **macOS masaüstü:** `flutter test integration_test -d macos` (dokümanda `flutter test integration_test/app_test.dart`).
- **Web entegrasyon:** `flutter test integration_test -d chrome` dokümanda **yok**. Resmi yol: `chromedriver --port=4444`, ardından `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart -d chrome` (headless için `-d web-server`). `flutter drive --help`: `--browser-name [chrome (default), edge, firefox, safari, ios-safari, android-chrome]`, `--driver-port` (4444), `--[no-]headless`, `--wasm`. Runner görüntülerinde hazır sürücüler var: Ubuntu 26.04'te Chrome/ChromeDriver 158 ve Firefox/Geckodriver; macOS 26'da Safari 27.2, SafariDriver, Chrome ve Firefox (`CHROMEWEBDRIVER` ortam değişkeni tanımlı).
- Diğer: `actions/checkout` v7.0.1, `nanasess/setup-chromedriver` v3.1.0, `browser-actions/setup-chrome` v2.2.0. `ubuntu-latest` artık Ubuntu 26.04.

## 9. Paket yerleşim kuralları

- **`example/`** (dart.dev/tools/pub/package-layout, 2026-10-01). pub.dev aşağıdaki listede bulduğu ilk dosyayı Example sekmesinde gösterir:
  1. `example/example[.md]`
  2. `example[/lib]/main.dart`
  3. `example[/lib]/<package>.dart`
  4. `example[/lib]/<package>_example.dart`
  5. `example[/lib]/example.dart`
  6. `example/README[.md]`

  Örnek yoksa dokümantasyonda 0/10 alınır (riverpod_lint: "No example found").
- **`topics`:** "Tag each package with at most **5** topics". 2–32 karakter, yalnızca `a-z0-9-`, harfle başlar, `--` olmaz (dart.dev/tools/pub/pubspec, 2026-06-22). Rapordaki `[state-management, reactive, flutter, async, cache]` 5 tane, geçerli.
- **`platforms:`:** üst seviye, değeri boş anahtarlar (`android:`, `ios:`, `linux:`, `macos:`, `web:`, `windows:`). Dart 2.16'dan beri var ve tespit edilen platformu ezer. Yalnızca tespit yanlışsa kullanılmalı. vega'da kullanmaya gerek yok; vega_lint'te de gerek yok, çünkü web yokken zaten 20/20.
- `screenshots` en fazla 10, her biri en fazla 4 MB. Package layout sayfası `skills/` dizinini anıyor, `extension/` dizinini anmıyor.

## 10. pana

- Son sürüm **0.23.19** (2026-09-01, sdk `^3.11.0`, yayıncı tools.dart.dev). pub.dev şu an bunu kullanıyor. Yerelde global olarak `pana 0.23.19` kurulu.
- Çalıştırma (scoring sayfası): `cp -r <pkg> /tmp/<pkg>` ("pana will make modifications to the package"), `dart pub global activate pana`, `dart pub global run pana /tmp/<pkg>`.
- CI için faydalı seçenekler (README): `--exit-code-threshold` ("exit code will indicate if (max - granted points) > threshold"), `-j/--json`, `--flutter-sdk`, `--dart-sdk`, `--[no-]dartdoc`, `--project-root` (workspace içindeki paketler için).
- CI'da 160 için ayrıca gerekenler: `dart format --set-exit-if-changed` (statik analizde formatlama sorunu da puan kesiyor) ve `pub downgrade` + analiz (alt sınır uyumu 20 puan).

---

## DOĞRULANAMADI

- Analyzer plugin fix'lerinin `dart fix` CLI ile uygulanıp uygulanamadığı.
- Package skills sayfasında frontmatter alanlarının "zorunlu" olup olmadığı ve resmi asgari Dart sürümü. 3.12 değeri CHANGELOG'dan yapılmış bir çıkarım.
- DevTools uzantısını saf Dart paketin taşıyabileceğine dair resmi dokümanda açık bir cümle. Fiilen riverpod örneğiyle doğrulandı.
- macOS runner'daki iOS simülatör runtime listesi ve Android'de "Don't keep activities" ayarı için resmi bir adb komutu.
- `flutter build web --wasm` yerelde çalıştırılmadı, yalnızca `--help` ile doğrulandı.
- pub.dev yardım sayfasındaki "six categories" ifadesinin altıncı kategorisi. Rapor 5 bölüm gösteriyor.
