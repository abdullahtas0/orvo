# ADR-0016: Ağır işler için offload: native'de isolate, web'de ana thread
- Durum: Kabul (F0.6)
- Tarih: 2026-12-01
- Değiştirdiği: ROADMAP'teki "Isolate modülü kapsam dışı" maddesi

## Bağlam
- Native platformlarda (Android, iOS, macOS, Windows, Linux) `Isolate.run` gerçek paralellik sağlar.
- Web'de JS ve Wasm derlemelerinin ikisinde de isolate yok: `dart.library.isolate` dart2js'te de dart2wasm'de de false. Flutter `compute` web'de ana thread'de çalışır.
- Bir state paketinde gerçekten ağır olan işler belli: büyük API cevaplarını decode etmek (query), kalıcılık serileştirmesi (persist), büyük listeleri sıralamak ve filtrelemek (collection). hydrated_bloc'un senkron JSON'u jank yapıyor (#2639, açık).

## Karar
- `TransferableTypedData` da web'de (Wasm dahil) çalışmaz; offload yolu buna dayanmaz.
- Ayrı bir "background" modülü yok. Ağır iş yapan noktalarda (query decode, persist codec, collection dönüşümleri) isteğe bağlı bir **offload** seçeneği var.
- Çekirdek, bir `Offloader` arayüzü tanımlar. Uygulama, derleme anında conditional import ile seçilir:
  - native → `Isolate.run`
  - web (JS ve Wasm) → ana thread'de çalıştırma. Debug modda gözlemci API'sine bir "web'de offload edilemedi" olayı düşer (süreyle birlikte), böylece DevTools'ta görünür.
- Kullanıcı platform ayrımı yapmaz. Aynı kod her hedefte derlenir ve çalışır.
- **State isolate'ler arasında paylaşılmaz.** Graf ana isolate'te yaşar, isolate'e yalnızca saf hesaplama gider.
- Offload edilen fonksiyon top-level veya static olmalı. Gönderilemeyen nesneleri yakalayan closure'lar runtime'da patlar. Bunu `orvo_lint`'te bir kural yakalar.
- Web Worker desteği 2.x'te, ancak talep ve olgun bir Dart çözümü varsa.

## Sonuçlar
- Ana paket `dart:isolate`'i koşulsuz import etmez, web/Wasm puanı korunur ([INV-41](../INVARIANTS.md)).
- Isolate'e gönderimin kopyalama maliyeti var. Küçük veride ana thread'den yavaş olabilir. "Bu büyüklüğün üstünde offload et" eşiği benchmark'la ölçülüp dokümana yazılır ([ADR-0013](0013-olcum-kapisi.md)).
- Offload testleri VM, Chrome (JS) ve Chrome (Wasm) üzerinde koşar ([PLATFORMS](../PLATFORMS.md)).

## Sıra
- Faz 0: `Offloader` arayüzü, native ve web uygulamaları, testler
- 1.1: query decode
- 1.2: persist codec, collection dönüşümleri
- 1.x: `orvo_lint` closure kuralı

## Uygulama (F0.6, 01.12.2026)
- `lib/src/core/offload.dart`: `Offloader` arayüzü.
- `lib/src/platform/offload.dart`: conditional export. Varsayılan `MainThreadOffloader` (web: JS ve Wasm); `dart.library.io` varsa `IsolateOffloader` (`Isolate.run`). `dart:isolate` yalnızca `lib/src/platform/` altında import ediliyor (mimari koruma testi).
- **Doğrulama:** `test/platform/offload_test.dart` VM, DDC, dart2js ve dart2wasm'da koşuyor. Paralellik taşınabilir bir yolla kanıtlanıyor: hesaplamanın değiştirdiği üst düzey değişken native'de çağıran tarafta değişmiyor (ayrı isolate), web'de değişiyor (aynı thread). Native uygulamayı aynı thread'de çalıştıran bir mutasyon bu testte yakalanıyor.
- Ağır işlerin query, persist ve collection'a bağlanması 1.1 ve 1.2'de; eşik değeri benchmark'la belirlenecek.
