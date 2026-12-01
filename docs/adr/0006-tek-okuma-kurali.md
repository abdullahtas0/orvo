# ADR-0006: Tek okuma kuralı: `ref.watch`
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Riverpod'da birden çok okuma yolu var (`watch`/`read`/`listen`). Sadelik kaybı riverpod #4008'in ana konusu, ama o issue okuma yollarından çok provider tiplerinin fazlalığını, codegen'i ve family sözdizimini eleştiriyor. Okuma yollarındaki karışıklık iddiası bizim tasarım gözlemimiz, #4008'den gelen bir kanıt değil.

## Karar
Okuma için tek kural: `ref.watch(node)` her yerde. `LayoutBuilder` gibi builder'ların içinde lexical capture ile çalışır. İki ayrı zihinsel model reddedildi.

## Açık sorular
- Callback içinde (ör. `onPressed`) okuma nasıl olacak? `watch` callback'te abonelik oluşturmamalı. Bu, lint kuralıyla mı, yoksa API ile mi garanti edilecek? Prototipte netleşecek.
