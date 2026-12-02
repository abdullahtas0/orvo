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
| [0005](0005-hiyerarsik-scope-ve-ref.md) | Hiyerarşik scope + context'siz ref | Önerildi |
| [0006](0006-tek-okuma-kurali.md) | Tek okuma kuralı: `ref.watch` | Önerildi |
| [0007](0007-phase-aware-scheduler.md) | Phase-aware scheduler | Önerildi |
| [0008](0008-asyncvalue-sealed-4-durum.md) | AsyncValue: sealed, 4 durum | Önerildi |
| [0009](0009-watchall-semantigi.md) | `watchAll` semantiği | Önerildi |
| [0010](0010-iptal-modeli.md) | İptal: generation counter + CancelSignal | Önerildi |
| [0011](0011-persistence-codec.md) | Persistence: `Codec` + `PersistKey` | Önerildi |
| [0012](0012-uygulama-yasam-dongusu-cekirdekte.md) | Uygulama yaşam döngüsü çekirdeğin parçası | Önerildi |
| [0013](0013-olcum-kapisi.md) | Ölçülmeden performans iddiası yok | Kabul |
| [0014](0014-interop-yalnizca-dokuman.md) | Rakiplere runtime köprüsü yok | Önerildi |
| [0015](0015-gozlemci-api-cekirdekle-birlikte.md) | Gözlemci API'si çekirdekle birlikte tasarlanır | Önerildi |
| [0016](0016-offload-native-ve-web.md) | Offload: native'de isolate, web'de ana thread | Önerildi |
| [0017](0017-platform-sozlesmesi.md) | Bütün Flutter platformları birinci sınıf | Kabul |
| [0018](0018-reaktif-graf-algoritmasi.md) | Reaktif graf algoritması: push-pull, bekleyen yazmalar | Kabul |
| [0019](0019-tip-guvenli-yazma.md) | Yazmalar tanımın tipine göre derleme zamanında denetlenir | Kabul |
| [0020](0020-async-node-beklemek.md) | Bir async node'un sonucunu beklemek: `def.future` | Kabul |
| [0021](0021-anahtarli-tanimlar.md) | Anahtarlı tanımlar (`family`) ve izlenmeyen anahtarlı node'ların bırakılması | Kabul |
