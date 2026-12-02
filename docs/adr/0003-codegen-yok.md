# ADR-0003: v1'de codegen ve reflection yok
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Dart makroları Ocak 2025'te iptal edildi. Augmentations hâlâ yok (`dart-lang/language#4154` açık). build_runner hızlandı ama kurulum ve derleme maliyeti hâlâ var. mobx'te codegen maliyeti şikâyet konusu (#753) ve üretilen koda bayrakların taşınmadığı hatalar var (#1064: `useDeepEquality` üretilen koda geçmiyor; açık PR).

## Karar
Hiçbir public API codegen veya reflection gerektirmez. Kurulum `flutter pub add` ile biter.

## Sonuçlar
- API, Dart 3.x özellikleriyle (records, sealed, pattern matching, extension types, primary constructors) tip güvenli tutulur.
- Augmentations stabil olursa yeniden değerlendirilir.
