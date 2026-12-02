# ADR-0009: `watchAll` semantiği
- Durum: Ertelendi: 1.0'da `def.future` ile karşılanıyor
- Tarih: 2026-12-01

## Bağlam
Birden çok async kaynağı birleştirmek riverpod'da uzun süredir istenen bir özellik (#67, 36 tepki).

## Karar
- Bileşenlerin record'u korunur.
- Hatalar bildirim sırasına göre toplanır. Saf fail-fast reddedildi.
- N=2..9 için record overload'ları (`dart:async`'teki `FutureRecord2..9` deseni).

## Açık sorular
- 8 ayrı imza, "5 kavram" sadelik hedefiyle çelişiyor. Record ve pattern matching ile tek bir genel yol mümkün mü? Prototipte denenecek.

## 1.0 kararı (02.12.2026)
Ayrı bir `watchAll` 1.0'a girmiyor. Birden çok async kaynağı birleştirmek [ADR-0020](0020-async-node-beklemek.md) ile mümkün:

```dart
final combined = asyncDerived((ref) async {
  final (user, settings) = await (
    ref.watch(user.future),
    ref.watch(settings.future),
  ).wait;
  return (user, settings);
});
```

Record'un `.wait`'i (`dart:async`) bileşenleri korur. Hatalar `ParallelWaitError` içinde birlikte gelir; bu, "hatalar toplanır, saf fail-fast değil" kararıyla uyumlu.

8 imzalık bir overload ailesi bu yüzden gerekmiyor; "az kavram" hedefi de korunuyor. Dogfood'da (orvo news) bir ihtiyaç çıkmadı. Talep gelirse 1.x'te eklemeli olarak ele alınır.

