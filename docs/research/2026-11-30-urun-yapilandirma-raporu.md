# Ürün yapılandırması raporu: paket sayısı, isim, API, dokümantasyon, kurulum (30.11.2026)

Bu rapor yalnızca ürün yapılandırmasını ele alıyor. Mimari, red team ve yol haritası başka worker'larda.
Kanıtlar bugün canlı olarak alındı: pub.dev API'si (`/api/packages/<ad>`, `/api/packages/<ad>/score`, `/api/search`), pub.dev/help/scoring, dart.dev/tools/analyzer-plugins, dart.dev/tools/pub/package-layout, dart.dev/tools/pub/package-skills.

## Bu turun kanıtla değişen bulguları

- **`nova` adı pub.dev'de alınmış.** Paket bir Ethereum cüzdan kütüphanesi. Durumu `isDiscontinued: true`, son sürümü 0.0.1+3 (2023-03-08), SDK aralığı `<3.0.0` (kaynak: pub.dev/api/packages/nova). Ad yeniden alınamıyor gibi görünüyor ama bunu kesin olarak doğrulayamadım. Pratikte kullanılamaz kabul edilmeli.
- **Tek bir web dışı import platform puanını düşürüyor.** Puanlar ve platform etiketleri şöyle:
  - flutter_bloc: **160/160**, `platform:web` ve `is:wasm-ready` var.
  - flutter_riverpod: **140/160**, `platform:web` etiketi yok.
  - riverpod_lint: **130/160**, web yok.
  - signals_lint: **140/160**, web yok.

  Analyzer'a bağlı paketler web/Wasm puanını alamıyor. flutter_riverpod'un neden 20 puan kaybettiğini doğrulayamadım; yalnızca web etiketinin eksik olduğu kesin.
- **Analyzer plugin kendi başına bir paket olmalı.** dart.dev'e göre plugin "standart bir Dart paketi". Bağımlılıkları `analysis_server_plugin ^0.3.0`, `analyzer_plugin ^0.13.0` ve `analyzer ^8.0.0`. Giriş noktası paketin **`lib/main.dart`** dosyasında olmalı ve orada `plugin` adlı bir üst düzey değişken bulunmalı. Plugin, `analysis_options.yaml` içindeki `plugins:` bölümünde paket adı ve sürüm aralığıyla açılıyor.
- **Dart artık pakete skill dosyası koymayı resmi olarak destekliyor.** Skill'ler paket kökündeki `skills/<paket_adı>-<skill>/SKILL.md` yoluna konuyor. Dizin adı paket adıyla başlamak zorunda. Kullanıcı bunları `dart run skills@ get` ile kuruyor (dart.dev/tools/pub/package-skills). Bu, riverpod #4758'in (20 tepki) istediğini birinci taraf yolla karşılıyor.

---

## 1. Paket adı ve pub.dev kimliği

| Aday | pub.dev durumu (canlı) | Artı | Eksi |
|---|---|---|---|
| `nova` | **Alınmış** (discontinued) | — | Kullanılamaz |
| `nova_state` | Boş (404) | Marka korunur, "state" sözcüğü aramada işe yarar | `q=nova` araması 10+ `nova_*` paketi döndürüyor (nova_ui, nova_drawer, …), yani gürültü var |
| `nova_graph` | Boş | Reaktif graf vurgusu | Kullanıcı "graph"ı state ile ilişkilendirmeyebilir |
| `novaflow` | Boş | Tek kelime, kısa skill öneki | Arama yazımı belirsiz |
| `stately` | Boş | Akılda kalıcı | JS dünyasındaki "Stately" (XState) markasıyla karışabilir. Bunu doğrulamadım; hukuki risk açısından kontrol edilmeli |
| `flux_state` | Boş | — | Flux mimarisiyle karıştırılır |

**Öneri: `nova_state`.** Lint paketi de buna göre `nova_state_lint` olur.

