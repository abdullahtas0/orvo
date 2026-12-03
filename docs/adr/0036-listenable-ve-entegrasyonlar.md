# ADR-0036: `ref.listenable` ve entegrasyon tarifleri (GoRouter, Dio, http)
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/flutter/listenable.dart`, `packages/orvo/example/lib/snippets/integrations.dart`
- Dayandığı: [ADR-0010](0010-iptal-modeli.md) (`CancelSignal`), [ADR-0014](0014-interop-yalnizca-dokuman.md) (köprüler yalnızca dokümanla)

## Bağlam
Bloc ya da riverpod'dan geçen birinin ilk soruları:
- **GoRouter:** oturum durumuna göre yönlendirme. `refreshListenable` bir Flutter `Listenable` istiyor; `redirect` içinde durum okunmalı; çıkışta kullanıcının verisi temizlenmeli. riverpod'da bunun için elle bir `ChangeNotifier` yazılıyor.
- **Dio ve http:** "Elimde `CancelSignal` var, isteğimi nasıl iptal ederim?"

Ayrı paketler (`orvo_dio`, `orvo_go_router`) değerlendirildi ve reddedildi:
- `CancelSignal` iki kütüphaneyle de zaten tek satırda bağlanıyor: Dio için `ref.cancelSignal.onCancel(token.cancel)`, `http` için `abortTrigger: ref.cancelSignal.whenCancelled`.
- Ayrı paket bakım yükü getirir ve ana paketin bağımlılık kuralına (ADR-0014) ters düşer.

## Karar
**1. `ref.listenable(def)`** (`package:orvo/orvo.dart`): bir tanımı `ValueListenable` olarak verir.
- `value` tanımı okur; dinleyiciler değer değişince çağrılır (container'ın zamanlayıcısıyla, build dışında).
- Yalnızca dinleyicisi varken izler. Son dinleyici gidince izleme biter; başka izleyeni olmayan anahtarlı bir tanım INV-34 ile bırakılır.
- GoRouter'ın `refreshListenable`'ı, `ValueListenableBuilder`, `AnimatedBuilder` gibi `Listenable` alan her Flutter API'siyle çalışır.

**2. Tarifler** (rehberde, derlenen ve test edilen kodla): GoRouter ile oturum yönlendirmesi, çıkışta temizlik; Dio ve `http` ile iptal.

## Sonuçlar
- Yeni paket yok, yeni bağımlılık yok. Örnek uygulama tarifleri test etmek için `go_router`, `dio` ve `http`'yi kullanıyor; ana paket kullanmıyor.
