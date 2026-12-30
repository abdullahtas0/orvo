# ADR-0017: Bütün Flutter platformları birinci sınıf
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
orvo, Flutter'ın desteklediği tüm platformlarda aynı davranmalı: Android, iOS, web (JS ve Wasm), macOS, Windows, Linux.

Flutter 3.50 SDK kaynağı, platformlar arasında tasarımı doğrudan etkileyen farklar gösteriyor ([PLATFORMS.md](../PLATFORMS.md)):
- `paused` ve `detached` masaüstünde hiç gelmiyor; web'de yalnızca multi-view'da son view kaldırılınca geliyor. Sekme kapanması `detached` üretmiyor.
- `hidden` bütün platformlarda var. Mobilde Flutter bu durumu bilerek sentezliyor.
- Restoration yalnızca Android ve iOS'ta çalışıyor; web ve masaüstünde `rootBucket` `null`.
- Web'de (JS ve Wasm) isolate yok.
- Bellek baskısı sinyali yalnızca Android ve iOS'ta geliyor; Android'de her arka plana geçişte de tetikleniyor.

## Karar
1. **Hedefler:** Android, iOS, web (JS), web (Wasm), macOS, Windows, Linux. Hepsi birinci sınıf. Bir özellik bir hedefte çalışmıyorsa, o hedefteki davranışı tanımlanır ve dokümante edilir. Sessizce bozulmaz.
2. **Platform farkları çekirdekte normalize edilir.** Kullanıcı API'si platform adı içermez. Örnek: yaşam döngüsü politikaları `paused`'a değil, görünür/gizli, odakta/odak dışı ve askıya alındı kavramlarına bağlanır ([ADR-0012](0012-uygulama-yasam-dongusu-cekirdekte.md)).
3. **Platforma özgü kod yalnızca conditional import ile** ve `lib/src/platform/` altında durur. `Platform.isX` veya `kIsWeb` kontrolü iş mantığına dağılmaz.
4. **CI matrisi:** her PR'da VM, Chrome (JS), Chrome (Wasm) testleri ve Wasm derlemesi. Release öncesi Android, iOS, macOS, Windows, Linux ve üç tarayıcıda entegrasyon testleri ([PLATFORMS.md §7](../PLATFORMS.md)).
   - **Güncelleme (2026-12-30):** Bu işler, orvo'yu etkileyebilecek her PR'da koşar; yalnızca doküman ya da başka bir paket değişince atlanır. Şüphede her şey koşar (PLATFORMS.md §7).
5. **Platform davranışı iddiaları kaynağa bağlanır.** Flutter davranışı SDK satırıyla, OS/tarayıcı davranışı resmi dokümanla. Doğrulanmamış olan `DOĞRULANAMADI` diye işaretlenir.

## Sonuçlar
- Faz 0 çıkış kriterine CI matrisi eklendi ([ROADMAP](../ROADMAP.md)).
- Yeni değişmezler eklendi: [INV-24, INV-43](../INVARIANTS.md).
