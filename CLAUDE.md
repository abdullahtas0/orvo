# CLAUDE.md

Bu repo, Flutter için bir state management paketi (`orvo`), DevTools uzantısı, benchmark'lar ve örnek uygulamalar. Bu dosya geliştirme sırasında uyulacak kuralları içerir.

## Önce oku

1. [docs/INVARIANTS.md](docs/INVARIANTS.md): çekirdeğin asla bozmayacağı kurallar
2. [docs/adr/](docs/adr/): kabul edilmiş ve önerilen kararlar
3. [docs/ROADMAP.md](docs/ROADMAP.md): yayınlananlar ve sıradakiler
4. [docs/PLATFORMS.md](docs/PLATFORMS.md): Android, iOS, web (JS/Wasm), macOS, Windows, Linux farkları ve test matrisi
5. [docs/TESTING.md](docs/TESTING.md): test katmanları, derleyici kapsamı, property ve E2E kuralları

## Çalışma kuralları

- **Kararlar ADR ile değişir.** Kabul edilmiş bir ADR'ye aykırı kod yazmayın. Gerekirse önce yeni bir ADR önerin.
- **Spec ve test önce, kod sonra.** Yeni bir davranış için önce değişmez ve test, sonra uygulama yazılır. Değişmez testlerini (`INV-xx`) geçmeyen kod birleştirilmez.
- **Ölçülmeden iddia yok** ([ADR-0013](docs/adr/0013-olcum-kapisi.md)). Dokümana, README'ye veya commit mesajına benchmark'la desteklenmeyen performans iddiası yazmayın.
- **Rakip verisi doğrulanır.** Riverpod/bloc/provider hakkındaki iddialar kaynak koduna (`paket@sürüm:dosya:satır`) veya issue'ya bağlanır. Doğrulanamayan iddia `DOĞRULANAMADI` diye işaretlenir.

## Mimari sınırlar

- `lib/src/core/` asla `package:flutter` veya `dart:ui` import etmez ([ADR-0004](docs/adr/0004-core-flutterdan-bagimsiz.md)).
- Hiçbir public import yolu `dart:io` veya `dart:isolate`'i koşulsuz import etmez. Web ve Wasm her zaman çalışmalı.
- Ana paketin runtime bağımlılıkları yalnızca Flutter SDK, `meta` ve `collection`. Yeni bağımlılık ADR gerektirir.
- Platforma özgü kod yalnızca `lib/src/platform/` altında, conditional import ile. İş mantığında `Platform.isX`/`kIsWeb` dallanması yok ([ADR-0017](docs/adr/0017-platform-sozlesmesi.md)).
- Yaşam döngüsünde kaydetme `hidden`'a bağlanır, `paused`/`detached`'a değil (bunlar web ve masaüstünde gelmez).
- Conditional import'ta `dart.library.html` kullanılmaz (dart2wasm'de false); `dart.library.io` / `dart.library.js_interop` kullanılır.
- Codegen ve reflection yok ([ADR-0003](docs/adr/0003-codegen-yok.md)).
- Analyzer'a bağlı her şey `orvo_lint` paketinde durur, ana pakette asla durmaz.

## Ortam

- Güncel stabil Flutter: 3.50.3, Dart 3.14.3.
- Bu satırı `.github/workflows/flutter-release.yml` günceller: yeni bir stabil sürüm çıkınca tüm kontrolleri onunla koşar ve sürümü kaydeden bir PR açar. Haftalık `compat.yml` stable ve beta kanallarını dener; `dependabot.yml` bağımlılıkları (benchmark'lardaki rakip paketler dahil) haftalık günceller.
- Dil özellikleri: dot shorthands 3.10, private named parameters 3.12, primary constructors 3.13. Dart 3 özellikleri serbestçe kullanılır: records, sealed, pattern matching, extension types, primary constructors.
- Her Dart değişikliğinden sonra `dart format`, `flutter analyze` ve ilgili testler çalıştırılır.

## Dil

- Tasarım dokümanları (`docs/adr/`, `INVARIANTS`, `TESTING`, `PLATFORMS`) Türkçe. Kullanıcıya dönük olanlar (`ROADMAP`, `migration`, `errors`) İngilizce.
- Kod, public API dokümantasyonu (dartdoc), README ve pub.dev'e giden her şey İngilizce.
