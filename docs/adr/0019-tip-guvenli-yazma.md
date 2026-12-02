# ADR-0019: Yazmalar tanımın tipine göre derleme zamanında denetlenir
- Durum: Kabul
- Tarih: 2026-12-02
- Kod: `packages/orvo/lib/src/api/defs.dart` (`StateDef.to`, `StateWrite`), `container.dart` (`Ref.set`)

## Bağlam
`Ref.set` şu imzaya sahipti: `void set<T>(StateDef<T> def, T value)`. Dart'ta sınıf tip parametreleri kovaryant olduğu için `T` yalnızca tanımdan bir **alt sınır** alıyor. Değer de kendi alt sınırını ekleyince çıkarım ikisinin en küçük üst tipini seçiyor:

- `ref.set(count, 1.5)` (`count` bir `int` state) hatasız derleniyor: `T = num`. Çalışma zamanında `TypeError` atıyor.
- `ref.set(names, const [])` (`names` bir `List<String>` state) derleniyor: `T = List<dynamic>`. Niyet doğru, ama çalışma zamanında `TypeError` atıyor. DevTools uzantısını yazarken bu hataya düştük; hata bir action'ın içinde `AsyncError` olarak yutulduğu için test bulana kadar görünmedi.

Doğrulama (Dart 3.14.0, `dart analyze` ile denendi):
- Tanıma kontravaryant bir üst arayüz eklemek (`implements _Writes<void Function(T)>`) yasak: `wrong_type_parameter_variance_in_superinterface`.
- Extension type'ın temsilinde `T`'yi kontravaryant kullanmak yasak: `non_covariant_type_parameter_position_in_representation_type`.
- Bildirim yerinde varyans (`inout`) hâlâ deneysel bir özellik.

Yani `set(def, value)` biçiminde statik olarak güvenli bir imza Dart'ta yazılamıyor. Buna karşılık `update(def, (c) => ...)` güvenli: yatay çıkarım (Dart 2.18) `T`'yi closure'dan önce tanımdan sabitliyor, ve `update(count, (c) => c + 0.5)` derleme hatası veriyor.

## Karar
- Yazma, tanımın üzerinden kurulur: `ref.set(count.to(5))`. `to`, `StateDef<T>` üzerinde bir örnek metodu. Değerin bağlam tipi alıcının statik tipinden gelir (`T`).
  - `ref.set(count.to(1.5))` derleme hatası verir.
  - `ref.set(names.to(const []))` `List<String>` olarak çıkarılır ve çalışır.
- `Ref.set(StateWrite<Object?> write)` jenerik değildir. `StateWrite<T>` yazılacak tanımı ve değeri taşır.
- `update(def, fn)` olduğu gibi kalır, çünkü zaten güvenli.
- Kalan tek boşluk Dart'ın genel kovaryansı: `StateDef<num> d = count; d.to(1.5)`. Bu `to` çağrısında çalışma zamanı denetimiyle `TypeError` atar. Bu, `List<num> l = <int>[]; l.add(1.5)` ile aynı ve dilin bilinen sınırı.

## Sonuçlar
- API 1.0 dondurulmadan önce değişiyor. Kullanıcı yok, geçiş maliyeti yalnızca bizim kodumuz.
- Kodun okunuşu: "ref, count'u 5'e ayarla".
- Derleme hataları testle değil, `test/api/static_typing_test.dart` ile korunur. Bu test `dart analyze`'ı yanlış kullanım içeren bir dosyada çalıştırıp beklenen hataları arar.
