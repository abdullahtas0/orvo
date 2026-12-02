# Ortak doğrulanmış bağlam (29-30.11.2026)
Önce şu dosyayı oku: `/private/var/folders/yx/tqfrswmd5nl2nqw_8tl2c6l40000gn/T/opencode/nova-context.md`
Ayrıca son kullanıcı mesajı şu: önceki mimaride 13 ayrı paket/modül önerdik; kullanıcı **"çok fazla paket var, mümkün mertebe birleştirmek daha iyi"** diyor. Amacımız: paket sayısını minimuma indirip,Flutter/Dart'ın gücünü kullanan, doğru yapılandırılmış, dokümante edilmiş tek bir güçlü state management paketi + net yol haritası.

Tartışılacak mevcut modül listesi (birleştirilecek):
core reactive graph, query/cache, collection/list state, action/mutation, persist/offline, background/isolate, scope/DI, flutter binding, lint/analyzer, devtools/diagnostics, test kit, interop/migrate, dokümantasyon/skill dosyaları.

Kurallar: KOD YOK, dosya değiştirme yok, araç kurma yok, GetX'ten bahsetme. Türkçe. Tahmin yerine doğrulanmış kaynak; doğrulayamadığını "DOĞRULANAMADI" işaretle.

Özellikle doğrulanması gereken noktalar (birincil kaynak: pub.dev package layout / scoring, dart.dev analyzer-plugins, docs.flutter.dev/tools/devtools/extensions, dart.dev/tools/hooks):
- DevTools extension bir pub paketinin içinde `extension/devtools/` klasörüyle dağıtılabilir mi? (Riverpod 3.5.0 arşivinde `extension/devtools/build/...` var; kaynak repo'da sadece config.yaml.)
- Analyzer plugin aynı pakette tanımlanabilir mi, yoksa `analyzer`/`analysis_server_plugin` sürüm kilidi nedeniyle ayrı paket zorunlu mu? (Signals #509/#510 bu riski gösteriyor.)
- Saf Dart çekirdek ile Flutter binding'i tek pakette tutmanın maliyeti: Flutter bağımlılığı pure-Dart kullanıcılarına girer mi? Conditional import / ayrı SDK çözümü var mı?
- `bin/` altında codemod CLI aynı pakete girer mi, pub scoring/boyut etkisi ne?
- Paket bölmek pub points'i artırır mı, azaltır mı? (pub.dev/help/scoring)

Her worker aşağıdakileri cevaplayacak:
1. **Paket sayısı önerisi:** 1 mi, 2 mi, 3 mü? Neden? Her ayrı paketin zorunluluk gerekçesi kanıtlı olmalı; "konfigürasyon kolaylığı" tek başına yeterli değil.
2. **Tek paket seçilirse iç yapı:** `lib/` altında hangi klasörler, hangi bağımlılık yönü, hangi dosyalar opsiyonel export (`package:nova/query.dart` gibi)? Public API yüzeyi nasıl sade kalır?
3. **Zorunlu ayrılan parçalar varsa:** hangisi ve neden ayrı? (En olası adaylar: analyzer plugin, flutter binding.)
4. **Doğrulanmış yol haritası:** v1.0 / v1.1 / v2.0 için fazlar, her faza giren çıkan özellikler, çıkış kriterleri (ölçülebilir), ve hangi kanıtın hangi fazı zorunlu kıldığı. Takvim/rakam uydurma; sürüm numarası + kriter yeterli.
5. **Konsolidasyonun riskleri:** tek paketin derleme süresi, analyzer kırılganlığı, platform/WASM uyumu, dokümantasyon yükü.
6. **Kabul edilebilir tek cümlelik ürün tanımı.**
