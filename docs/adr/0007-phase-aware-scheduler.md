# ADR-0007: Phase-aware scheduler
- Durum: Kabul (F0.4)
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

## Uygulama (F0.4, 01.12.2026)
- `lib/src/core/scheduler.dart`: `FlushScheduler` arayüzü, `SyncScheduler` (varsayılan, testler ve saf Dart için), `MicrotaskScheduler`.
- `lib/src/flutter/frame_scheduler.dart`: `FrameAwareScheduler`. `persistentCallbacks` (build/layout/paint) fazında post-frame callback'e, diğer fazlarda microtask'e erteler. Effect hatalarını `FlutterError.reportError` ile raporlar.
- **Açık soru cevaplandı:** build fazında yapılan bir yazma hata vermez, ertelenir. Okumalar her zaman günceldir; yalnızca effect'ler ertelenir.
- **Ölçüm:** aynı "build sırasında yazma" senaryosunda `SyncScheduler` Flutter'ın "setState() or markNeedsBuild() called during build" hatasını üretiyor. `FrameAwareScheduler` hatasız. Düz `MicrotaskScheduler` da bu senaryoda hatasız, çünkü build sırasında planlanan bir microtask karenin sonunda çalışıyor. `FrameAwareScheduler` yine de seçildi: zamanlamayı motorun microtask sırasına değil, açık bir kare kuralına bağlıyor ve hataları zone yerine `FlutterError` ile raporluyor.
- **Ek bulgu ve düzeltme:** flush içinde birden fazla effect hata verirse yalnızca ilki fırlatılıyordu. Artık hepsi `OV005` (`EffectErrors`) ile raporlanıyor (INV-31). Effect döngüsü durdurulduğunda veya doğrulama hata verdiğinde effect "kirli" durumda takılı kalabiliyordu (riverpod #4808 türü kalıcı kilitlenme). Bu da düzeltildi ve testlerle korunuyor (INV-13).
- **Ertelenen:** `TickerMode` ile görünmeyen ağaçta bildirimi duraklatmak widget bağlamına (`ref.watch`) ait. Bu yüzden Faz 0.x'teki Flutter binding'e taşındı.