Gerekçeler:
- pub.dev araması paket adı, açıklama ve `topics` alanlarıyla eşleşir. Ad içinde "state" geçmesi, `topics: [state-management, reactive, flutter, async, cache]` ile birlikte keşfi iyileştirir. Arama sıralamasının nasıl ağırlıklandırıldığını doğrulamadım.
- Skill dizinlerinde paket önekinin zorunlu olması (`nova_state-query` gibi) yüzünden kısa ve benzersiz bir ad, ajan bağlamında okunabilirliği artırır.
- Yayınlamadan önce son kontrol: `/api/packages/<ad>` 404 dönmeli, GitHub organizasyonu ve alan adı boş olmalı, doğrulanmış yayıncı (verified publisher) kullanılmalı. riverpod `publisher:dash-overflow.net` etiketiyle bunun güven sinyali olduğunu gösteriyor.

## 2. Tek paket içinde modüler sınır

**İlke: kullanıcıya bir import ve beş kavram.**
- Ana import `package:nova_state/nova_state.dart`.
- Beş kavram: `NovaScope` (kök), `ref.watch` (okuma), `Node`/`State` (tanım), `AsyncValue` (async durum), `Action` (yazma/mutasyon).
- Diğer her şey opsiyonel bir kütüphane yolunda durur. Kullanıcı ihtiyacı olana kadar onu görmez. riverpod #4008 (215 tepki, 202 yorum) sadelik kaybını gösteriyor.

