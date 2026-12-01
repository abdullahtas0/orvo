# ADR-0017: Bütün Flutter platformları birinci sınıf
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Kullanıcı kararı: "web ve mobil tarafı, hatta Flutter'ın desteklediği tüm platformları dikkatle ele almak gerek."

Flutter 3.50 SDK kaynağı, platformlar arasında tasarımı doğrudan etkileyen farklar gösteriyor ([PLATFORMS.md](../PLATFORMS.md)):
- `paused` yalnızca iOS ve Android'de var. `onPause`/`onRestart` masaüstünde ve web'de hiç çağrılmıyor. `onDetach` yalnızca iOS ve Android'de.
- `hidden` bütün platformlarda var. Mobilde Flutter bu durumu bilerek sentezliyor.
- Web'de restoration, tarayıcının geri/ileri butonunda çalışan uygulamaya yeni bir bucket veriyor.
- Web'de (JS ve Wasm) isolate yok.

## Karar
1. **Hedefler:** Android, iOS, web (JS), web (Wasm), macOS, Windows, Linux. Hepsi birinci sınıf. Bir özellik bir hedefte çalışmıyorsa, o hedefteki davranışı tanımlanır ve dokümante edilir. Sessizce bozulmaz.
2. **Platform farkları çekirdekte normalize edilir.** Kullanıcı API'si platform adı içermez. Örnek: yaşam döngüsü politikaları `paused`'a değil, görünür/gizli, odakta/odak dışı ve askıya alındı kavramlarına bağlanır ([ADR-0012](0012-uygulama-yasam-dongusu-cekirdekte.md)).
3. **Platforma özgü kod yalnızca conditional import ile** ve `lib/src/platform/` altında durur. `Platform.isX` veya `kIsWeb` kontrolü iş mantığına dağılmaz.
4. **CI matrisi:** her PR'da VM, Chrome (JS), Chrome (Wasm) testleri ve Wasm derlemesi. Release öncesi Android, iOS, macOS, Windows, Linux ve üç tarayıcıda entegrasyon testleri ([PLATFORMS.md §6](../PLATFORMS.md)).
5. **Platform davranışı iddiaları kaynağa bağlanır.** Flutter davranışı SDK satırıyla, OS/tarayıcı davranışı resmi dokümanla. Doğrulanmamış olan `DOĞRULANAMADI` diye işaretlenir.

## Sonuçlar
- Faz 0 çıkış kriterine CI matrisi eklendi ([ROADMAP](../ROADMAP.md)).
- Yeni değişmezler eklendi: [INV-24, INV-43](../INVARIANTS.md).
