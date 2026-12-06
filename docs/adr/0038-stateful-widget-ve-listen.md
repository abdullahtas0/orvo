# ADR-0038: `OrvoStatefulWidget`, widget'ta `ref.listen` ve `OrvoScope.onCreate`
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/flutter/widgets.dart`, `packages/orvo/lib/src/api/container.dart` (`RefListen`)
- Dayandığı: [ADR-0006](0006-tek-okuma-kurali.md) (tek okuma kuralı), [ADR-0007](0007-phase-aware-scheduler.md) (frame'e duyarlı zamanlayıcı), [ADR-0031](0031-alt-agac-scope.md) (alt ağaç scope)
- Kapattığı issue'lar: #35, #36

## Bağlam
- **#35:** `OrvoWidget` stateless. `TextEditingController`, `AnimationController`, zamanlayıcı ya da bir değişikliğe tepki (yönlendirme, snackbar) gereken ekranlarda iş elle yapılıyordu. `didChangeDependencies`'te container bulunuyor, `container.listen` çağrılıyor, `dispose`'da abonelik bırakılıyordu. Uygulamada 15 ekran bunu tekrar etti ve sonunda uygulama kendi mixin'ini yazdı. Builder'ın `ref`'i mixin'in `ref`'ini gölgelediği için callback'lerde `this.ref` gerekti.
- **#36:** Başlangıç işleri (oturumu geri yüklemek, sürüm kontrolü, yaşam döngüsü kancaları) scope'un container'ında yapılmalı. Ama `OrvoScope` container'ı içeride kuruyor ve bir kanca vermiyor. `withContainer` kullanılırsa uygulama DevTools'u kaybediyor, çünkü gözlemci container kurulurken bağlanıyor ve sonradan eklenemiyor.

## Karar
**1. `OrvoStatefulWidget` ve `OrvoState<W>`:** `OrvoState`'in bir `ref`'i var.
- `ref` `initState`'ten `dispose`'a kadar kullanılabilir. `initState`'te scope'a bağımlılık kurmadan bakılır (`getElementForInheritedWidgetOfExactType`), `didChangeDependencies`'te bağımlılık kurulur.
- `build` takip edilir. Bunu kullanıcının `build`'ini sarmadan, widget'ın kendi `StatefulElement`'i yapar, yani `OrvoState.build` sıradan bir `State.build` kalır.
- `ref`, State'in kendisi değil ayrı bir nesnedir. Böylece kullanıcının State'indeki `update`, `read` gibi adlar orvo'nunkilerle çakışmaz.
- `OrvoWidget` da aynı iç `_WidgetRef`'i kullanır. Davranışı değişmez: frame başına en fazla bir rebuild, gizli alt ağaçta görünür olunca rebuild (INV-11).

**2. `ref.listen`:** Her `Ref`'te bir extension. Dinleyiciyi kimin taşıdığı ref'e göre değişir:
- **Widget ref'i** (`OrvoWidget`, `OrvoBuilder`, `OrvoState`): dinleyici widget'ındır ve widget dispose edilince durur.
  - `build` dışında (`initState`, olay işleyicisi) yapılan dinleme dispose'a kadar sürer.
  - `build` içinde yapılan dinleme, her build aynı yerde aynı tanımla çağrı yaptıkça tek abonelik olarak kalır ve her zaman en son callback'i çağırır. Bir build çağrıyı yapmazsa dinleme durur. Tanım değişirse (`item(1)` yerine `item(2)`) eski abonelik bırakılır, yenisi kurulur.
- **Container ve action ref'i:** `container.listen` ile aynı. Dönen fonksiyon dinlemeyi durdurur.
- **Türetilmiş hesaplama:** `StateError`. Hesaplamalar yan etki taşımaz. Her yeniden hesaplamada yeni bir dinleyici sızardı.

**3. `OrvoScope(onCreate: (container) {...})`:** Scope'un container'ı kurulduktan hemen sonra, alttaki widget'lar build edilmeden önce bir kez çağrılır.
- İç içe scope'ta kendi alt ağaç scope'unu alır.
- `withContainer` DevTools'u kaybetme sorununu çözmez, ama ihtiyacı ortadan kaldırır. Container'ı yalnızca başlangıç işi için isteyen uygulama `onCreate` kullanır. Scope container'ın sahibi olarak kalır ve DevTools'ta görünür.

## Değişmezler
- **INV-58:** Widget'ın dinleyicileri widget'ı izler. Widget dispose edilince hiçbiri çağrılmaz. `build`'de yapılan bir dinleme, her build çağrıyı tekrarladıkça her değişiklikte tam bir kez ve son build'in callback'iyle çağrılır. Çağrıyı yapmayan bir build'den sonra çağrılmaz.

## Reddedilenler
- **`OrvoWidget.build`'in parametresini yeni bir `WidgetRef` tipine çevirmek:** Mevcut override'lar derlenmeye devam ederdi (parametre tipi genişlemesi geçerli). Ama `Ref ref` yazan kullanıcı `listen`'i göremezdi. Extension her ref'te aynı adla çalışıyor.
- **`OrvoState`'e mixin ile `Ref` üyeleri eklemek:** Kullanıcının State'indeki `update` gibi adlarla çakışır.
- **`withContainer`'a sonradan gözlemci bağlamak:** Graf gözlemcisi kurulurken sabitleniyor (INV-50: gözlemci yokken maliyet sıfıra yakın). Sonradan bağlamak her olay yolunda ek bir kontrol demek.

## Sonuçlar
- Yeni public API: `OrvoStatefulWidget`, `OrvoState`, `RefListen.listen`, `OrvoScope.onCreate`.
- Widget'lar artık `ref`'i ayrı bir nesneden alıyor. `watch` yolunda bir alan erişimi fazladan. Frame benchmark'ı bunu ölçer (ADR-0013).

## Ek (2026-12-06, issue #58)
Bazı işler widget gittikten sonra yapılır: bir görüntülü odanın async kapanışı, `dispose`'dan planlanan bir post-frame callback, ekran kapandıktan sonra gelen bir bağlantı kopması. Sahadaki uygulama bunun için `initState`'te `ref.container`'ı bir alana kaydediyordu.

Ölçüldü: `dispose`'dan sonra `ref.read`, `ref.set`, `ref.run` ve `ref.container` zaten çalışıyordu (`_WidgetRef` container'ı bırakmıyor). Ama `ref.listen` sessizce abone oluyor ve bu abonelik hiç kapanmıyordu; `ref.watch` hiçbir şey izlemeden okuyordu.

Karar:
- Dispose sonrası `read`, yazmalar, `run` ve `container` sözleşmenin parçası (INV-65), dartdoc ve widget rehberi bunu söylüyor.
- Dispose sonrası `watch` ve `listen` `StateError` atar. Widget'ı aşan bir dinleme `ref.container.listen` ile yapılır ve elle iptal edilir.