| Import yolu | İçerik | Ana export'ta mı? |
|---|---|---|
| `nova_state.dart` | Çekirdek graf, scope/DI, Flutter binding, AsyncValue, action, watchAll | Evet (tek giriş) |
| `query.dart` | Query/cache (staleTime/cacheTime, #1664) | Hayır, opsiyonel |
| `collection.dart` | Liste/sayfalama durumu | Hayır |
| `persist.dart` | `Codec` + `PersistKey` | Hayır (v1.1) |
| `background.dart` | Isolate köprüsü, Wasm için koşullu import | Hayır |
| `testing.dart` | Test kiti: override, fake clock, scheduler pump | Hayır, yalnızca testte import edilir |
| `devtools.dart` | Gözlemci/diagnostic hook'ları (PII filtresiyle, signals #512) | Hayır |
| `interop.dart` | provider/riverpod/bloc köprüleri ve geçiş adaptörleri | Hayır |

Kurallar:
- Tüm uygulama kodu `lib/src/` altında durur. Public yüzey yalnızca kökteki ince barrel dosyaları ve açık `show` listeleriyle belirlenir (package-layout: "başka paketin lib/src'sini asla import etme").
- **Platform güvenliği.** Hiçbir public yol `dart:io` veya `dart:isolate`'i koşulsuz import etmemeli. `background.dart` için `dart.library.isolate` koşullu importu gerekir, çünkü bağlamda dart2wasm'de bu değer `false`. Aksi halde tüm paket web/Wasm puanını kaybeder; flutter_riverpod örneğine bakın.
- **Kavram bütçesi.** Ana barrel'daki public sembol sayısı her sürümde CI'da sayılır. Bütçe aşılırsa PR için gerekçe istenir.

## 3. Dokümantasyon mimarisi

| Belge | Yer | Hedef | Güncel tutma |
|---|---|---|---|
| README | Paket kökü (pub.dev ana sekmesi) | İlk 10 dakika: kurulum, 1 sayaç, 1 async, 1 action, "sonraki adım" linkleri | Kod blokları `example/` dosyalarından çekilir ve CI'da derlenir |
| API docs | pub.dev üzerinde dartdoc, sürüme göre otomatik | Public sembollerin %100'ü belgeli (puan eşiği %20, hedef çok daha yüksek) | `public_member_api_docs` lint'i ve dartdoc `{@example}` ile örnekler gerçek dosyalardan gelir |
| Rehber sitesi | `doc/` (kaynak) → ayrı statik site | Kavramlar, tarifler, performans, benchmark sonuçları | Sürüm başına branch veya etiket. Snippet'ler test edilir |
| `llms.txt` | Docs sitesinin kökü | Ajanların okuyacağı kısa dizin | Docs build'inden üretilir, elle yazılmaz |
| Agent skill'leri | `skills/nova_state-core`, `-async`, `-query`, `-testing`, `-migrate` | Kurallar ve kopyalanabilir örnekler | CI'da her `SKILL.md`'deki Dart blokları çıkarılıp analiz edilir |
| Hata kodu rehberi | Docs'ta `errors/NS0xx` sayfaları | Her runtime assert/hata mesajı bir kod ve link içerir | Kod listesi tek bir kaynaktan üretilir; CI linksiz hatayı yakalar |
| Açıklamalı örnek | `example/` (pub.dev Example sekmesi) | Gerçekçi tek uygulama: liste, sayfalama, mutasyon, offline | `flutter test example/` CI'da koşar |
| Migrasyon rehberi | Docs + `skills/nova_state-migrate` | provider/riverpod/bloc'tan geçiş, adım adım | interop testleriyle eşlenir |
| CHANGELOG | Kök | Puan için zorunlu, kırıcı değişiklikler işaretli | Release akışı kontrol eder |

CI'da docs testleri: snippet derleme, skill kod analizi, kırık link kontrolü, `dart doc` uyarısı sıfır olmalı, `pana` ile 160/160 kontrolü.

## 4. Kurulum (configuration)

En az sürprizli akış:

1. `flutter pub add nova_state`. Tek bağımlılık, codegen yok, `build_runner` yok. Persist ve diğer opsiyonel modüller reflection veya codegen kullanmıyor (bağlamdaki karar 7).
2. `main` içinde uygulamayı tek bir kök `NovaScope` ile sarmak. Başka kök yok, global init yok.
3. Lint isteğe bağlı:
   - `dev_dependencies`'e `nova_state_lint` eklenir.
   - `analysis_options.yaml`'da `plugins: nova_state_lint: ^x.y.z` yazılır (dart.dev formatı).
   - Lint paketi analyzer'a bağlı olduğu için ana pakete asla girmez. Böylece signals #509/#510 türü analyzer kilitlenmeleri runtime kullanıcısını etkilemez.
4. DevTools uzantısı paketin içinde `extension/devtools/` altında gelir (`config.yaml` ve build çıktısı). riverpod 3.5.0 arşivinde aynı düzen var (ortak bağlam). Kullanıcı ilk açılışta uzantıyı etkinleştirir; durum `devtools_options.yaml`'a yazılır (docs.flutter.dev). Arşivin içine konan build çıktısının boyuta ve puana etkisini doğrulamadım.
5. Skill'ler: `dart run skills@ get`.
6. Codemod: `dart run nova_state_lint:migrate`. `bin/` lint paketinde durur, çünkü codemod da analyzer ister. Ana paketin bağımlılık grafını şişirmez.

Codegen: v1'de yok. Augmentations hâlâ yok (#4154), makrolar iptal edildi. Bu nedenle opsiyonel bir codegen ayarı da önerilmiyor.

## 5. Flutter/Dart uyum kontrol listesi (pub.dev/help/scoring)

Puanlama 6 kategoriden oluşur, toplam 160. Kategori başına puan dağılımını sayfadan çıkaramadım.

| Kategori | Gereksinim | nova_state | nova_state_lint |
|---|---|---|---|
| Dart kuralları | OSI onaylı LICENSE, README.md, CHANGELOG.md, geçerli pubspec | Hepsi kökte | Hepsi kökte |
| Dokümantasyon | Örnek (`example/`) ve public API'nin en az %20'si belgeli | `example/` ve %100 hedefi | `example/` (analysis_options örneği) |
| Platform desteği | 6 platform ve web. pub.dev bunu geçişli import grafından tespit eder | dart:io/isolate yalnızca koşullu import → web etiketi | Web **alamaz**: analyzer'a bağlı (riverpod_lint 130 ve signals_lint 140'ın web etiketi yok). Bu kabul edilen bir maliyet |
| Modern araç zinciri | Web destekleyenlere Wasm-ready puanı; SwiftPM yalnızca iOS/macOS **plugin**'leri için | `is:wasm-ready` zorunlu hedef. SwiftPM gerekmez (native kod yok) | Uygulanmaz |
| Statik analiz | `lints` paketinde hata, uyarı ve lint yok | CI'da `flutter analyze` sıfır olmalı | Aynı |
| Güncel bağımlılıklar | Son stabil Dart (3.14.1) ve Flutter (3.50.0), en güncel bağımlılıklar | Bağımlılıklar minimum: yalnızca flutter ve meta/collection | analyzer sürüm kilidi her Dart sürümünde güncellenmeli |

