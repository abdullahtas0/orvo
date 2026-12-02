# ADR-0004: `core/` Flutter'dan bağımsız
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Saf Dart (sunucu/CLI) kullanımı v1 hedefi değil. Ama ileride çekirdeği ayrı bir pakete taşımak, çekirdek Flutter'a bulaşmışsa pahalı olur.

## Karar
`lib/src/core/` altındaki hiçbir dosya `package:flutter` ya da `dart:ui` import etmez. Flutter'a özgü her şey `lib/src/flutter/` altında durur. Bağımlılık yönü tek: `flutter/` → `core/`.

## Sonuçlar
- CI'da import kontrolü yapılır ([INV-40](../INVARIANTS.md)).
- Çekirdek testleri `dart test` ile, Flutter'sız koşabilir. Bu da testleri hızlandırır.
