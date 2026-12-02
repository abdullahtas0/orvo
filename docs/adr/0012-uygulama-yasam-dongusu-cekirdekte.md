# ADR-0012: Uygulama yaşam döngüsü çekirdeğin parçası
- Durum: Kabul (F0.6)
- Tarih: 2026-12-01

## Bağlam
Hedef: kullanıcı uygulamayı arka plana attığında ve tekrar açtığında her şeyin doğru çalışması. Bunun iki ayrı anlamı var:
1. **Arka plan ve geri dönüş:** uygulama süreci yaşıyor. Dinleyiciler duraklatılmalı, dönüşte eski veri tazelenmeli, kapanmadan önce veri yazılmalı.
2. **Process death:** Android ve iOS uygulamayı arka planda öldürür. Kullanıcı geri geldiğinde ekran ve durum kaldığı yerden açılmalı (Flutter `RestorationBucket`). Flutter 3.50'de restoration yalnızca Android ve iOS'ta çalışır; web ve masaüstünde `rootBucket` `null` gelir ([PLATFORMS.md §2](../PLATFORMS.md)).

## Karar
- Çekirdek, yaşam döngüsü olaylarını soyut bir kaynak olarak alır. Flutter tarafında `AppLifecycleListener` bu kaynağı besler ([ADR-0004](0004-core-flutterdan-bagimsiz.md)). `AppLifecycleListener` kendi constructor'ında observer olarak kaydolur; ikinci kez eklenmez (signals'taki çift kayıt hatası, gap-matrix).
- Ham `AppLifecycleState` platformlara göre farklı davranır ([PLATFORMS.md §1](../PLATFORMS.md)). Çekirdek bunu üç kavrama normalize eder:
  - **görünür / gizli** (`hidden` sınırı, bütün platformlar)
  - **odakta / odak dışı** (`inactive` sınırı, bütün platformlar)
  - **askıya alındı** (`paused`, yalnızca iOS ve Android)
- **Kalıcılaştırma `hidden`'a geçişte, senkron olarak başlar.** `paused` ve `detached` masaüstünde hiç, web'de yalnızca multi-view özel durumunda gelir; web'de sekme kapanması `detached` üretmez. Bunlara bağlanan kaydetme web ve masaüstünde veri kaybeder.
- Web'de açılış durumu yanlış olabilir (engine `resumed` ile başlar, `visibilityState`'i okumaz). Çekirdek açılışta gerçek görünürlüğü ayrıca kontrol eder.
- Masaüstünde opsiyonel politika: kaydedilmemiş bir mutation varken `onExitRequested` ile çıkışı ertelemek.
- Node'lar bir yaşam döngüsü politikası tanımlayabilir: arka planda duraklat, dönüşte tazele (ör. staleTime aşıldıysa), kapanmadan önce kalıcılaştır.
- Testte yaşam döngüsü olayları simüle edilebilir ([INV-23](../INVARIANTS.md)).
- Restoration 1.3 hedefi ve yalnızca Android/iOS özelliği. Ama çekirdek şimdiden node durumunun serileştirilebileceği bir kanca bırakır. Restoration verisi için bütçe: Android'de 50 KB'ın altı.

## Kanıt
- Rakipler: [gap-matrix](../research/gap-matrix.md). Hiçbiri arka planda duraklatma ve dönüşte tazeleme yapmıyor; hiçbiri restoration desteklemiyor.
- Platform davranışları: [PLATFORMS.md](../PLATFORMS.md) (Flutter 3.50 SDK kaynağından).

## Açık sorular
- Hangi durumun restoration'a, hangisinin persist'e ait olduğu.
- Varsayılan politika ne olacak: hiçbir şey mi, yoksa async node'lar için "dönüşte stale ise tazele" mi?

## Uygulama (F0.6, 01.12.2026)
- `lib/src/core/lifecycle.dart`: `LifecycleController`. Durum (`AppLifecycle`: görünür, odakta, askıya alındı, ayrılmış) grafta bir kaynak node; türetilmiş node'lar ve effect'ler ona bağlanabilir.
- **Kancalar:** `hidden`, `suspended`, `resumedFromSuspension`, `visible` geçişlerinde senkron ve kayıt sırasıyla çalışır (INV-23). Gizlenme kancaları her platformda askıya alınmadan önce çalışır (INV-24). Bir kanca hata verse de diğerleri çalışır; hatalar `OV006` ile toplanır.
- `lib/src/flutter/lifecycle_binding.dart`: tek bir `AppLifecycleListener`; başlangıç durumu binding'den okunur. Web'de arka plan sekmesinde açılış `document.visibilityState` ile düzeltilir (`lib/src/platform/visibility_web.dart`, `dart:js_interop`; yeni paket bağımlılığı yok).
- **Doğrulama:**
  - PLATFORMS.md §1'deki 6 platform senaryosu birim testte.
  - Platform kanalı üzerinden framework'ün ara durum sentezi widget testinde.
  - Örnek uygulamanın E2E testi CI'daki 7 hedefte.
  - Mutasyon kontrolleri: geçiş sırasını ters çeviren ve başlangıç durumunu yok sayan kodlar testlerde yakalanıyor.
