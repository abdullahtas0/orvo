# ADR-0015: Gözlemci API'si çekirdekle birlikte tasarlanır
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
DevTools görünürlüğü rakiplerde en uzun süredir eksik kalan alanlardan biri (riverpod #1039 graf, 5 yıl; bloc #2748; mobx #215, 2019'dan beri). Gözlemci sonradan eklenirse çekirdeğin olay modeli kırılır.

## Karar
- Çekirdek ilk günden bir gözlemci API'si sunar. Node oluşturma, hesaplama, değişiklik, dispose, action başlangıç/bitiş, hata ve yaşam döngüsü olayları buradan geçer ([INV-50](../INVARIANTS.md)).
- Her olay node kimliği, bağımlılık kenarları ve nedensellik bilgisi (hangi değişiklik bu hesaplamayı tetikledi) taşır. Böylece DevTools grafı ve zaman çizelgesi bu veriden üretilir.
- Gözlemci yokken maliyet benchmark'la ölçülür.
- Değerler varsayılan olarak özetlenir, PII filtrelenebilir ([INV-51](../INVARIANTS.md), signals #512).
- DevTools uzantısı 1.0'da, `extension/devtools/` altında.
