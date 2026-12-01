# ADR-0009: `watchAll` semantiği
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Birden çok async kaynağı birleştirmek riverpod'da uzun süredir istenen bir özellik (#67, 36 tepki).

## Karar
- Bileşenlerin record'u korunur.
- Hatalar bildirim sırasına göre toplanır. Saf fail-fast reddedildi.
- N=2..9 için record overload'ları (`dart:async`'teki `FutureRecord2..9` deseni).

## Açık sorular
- 8 ayrı imza, "5 kavram" sadelik hedefiyle çelişiyor. Record ve pattern matching ile tek bir genel yol mümkün mü? Prototipte denenecek.
