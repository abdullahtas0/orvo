# ADR-0006: Tek okuma kuralı: `ref.watch`
- Durum: Kabul (0.x P2)
- Tarih: 2026-12-01

## Bağlam
Riverpod'da birden çok okuma yolu var (`watch`/`read`/`listen`). Sadelik kaybı riverpod #4008'in ana konusu, ama o issue okuma yollarından çok provider tiplerinin fazlalığını, codegen'i ve family sözdizimini eleştiriyor. Okuma yollarındaki karışıklık iddiası bizim tasarım gözlemimiz, #4008'den gelen bir kanıt değil.

## Karar
Okuma için tek kural: `ref.watch(node)` her yerde. `LayoutBuilder` gibi builder'ların içinde lexical capture ile çalışır. İki ayrı zihinsel model reddedildi.

## Uygulama (0.x P2, 01.12.2026)
- **Açık soru cevaplandı:** `ref.watch`, Flutter'ın build/layout/paint fazında (`SchedulerPhase.persistentCallbacks`) çağrılırsa widget'ın bağımlılığı olur. Build içindeyse izleyicinin `track` çağrısıyla, build döndükten sonra (ör. `LayoutBuilder` geri çağrısı) ise `WatcherNode.extend` ile. Olay işleyicilerinde (`onPressed`, idle fazı) yalnızca okur, abonelik oluşturmaz.
- Bu, API ile garanti ediliyor; lint gerekmiyor. Her üç durum widget testleriyle korunuyor (`test/flutter/widgets_test.dart`). Davranışı tersine çeviren mutasyonlar (`extend`'i kaldırmak; olay işleyicisinde de izlemek) testlerde yakalanıyor.
