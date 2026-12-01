# ADR-0006: Tek okuma kuralı: `ref.watch`
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
Riverpod'da `watch`/`read`/`listen` ayrımı ve nerede hangisinin kullanılacağı en sık karışıklık kaynaklarından. Sadelik kaybı riverpod #4008'in ana konusu.

## Karar
Okuma için tek kural: `ref.watch(node)` her yerde. `LayoutBuilder` gibi builder'ların içinde lexical capture ile çalışır. İki ayrı zihinsel model reddedildi.

## Açık sorular
- Callback içinde (ör. `onPressed`) okuma nasıl olacak? `watch` callback'te abonelik oluşturmamalı. Bu, lint kuralıyla mı, yoksa API ile mi garanti edilecek? Prototipte netleşecek.
