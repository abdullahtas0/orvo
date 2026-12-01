# ADR-0007: Phase-aware scheduler
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
En büyük teknik risk (P0). Riverpod'da frame-sonu scheduler kilitlenmesi açık bir issue (#4808). Yanlış zamanlama, build sırasında `setState` hatalarına, çift rebuild'e veya kilitlenmeye yol açar.

## Karar
Değişikliklerin yayılımı Flutter'ın scheduler fazına göre seçilir:
- `idle` / `transientCallbacks` → microtask
- build/layout (`persistentCallbacks`) → `addPostFrameCallback`
- `TickerMode` kapalıyken (ör. görünmeyen route) bildirim duraklatılır
- Kuyruk her koşulda `try/finally` ile temizlenir

## Sonuçlar
- Faz 0'ın büyük kısmı bu karara ayrılır. [INV-10..13](../INVARIANTS.md) bu kararı korur.
- `core/` scheduler'ı soyut bir arayüz olarak tanımlar; Flutter uygulaması `flutter/` altında olur ([ADR-0004](0004-core-flutterdan-bagimsiz.md)).

## Açık sorular
- Build fazında yapılan bir yazma ertelenecek mi, yoksa kodlu bir hata mı verecek?
