# Mimari karar kayıtları (ADR)

Her önemli karar burada bir dosya olarak yazılır. Kabul edilmiş bir karar, yeni bir ADR yazılmadan değiştirilmez.

## Durumlar

- **Önerildi:** araştırmadan geldi, prototipte doğrulanacak
- **Kabul:** prototip veya kanıtla doğrulandı, uygulanıyor
- **Değiştirildi:** yerine yeni bir ADR geldi (link verilir)
- **Reddedildi:** gerekçesiyle kayıtta kalır

## Şablon

```
# ADR-XXXX: Başlık
- Durum: Önerildi | Kabul | Değiştirildi (ADR-YYYY) | Reddedildi
- Tarih: YYYY-AA-GG

## Bağlam
## Karar
## Sonuçlar
## Kanıt
## Açık sorular
```

## Liste

| No | Karar | Durum |
|---|---|---|
| [0001](0001-adr-sureci.md) | Kararlar ADR ile kayıt altına alınır | Kabul |
| [0002](0002-paket-sayisi-ve-isim.md) | 2 paket: `orvo` + `orvo_lint` | Kabul |
| [0003](0003-codegen-yok.md) | v1'de codegen ve reflection yok | Kabul |
| [0004](0004-core-flutterdan-bagimsiz.md) | `core/` Flutter'dan bağımsız | Kabul |
| [0005](0005-hiyerarsik-scope-ve-ref.md) | Hiyerarşik scope + context'siz ref | Kısmen uygulandı (0.x P1/P2) |
| [0006](0006-tek-okuma-kurali.md) | Tek okuma kuralı: `ref.watch` | Kabul (0.x P2) |
| [0007](0007-phase-aware-scheduler.md) | Phase-aware scheduler | Kabul (F0.4) |
| [0008](0008-asyncvalue-sealed-4-durum.md) | AsyncValue: sealed, 4 durum | Kabul (0.x P3) |
| [0009](0009-watchall-semantigi.md) | `watchAll` semantiği | Ertelendi: 1.0'da `def.future` ile karşılanıyor |
| [0010](0010-iptal-modeli.md) | İptal: generation counter + CancelSignal | Kabul (0.x P3 async, 0.x P4 action) |
| [0011](0011-persistence-codec.md) | Persistence: `Codec` + `PersistKey` | ADR-0028 ile kapandı |
| [0012](0012-uygulama-yasam-dongusu-cekirdekte.md) | Uygulama yaşam döngüsü çekirdeğin parçası | Kabul (F0.6) |
| [0013](0013-olcum-kapisi.md) | Ölçülmeden performans iddiası yok | Kabul |
| [0014](0014-interop-yalnizca-dokuman.md) | Rakiplere runtime köprüsü yok | Kabul |
| [0015](0015-gozlemci-api-cekirdekle-birlikte.md) | Gözlemci API'si çekirdekle birlikte tasarlanır | Kabul (F0.5) |
| [0016](0016-offload-native-ve-web.md) | Offload: native'de isolate, web'de ana thread | Kabul (F0.6) |
| [0017](0017-platform-sozlesmesi.md) | Bütün Flutter platformları birinci sınıf | Kabul |
| [0018](0018-reaktif-graf-algoritmasi.md) | Reaktif graf algoritması: push-pull, bekleyen yazmalar | Kabul |
| [0019](0019-tip-guvenli-yazma.md) | Yazmalar tanımın tipine göre derleme zamanında denetlenir | Kabul |
| [0020](0020-async-node-beklemek.md) | Bir async node'un sonucunu beklemek: `def.future` | Kabul |
| [0021](0021-anahtarli-tanimlar.md) | Anahtarlı tanımlar (`family`) ve izlenmeyen anahtarlı node'ların bırakılması | Kabul |
| [0022](0022-1.0-api-dondurma.md) | 1.0 öncesi API dondurma kararları | Kabul |
| [0023](0023-query.md) | `query`: tazelik, cache süresi, tazeleme tetikleyicileri, retry, invalidation | Kabul |
| [0024](0024-cekirdek-v2-hassas-isaretleme.md) | Çekirdek v2: okunan her türetilmiş node bağlı kalır, canlılık ayrı sayılır | Kabul |
| [0025](0025-cekirdek-v3-baglanti-nesneleri.md) | Çekirdek v3: bağımlılıklar liste yerine bağlantı nesneleriyle tutulur | Kabul |
| [0026](0026-sayfali-liste.md) | `paged`: sayfalı liste, sonsuz kaydırma | Kabul |
| [0027](0027-iyimser-guncelleme.md) | `ref.optimistic`: sunucu verisinde iyimser güncelleme | Kabul |
| [0028](0028-kalicilik.md) | `persisted`: kalıcı state, şema sürümü ve migrasyon | Kabul |
| [0029](0029-surec-olumunden-sonra-geri-yukleme.md) | `restorable`: süreç ölümünden sonra geri yükleme | Kabul |
| [0030](0030-offline-kuyruk.md) | `offlineQueue`: bağlantı yokken action'ları saklayıp sırayla oynatmak | Kabul |
| [0031](0031-alt-agac-scope.md) | Alt ağaç scope'ları: bağımlılığı izleyen otomatik kapsam | Kabul |
| [0032](0032-zamanda-gezinme-ve-history.md) | Zamanda gezinme (DevTools) ve `history` (undo/redo) | Kabul |
| [0033](0033-query-inspector.md) | DevTools Query Inspector ve hata enjeksiyonu | Kabul |
| [0034](0034-cok-hedefli-optimistic.md) | `ref.optimisticAll`: çok hedefli iyimser işlem | Kabul |
| [0035](0035-neden-yeniden-cizildi-ve-performans.md) | "Neden yeniden çizildi?" ve performans görünümü | Kabul |
| [0036](0036-listenable-ve-entegrasyonlar.md) | `ref.listenable` ve entegrasyon tarifleri | Kabul |
| [0037](0037-action-ve-ref-ergonomisi.md) | Action ve ref ergonomisi: `reset`, `attempt`, `task`, `refresh`, tipli `invalidate` | Kabul |
| [0038](0038-stateful-widget-ve-listen.md) | `OrvoStatefulWidget`, widget'ta `ref.listen`, `OrvoScope.onCreate` | Kabul |
| [0039](0039-ondispose.md) | `ref.onDispose` ve public `isDisposed` | Kabul |
| [0040](0040-persist-silme-ve-onyukleme.md) | Kalıcı değeri silmek ve depoyu önceden yüklemek | Kabul |
| [0041](0041-query-birakma-ve-refetch.md) | Key'siz query'leri bırakmak, `AsyncLoading.refetch`, `requireValue` | Kabul |
| [0042](0042-stream.md) | `stream`: akıştan beslenen değer | Kabul |
| [0043](0043-select.md) | `select`: bir değerin bir parçasını izlemek | Kabul |
| [0044](0044-query-varsayilanlari.md) | Container geneli query varsayılanları ve `invalidate(restartLoading:)` | Kabul |
| [0045](0045-gizli-widget-tetiklemez.md) | Gizli bir widget sorguyu tetiklemez | Kabul |
| [0046](0046-izlenmeyen-async-bayatlar.md) | İzlenmeyen async değer çalışmaz, bayatlar | Kabul |
| [0047](0047-async-hatalar-gozlemcide.md) | Başarısız async iş gözlemciye bildirilir | Kabul |
| [0048](0048-setdata-ve-reload-false.md) | `setData` ve `optimistic(reload: false)` | Kabul |
| [0049](0049-keepprevious.md) | `keepPrevious: false` ve `AsyncError.refetch` | Kabul |
| [0050](0050-paged-retry-ve-birakma.md) | `paged` için retry, cacheTime ve keepAlive | Kabul |
| [0051](0051-degere-bagli-polling.md) | Değere bağlı polling: `refetchIntervalFor` | Kabul |
| [0052](0052-lint-eszamanlilik-politikasi.md) | Lint: dokunuşla başlayan action'ın eşzamanlılık politikası | Kabul |
| [0053](0053-anahtar-basina-eszamanlilik.md) | Anahtar başına eşzamanlılık: `concurrencyKey` | Kabul |
| [0054](0054-kuyruktaki-cagrinin-degisikligi.md) | Kuyruktaki çağrının değişikliği ekranda: `queued(changes:)` | Kabul |
