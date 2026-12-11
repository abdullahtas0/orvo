# ADR-0045: Gizli bir widget sorguyu tetiklemez
- Durum: Kabul
- Tarih: 2026-12-11
- Kod: `packages/orvo/lib/src/core/graph.dart` (`WatcherNode.paused`, `Graph.isActivelyObserved`, `Graph.onResumed`), `packages/orvo/lib/src/api/container.dart` (`_AsyncRunner.activelyWatched`, `onResumed`), `packages/orvo/lib/src/flutter/widgets.dart` (`_WidgetRef._updatePaused`)
- Dayandığı: [ADR-0023](0023-query.md) (query), [ADR-0041](0041-query-birakma-ve-refetch.md) (bırakma), [ADR-0044](0044-query-varsayilanlari.md) (tetikleyiciler)
- Kapattığı issue: #63

## Bağlam
25 ekranlı uygulama, aynı telefon ve aynı senaryoyla orvo 1.8 ve riverpod 3.5 ile ölçüldü (#48, #63). Uygulama öne gelince canlı hat yeniden bağlanıyor ve randevuları, vakaları ve başvuruyu `invalidate` ediyor. Vakalar sekmesi daha önce açılmıştı ve şu an Keşfet sekmesinin arkasında. Sonuç: `GET /v1/concierge/cases` riverpod'da 1, orvo'da 2 kez çağrıldı (3 koşunun 3'ünde de). Fazla istek gizli sekmenin yüklemesiydi; onu kimse görmedi, sekme bir sonraki `invalidate`'te zaten yeniden yüklendi.

orvo, `TickerMode` kapalıyken widget'ın **yeniden çizilmesini** zaten erteliyordu (`_WidgetRef._onInvalidate`). Ama gizli widget izleyici sayılmaya devam ettiği için sorgu arka planda hemen ağa çıkıyordu. Uygulamadaki geçici çözüm, her listede sekme gizliyken izlemeyi bırakıp son değeri elle saklamaktı.

riverpod 3.5, `TickerMode` kapalı bir widget'ın aboneliklerini duraklatır (`flutter_riverpod@3.5.0:lib/src/core/consumer.dart:420-428`). Duraklatılmış abonelikler `isActive`'e sayılmaz (`riverpod@3.5.0:lib/src/core/element.dart:454`). Duraklatılmışken geçersiz kılınan bir provider, yeniden görününce hesaplanır (`element.dart:863-883`).

## Karar
**1. Duraklatılmış izleyici.** `WatcherNode.paused` eklendi. Widget'ın izleyicisi, `TickerMode` kapalıyken (alttaki route, go_router'ın `StatefulShellRoute.indexedStack`'inde arkadaki dal) duraklatılır.
- Duraklatılmış izleyici okuduğu node'ları **canlı tutar** (`observerCount`). Sorgu bırakılmaz, `cacheTime` saymaz, değeri yerinde kalır.
- Değişiklik haberini yine alır. Yeniden çizim, bugünkü gibi görününceye kadar ertelenir.
- Ama **tetikleyici için izleyici sayılmaz.** `Graph.isActivelyObserved(node)`, node'u duraklatılmamış bir izleyicinin, bir effect'in ya da aktif gözlenen bir türetilmiş node'un gözlediğini söyler. Hiç duraklatılmış izleyici yokken gözlemci sayısından ibarettir, ek yürüyüş yapılmaz.

**2. Sorgu tetikleyicileri aktif izlemeye bakar.** Aşağıdakiler `watched` yerine `activelyWatched`'a bakar:
- `invalidate`: yalnızca duraklatılmış izleyicisi olan sorgu bayat işaretlenir, ağa çıkmaz.
- `refetchOnVisible` ve `refetchOnReconnect`.
- Polling: gizliyken zamanı gelen poll istek atmaz ve yeniden kurulmaz.

**3. Yeniden görününce.** İzleyici duraklatmadan çıkınca okuduğu node'lar (türetilmiş node'ların üzerinden) `Graph.onResumed` ile bildirilir. Sorgu, gizliyken `invalidate` edildiyse ve yüklemiyorsa bir kez yüklenir; polling yeniden kurulur. Yalnızca gizlenip yeniden gösterilen ve bu arada `invalidate` edilmeyen sorgu ağa çıkmaz: sekme değiştirmek tek başına tetikleyici değildir.

Duraklatma hemen, duraklatmadan çıkış bir microtask sonra uygulanır. Böylece başlayan yükleme bir build'in ortasında yazmaz.

**4. Kapsam.**
- `ref.listen` duraklatılmaz. Gizliyken de güncel veri isteyen widget onu kullanır.
- İlk izleme duraklatmadan etkilenmez. Gizli kurulan bir sekme (go_router dalları ilk kez açılırken) sorgusunu bugünkü gibi yükler.
- Retry ve süren yükleme etkilenmez. Gizlenen sekmenin yüklemesi iptal edilmez.
- Sorgunun izlediği bir şeyin değişmesi tetikleyici değildir, başka bir sorgudur ([09-query](../../packages/orvo/doc/guide/09-query.md)). Duraklatma bunu değiştirmez.
- Düz `IndexedStack`, arkadaki çocuklar için `TickerMode`'u kapatmaz. Gizli sayılmaları için `TickerMode(enabled: i == index, ...)` ile sarılırlar, go_router'ın yaptığı gibi.

## Değişmezler
- **INV-66:** Yalnızca gizli widget'ların izlediği bir sorgu hiçbir tetikleyicide ağa çıkmaz ve bırakılmaz. Gizliyken `invalidate` edildiyse, izleyicilerinden biri yeniden görününce bir kez yüklenir.

## Reddedilenler
- **Gizli izleyicinin canlılığını bırakmak.** Var olan INV-37 makinesi kendiliğinden işlerdi. Ama sorgu `cacheTime` dolunca bırakılır, süren yükleme iptal edilir ve sekme her gösterilişte `staleTime`'a göre yeniden yüklenirdi. Sekme değiştirmek ağ isteği olurdu.
- **Opt-out (`OrvoScope(pauseHiddenWidgets: false)`).** Gizliyken güncel veri isteyen widget için `ref.listen` var. Ayrı bir anahtar, aynı ihtiyaç için ikinci bir yol olurdu.
- **`Visibility.of`'a da bakmak.** Bir bağımlılık kurar ve görünürlük değişince widget'ı yeniden çizdirir. Var olan yeniden çizim ertelemesi de `TickerMode`'a bakıyor; ikisi aynı sinyali kullanmalı.

## Sonuçlar
- Davranış değişikliği: yalnızca gizli widget'ların izlediği sorgu `invalidate`'te, görünür olmada, yeniden bağlanmada ve polling'de ağa çıkmaz; yeniden görününce yüklenir.
- Yeni public API yok. Çekirdekte `WatcherNode.paused`, `Graph.isActivelyObserved`, `Graph.onResumed`.
- Okuma, yazma ve izleme yolları değişmedi. Duraklatılmış izleyici yokken `isActivelyObserved` yalnızca bir sayaca bakar; abone yürüyüşü yalnızca tetikleyicide ve yalnızca duraklatılmış izleyici varken yapılır. Ölçülmedi, performans iddiası yok (ADR-0013).
