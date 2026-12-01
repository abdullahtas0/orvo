# ADR-0012: Uygulama yaşam döngüsü çekirdeğin parçası
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Hedef: kullanıcı uygulamayı arka plana attığında ve tekrar açtığında her şeyin doğru çalışması. Bunun iki ayrı anlamı var:
1. **Arka plan ve geri dönüş:** uygulama süreci yaşıyor. Dinleyiciler duraklatılmalı, dönüşte eski veri tazelenmeli, kapanmadan önce veri yazılmalı.
2. **Process death:** Android uygulamayı arka planda öldürür. Kullanıcı geri geldiğinde ekran ve durum kaldığı yerden açılmalı (Flutter `RestorationScope` / `RestorationBucket`).

## Karar
- Çekirdek, yaşam döngüsü olaylarını soyut bir kaynak olarak alır. Flutter tarafında `AppLifecycleListener` bu kaynağı besler ([ADR-0004](0004-core-flutterdan-bagimsiz.md)). `AppLifecycleListener` kendi constructor'ında observer olarak kaydolur; ikinci kez eklenmez (signals'taki çift kayıt hatası, gap-matrix).
- Ham `AppLifecycleState` platformlara göre farklı davranır ([PLATFORMS.md §1](../PLATFORMS.md)). Çekirdek bunu üç kavrama normalize eder:
  - **görünür / gizli** (`hidden` sınırı, bütün platformlar)
  - **odakta / odak dışı** (`inactive` sınırı, bütün platformlar)
  - **askıya alındı** (`paused`, yalnızca iOS ve Android)
- **Kalıcılaştırma `hidden`'a geçişte tetiklenir.** `onPause`, `onRestart` ve `onDetach` masaüstünde ve web'de çağrılmaz; bunlara bağlanan kaydetme web ve masaüstünde veri kaybeder.
- Masaüstünde opsiyonel politika: kaydedilmemiş bir mutation varken `onExitRequested` ile çıkışı ertelemek.
- Node'lar bir yaşam döngüsü politikası tanımlayabilir: arka planda duraklat, dönüşte tazele (ör. staleTime aşıldıysa), kapanmadan önce kalıcılaştır.
- Testte yaşam döngüsü olayları simüle edilebilir ([INV-23](../INVARIANTS.md)).
- Restoration 1.3 hedefi. Ama çekirdek şimdiden node durumunun serileştirilebileceği bir kanca bırakır.

## Kanıt
- Rakipler: [gap-matrix](../research/gap-matrix.md). Hiçbiri arka planda duraklatma ve dönüşte tazeleme yapmıyor; hiçbiri restoration desteklemiyor.
- Platform davranışları: [PLATFORMS.md](../PLATFORMS.md) (Flutter 3.50 SDK kaynağından).

## Açık sorular
- `RestorationBucket` boyut sınırı ve hangi durumun restoration'a, hangisinin persist'e ait olduğu.
- Varsayılan politika ne olacak: hiçbir şey mi, yoksa async node'lar için "dönüşte stale ise tazele" mi?
