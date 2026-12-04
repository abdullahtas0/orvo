# ADR-0042: `stream`: akıştan beslenen değer
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/defs.dart` (`stream`, `overrideWithStream`), `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner._listen`)
- Dayandığı: [ADR-0008](0008-asyncvalue-sealed-4-durum.md) (AsyncValue), [ADR-0020](0020-async-node-beklemek.md) (`.future`), [ADR-0021](0021-anahtarli-tanimlar.md) (anahtarlı tanımlar)
- Kapattığı issue: #38

## Bağlam
Uygulama girdilerinin çoğu akış:
- `connectivity_plus.onConnectivityChanged`;
- bir server-sent events satırı;
- FirebaseMessaging `onTokenRefresh` ve `onMessageOpenedApp`;
- oturum durumu akışları.

orvo'da izlendiği sürece bir akışa abone olan bir tanım yoktu. Uygulama widget'larda `listen` ile abone olup her olayı bir `state`'e yazıyor ve aboneliği `dispose`'da elle kapatıyordu. riverpod'da bunun karşılığı `StreamProvider`.

## Karar
**`stream<T>((ref) => Stream<T>)`** bir `AsyncDerivedDef<T>` döner. Bu yüzden `AsyncValue`, `.future`, `family`, override ve scope olduğu gibi çalışır.
- **Değer:** İlk olaya kadar `AsyncLoading`. Sonra her olay `AsyncData` olur. Bir hata olayı son veriyi koruyan bir `AsyncError` olur, sonraki olay onun yerine geçer.
- **Abonelik izlemeye bağlı:**
  - Son izleyici gidince abonelik iptal edilir ve son değer kalır.
  - Sonraki izleyici yeniden abone olur. Yeniden abone olurken değer, eski veriyle `AsyncLoading`'dir (`refetch: true`).
  - Kimsenin izlemediği bir okuma, o olay bitene kadar abone kalır.
  - `.future`'ı bekleyen biri varsa ilk olay gelene kadar abonelik sürer (INV-32).
- **Bağımlılıklar:** Akışı döndürmeden önce `ref.watch` ile okunanlar bağımlılıktır. Biri değişince eski abonelik iptal edilir ve fonksiyon yeniden çalışır. İptal edilen aboneliğin olayları yok sayılır (INV-22).
- **Akış biterse** son değer kalır. Hiç olay vermeden biten bir akış hatadır, çünkü bekleyen `.future`'ın bir cevabı olmalı.
- **Abone olurken fırlatılan hata** bir `AsyncError` değeridir.
- **Testler:** `overrideWithStream((ref) => controller.stream)` ile akış değiştirilebilir. `overrideWith` ile tek bir değer de verilebilir.
- **Uygulama:** Async çalıştırıcı (`_AsyncRunner`) yeniden kullanılır. Bir çalışmanın iptal sinyali aboneliği iptal eder. Böylece yeni çalışma, dispose ve izleyicinin gitmesi tek bir yoldan geçer.

## Değişmezler
- **INV-62:** Bir `stream` tanımı tam olarak izlendiği sürece (ya da ilk olayı beklendiği sürece) abonedir. Değeri her an, yürürlükteki aboneliğin son olayıdır. İptal edilmiş bir aboneliğin olayı değere yansımaz.

## Reddedilenler
- **Her zaman abone kalmak** (riverpod'un `autoDispose`'suz `StreamProvider`'ı gibi): global bir bağlantı akışı kimse izlemezken de pil ve ağ harcar. Son değeri saklamak, yeniden abone olunca ekranın boş kalmasını önlüyor.
- **Ayrı bir `StreamDef` tipi:** `NodeDef` sealed, yeni bir alt tip kullanıcıların exhaustive switch'lerini ve iç visitor'ı genişletir. `AsyncDerivedDef` zaten doğru yüzeye sahip.

## Sonuçlar
- Yeni public API: `stream`, `AsyncDerivedDef.overrideWithStream`.
- `orvo_lint` `stream`'i tanım fabrikası ve iptal edilebilir gövde olarak tanır.
