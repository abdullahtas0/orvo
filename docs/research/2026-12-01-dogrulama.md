# Doğrulama turu (01.12.2026)

Kod yazılmadan önce bütün araştırma ve tasarım belgeleri beş bağımsız ajanla yeniden doğrulandı. Ajanlar ilk araştırmayı yapanlardan farklıydı. Paket kaynakları yeniden indirildi, issue'lar GitHub API'den yeniden çekildi, Flutter davranışları SDK ve engine kaynağından okundu, araç komutları yerel olarak çalıştırıldı.

| Rapor | Kapsam | Sonuç |
|---|---|---|
| [verify/denetim-riverpod-ortak-baglam.md](verify/denetim-riverpod-ortak-baglam.md) | Riverpod ve ekosistem bağlamı | 133 iddia: 118 doğru, 7 kısmen, 1 yanlış, 7 doğrulanamadı |
| [verify/denetim-bloc-provider-signals-mobx.md](verify/denetim-bloc-provider-signals-mobx.md) | bloc, provider, signals, mobx, Flutter primitive'leri | 203 iddia: 173 doğru, 18 kısmen, 7 yanlış, 5 doğrulanamadı |
| [verify/platformlar.md](verify/platformlar.md) | Yaşam döngüsü, restoration, OS ve tarayıcı davranışları | 10 düzeltme, 5 açık madde çözüldü, 6 yeni madde |
| [verify/araclar.md](verify/araclar.md) | Test/derleme komutları, conditional import, pub.dev puanlama, analyzer plugin, DevTools, skill'ler, CI | 12 düzeltme |
| [verify/isim-vega-riski.md](verify/isim-vega-riski.md) | `vega` adının çakışma riski | Yüksek risk (bkz. aşağıda) |

Kaynak atıfları (`dosya:satır`, issue numarası, tepki sayısı, açık/kapalı durumu) neredeyse tamamen doğru çıktı. Hatalar ağırlıkla yorumlarda ve sebep-sonuç ilişkilerinde.

## Tasarımı değiştiren düzeltmeler

1. **Web ve masaüstünde state restoration yok.** Flutter 3.50'de yalnızca Android ve iOS'ta çalışıyor. Web engine'i ve masaüstü embedder'ları `flutter/restoration` kanalını uygulamıyor (flutter/flutter#187707, #65777). Önceki belge web'de çalıştığını söylüyordu. → [PLATFORMS.md §2](../PLATFORMS.md), [ADR-0012](../adr/0012-uygulama-yasam-dongusu-cekirdekte.md), ROADMAP 1.3.
2. **Web'de `paused`/`detached` yalnızca multi-view özel durumunda geliyor, sekme kapanması `detached` üretmiyor.** Kaydetmenin `hidden`'a bağlanması kararı güçlendi. → PLATFORMS §1.
3. **Analyzer bağımlılığı pub.dev puanı kaybettirmiyor, web etiketlerini kaybettiriyor.** `vega_lint`'in ayrı paket olma kararı geçerli, ama gerekçesi düzeltildi. → [ADR-0002](../adr/0002-paket-sayisi-ve-isim.md).
4. **flutter_riverpod'un 140/160'ı statik analizden.** `flutter_test` bağımlılığı web desteğini bozuyor, puanı değil. Test kiti kararı (`flutter_test` bağımlılığı yok) aynen geçerli.
5. **Android'de bellek baskısı sinyali her arka plana geçişte tetikleniyor** (API 34+). Cache politikası bu sinyale bağlanmaz. → PLATFORMS §4.
6. **Web açılışında yaşam döngüsü durumu yanlış olabilir** (engine `resumed` ile başlıyor). → PLATFORMS §1, ADR-0012.
7. **`flutter test --platform chrome` gizli ve "deprecated" bir bayrak.** Çekirdek testleri için `dart test -p chrome` yedeği eklendi. → PLATFORMS §7.
8. **Safari ve Firefox'ta Wasm derlemesi varsayılan olarak JS'e düşüyor.** İki yol da test edilir. → PLATFORMS §5, ROADMAP 1.0.
9. **CI'a iki kontrol eklendi:** `dart format --set-exit-if-changed` ve `flutter pub downgrade` + analiz. pana ikisini de puanlıyor (puanlama: dosya düzeni 30, dokümantasyon 20, platform 20, statik analiz 50, güncel bağımlılıklar 40).
10. **`dart.library.html` kullanılmaz** (dart2wasm'de false). → PLATFORMS §3, CLAUDE.md.

## Küçük düzeltmeler

- gap-matrix: signals 160/160 (signals_flutter ve signals_core 150); signals'ta `ChangeStackSignal` ile undo var; riverpod'da DevTools frame geçmişi var; bloc/provider/signals'ın scheduler sağlamlığı hücreleri kanıtsızdı, DOĞRULANAMADI yapıldı; bloc_lint wasm-ready değil.
- ADR-0003: mobx #1064 "kırık codegen zinciri" değil, `useDeepEquality`'nin üretilen koda geçmemesiyle ilgili açık bir PR.
- ADR-0006: riverpod #4008 okuma yollarından çok provider tipi fazlalığını, codegen'i ve family sözdizimini eleştiriyor.
- ADR-0016: `TransferableTypedData` Wasm'da da çalışmıyor; `dart.library.isolate` dart2js'te de false.
- Güncel stabil sürümler: Flutter 3.50.1, Dart 3.14.2 (bugün çıktı). Yerel ortam 3.50.0 / 3.14.0.

Arşivdeki eski belgeler (`2026-11-29-*`, `2026-11-30-*`, `gap/*.md`) tarihi kayıt olarak değiştirilmeden bırakıldı. Güncel ve doğru bilgi için bu sayfa, gap-matrix, PLATFORMS ve ADR'ler esas alınır.

## Paket adı (çözüldü)

`vega` yüksek riskli çıktı: Vega/Vega-Lite görselleştirme kütüphanesi (12k yıldız, npm'de haftada 2,4M indirme), Amazon'un Vega OS'u ve "React Native for Vega" SDK'si (aynı cross-platform geliştirici kitlesi), aramada yoğun gürültü. Yeni ad: **`orvo`** ([isim süreci](2026-12-01-isim-orvo.md)).