**Paketi bölmek puanı artırmaz.** Her paket kendi başına puanlanır. Ancak analyzer'ı ana pakete koymak ana paketin web/Wasm puanını da düşürürdü. Bu yüzden ayırmak, ana paketin 160 alabilmesinin ön koşulu.

---

## Önerilen paket sayısı: **2**

1. **`nova_state`** (Flutter paketi). Çekirdek graf, scope/DI, Flutter binding, AsyncValue, action, query, collection, persist, background, testing, devtools (hook'lar ve `extension/devtools/`), interop ve `skills/` burada. 13 modülden 11'i opsiyonel import yollarıyla bu tek pakete girer.
2. **`nova_state_lint`** (saf Dart araç paketi). Analyzer plugin (`lib/main.dart`) ve `bin/` altında codemod CLI burada.

Ayırmanın zorunlu gerekçesi kanıtlı:
- (a) dart.dev plugin'i giriş noktası `lib/main.dart` olan ayrı bir paket olarak tanımlıyor.
- (b) Analyzer bağımlılığı web/Wasm platform puanını alamıyor (130 ve 140 örnekleri).
- (c) Analyzer sürüm kilidi runtime kullanıcısına geçmemeli (signals #509/#510).

**Saf Dart çekirdeği ayrı paket yapmak v1'de önerilmiyor.** Bu, riverpod/flutter_riverpod'daki ayrımın karşılığı olurdu. Flutter'a bağlı bir paketi saf Dart kullanıcısı (sunucu/CLI) çözemez; bu bilinen bir pub davranışı. Ancak hedef kitle Flutter ve bu ayrım bir paket daha eklerdi. Saf Dart ihtiyacı kanıtlanırsa v2'de `lib/src/core` olduğu gibi ayrılabilir. Ön koşul: çekirdeğin `package:flutter` import etmemesi, iç yapıda şimdiden lint ile korunmalı.

## Konsolide paketin iskeleti (klasör adları)

```
nova_state/
├── lib/
│   ├── nova_state.dart          (ana barrel: 5 kavram)
│   ├── query.dart · collection.dart · persist.dart · background.dart
│   ├── testing.dart · devtools.dart · interop.dart
│   └── src/
│       ├── core/        (graf, node, scheduler: Flutter import YOK)
│       ├── async/       (AsyncValue, watchAll, iptal)
│       ├── action/
│       ├── scope/       (NovaScope, NovaRef, DI)
│       ├── flutter/     (binding, widget'lar)
│       ├── query/ · collection/ · persist/
│       ├── background/  (io / web koşullu uygulamalar)
│       ├── testing/ · diagnostics/ · interop/
│       └── errors/      (hata kodları NS0xx)
├── extension/devtools/  (config.yaml + build/)
├── skills/              (nova_state-core, -async, -query, -testing, -migrate)
├── example/             (tek açıklamalı uygulama + README.md)
├── doc/                 (rehber kaynakları → docs sitesi, llms.txt)
├── test/ · benchmark/ · tool/  (docs/snippet doğrulayıcı)
├── README.md · CHANGELOG.md · LICENSE · pubspec.yaml (topics, platforms)

nova_state_lint/
├── lib/main.dart        (plugin girişi) + lib/src/rules · fixes
├── bin/migrate          (codemod CLI)
├── example/ · test/ · README.md · CHANGELOG.md · LICENSE
```

## 3 soru

1. Marka kararı: `nova_state` mı, yoksa `nova` ön ekini bırakıp aramada çakışmayan tek kelimelik yeni bir ad mı? `stately` için ticari marka kontrolü yapılsın mı?
2. Saf Dart (sunucu/CLI) kullanımı v1 için gerçek bir hedef mi? Hedefse paket sayısı 3 olur (`nova_state_core` eklenir). Değilse yukarıdaki 2 paketlik öneri geçerli.
3. Test kiti `flutter_test`'e bağlı widget yardımcıları içerecek mi? İçerecekse bunun ana paket bağımlılıklarına ve puana etkisi ayrıca doğrulanmalı. Alternatif: test kiti yalnızca Flutter'dan bağımsız yardımcılar içerir.
