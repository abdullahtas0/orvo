# ADR-0053: Anahtar başına eşzamanlılık: `concurrencyKey`
- Durum: Kabul
- Tarih: 2026-12-31
- Kod: `packages/orvo/lib/src/api/defs.dart` (`action`), `container.dart` (`_ActionRunner`, `_Lane`)
- Dayandığı: [ADR-0010](0010-iptal-modeli.md), [ADR-0021](0021-anahtarli-tanimlar.md)
- Kapattığı issue: #113

## Bağlam
`Concurrency` bütün action için geçerli. Listedeki beğen düğmesinde kural gönderi başına istenir: iki gönderi aynı anda gider, ama aynı gönderiye art arda iki dokunuş birbiriyle yarışmaz.
- `queue`, `drop` ve `restart` diğer gönderileri de bekletir, yok sayar ya da iptal eder.
- `concurrent` aynı gönderinin iki isteğini yarıştırır; sunucuda ilk dokunuş kalabilir.
- `family` action kurmaz (ADR-0021) ve hata mesajı "anahtarı argüman olarak verin" der; bu da ilk iki maddeye döner.

## Karar
`action(..., concurrencyKey: (argument) => anahtar)`.
1. **Politika anahtar başına uygulanır.** Anahtarı eşit çağrılar politikayı paylaşır, farklı olanlar birbirini etkilemez. `queue`, `drop`, `restart` ve `debounce` için aynıdır; `concurrent` için bir etkisi yoktur.
2. **Anahtar argümandan hesaplanır** ve değerle karşılaştırılır (`int`, `String`, enum, record, `==` tanımlı sınıf).
3. **Verilmezse bir şey değişmez:** bütün çağrılar aynı şerittedir.
4. **Durum tektir.** `ref.watch(action)` yine en son başlayan çalışmayı gösterir. Satır başına "gönderiliyor" bilgisi gerekiyorsa uygulama onu state'inde tutar.
5. **İşi biten anahtar tutulmaz.** Süren, bekleyen ya da ertelenmiş çağrısı kalmayan anahtarın şeridi silinir.
6. **`task` almaz:** argümanı yok.

## Reddedilenler
- **`family((id) => task(...))`.** Üye izlenmeyince bırakılır (INV-34); beğeni isteği satır ekrandan çıkınca iptal olurdu. Önlemek için action üyelerine ayrı bir ömür kuralı gerekirdi.
- **`Concurrency.queue.per((String id) => id)`.** `Concurrency` argümanın tipini bilmez; yanlış tipte bir fonksiyon ancak çalışırken hata verirdi. Parametre olunca derleyici denetler.
- **Argümanın kendisini anahtar saymak.** Var olan `drop` action'larını sessizce değiştirirdi: farklı argümanla ikinci dokunuş bugün yok sayılıyor.

## Sonuçlar
- INV-73. `test/api/action_key_test.dart`: rastgele çağrı dizilerinde anahtarlı action, anahtar başına ayrı bir action gibi davranır.
- `family` hata mesajı `concurrencyKey`'i söyler.
- Parametrenin tipi yazılmalıdır (`(Note note) => note.id`): Dart onu gövdeden çıkaramaz.
- `concurrencyKey` hata verirse yalnızca o çağrı başarısız olur: action gövdesi hata vermiş gibi sonuçlanır, hiçbir çağrı iptal edilmez.
