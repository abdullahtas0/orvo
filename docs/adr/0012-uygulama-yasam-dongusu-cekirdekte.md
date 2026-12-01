# ADR-0012: Uygulama yaşam döngüsü çekirdeğin parçası
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Hedef: kullanıcı uygulamayı arka plana attığında ve tekrar açtığında her şeyin doğru çalışması. Bunun iki ayrı anlamı var:
1. **Arka plan ve geri dönüş:** uygulama süreci yaşıyor. Dinleyiciler duraklatılmalı, dönüşte eski veri tazelenmeli, kapanmadan önce veri yazılmalı.
2. **Process death:** Android uygulamayı arka planda öldürür. Kullanıcı geri geldiğinde ekran ve durum kaldığı yerden açılmalı (Flutter `RestorationScope` / `RestorationBucket`).

## Karar
- Çekirdek, yaşam döngüsü olaylarını (resumed, inactive, hidden, paused, detached) soyut bir kaynak olarak alır. Flutter tarafında `AppLifecycleListener` bu kaynağı besler ([ADR-0004](0004-core-flutterdan-bagimsiz.md)).
- Node'lar bir yaşam döngüsü politikası tanımlayabilir: arka planda duraklat, dönüşte tazele (ör. staleTime aşıldıysa), kapanmadan önce kalıcılaştır.
- Testte yaşam döngüsü olayları simüle edilebilir ([INV-23](../INVARIANTS.md)).
- Restoration 1.3 hedefi. Ama çekirdek şimdiden node durumunun serileştirilebileceği bir kanca bırakır.

## Kanıt
Rakiplerin bu alanda ne yaptığı [gap-matrix](../research/gap-matrix.md)'te doğrulanacak.

## Açık sorular
- `RestorationBucket` boyut sınırı ve hangi durumun restoration'a, hangisinin persist'e ait olduğu.
- Varsayılan politika ne olacak: hiçbir şey mi, yoksa async node'lar için "dönüşte stale ise tazele" mi?
