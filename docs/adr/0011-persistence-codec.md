# ADR-0011: Persistence: `Codec` + `PersistKey`
- Durum: [ADR-0028](0028-kalicilik.md) ile kapandı (03.12.2026). `PersistKey` record'ı yerine düz bir `String` anahtar seçildi; DAG sınırı gerekmedi, çünkü kalıcı değer bir `state` ve hiçbir şeye bağlı değil.
- Tarih: 2026-12-01

## Karar
- Serileştirme açık bir `Codec<T, S>` ile yapılır. Reflection ve codegen yok ([ADR-0003](0003-codegen-yok.md)).
- Anahtarlar `PersistKey` record'ları.
- Kalıcı node'lar DAG sınırına uyar: kalıcı bir node, kalıcı olmayan türetilmiş bir node'a bağlı olamaz.

## Açık sorular
- Şema sürümü ve migrasyon, şifreleme, web'de depolama.
- Persist ile restoration ([ADR-0012](0012-uygulama-yasam-dongusu-cekirdekte.md)) arasındaki sınır.
