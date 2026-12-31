# ADR-0054: Kuyruktaki çağrının değişikliği ekranda
- Durum: Kabul
- Tarih: 2026-12-31
- Kod: `packages/orvo/lib/src/api/offline.dart` (`queued(changes:)`), `packages/orvo/lib/src/api/container.dart` (`StandingChanges`)
- Dayandığı: [ADR-0027](0027-iyimser-guncelleme.md) (katmanlar, INV-44), [ADR-0030](0030-offline-kuyruk.md) (kuyruk, INV-47), [ADR-0034](0034-cok-hedefli-optimistic.md) (`change`, `changeEach`), [ADR-0048](0048-setdata-ve-reload-false.md)

## Bağlam
Bağlantı yokken yapılan bir beğeni kuyrukta bekler. Kullanıcı onu hemen beğenilmiş görmeli, uygulamayı kapatıp açsa da. Bugün bunu uygulama yazıyor (#107): `story` sorgusunun üstüne, `status.pending` içinde aynı kimliği arayan ikinci bir tanım (`shown`).
- Aynı değişiklik iki yerde yazılı: bağlantı varken `ref.optimistic`'te, yokken `shown`'da. Biri değişip diğeri kalabilir.
- Her ekran `story` yerine `shown` okumayı hatırlamalı. Unutan ekran eski değeri gösterir ve hiçbir şey uyarmaz.

`ref.optimistic` bu işi tek başına göremez: katmanı, isteğin başladığı andaki node'a bağlıdır. Kuyruktaki çağrı ise uygulama yeniden açıldıktan sonra oluşan node'da da görünmeli.

## Karar
**1. Tanım.** Kuyruğa alınan action değişikliğini bildirebilir:

```dart
sendLike.queued(
  id: 'like',
  codec: PersistCodec.string,
  changes: (id) => [story(id).change((s) => s.liked())],
)
```

- `changes`, ADR-0034'ün değişiklik listesini argümandan üretir. `ref` almaz: yeniden başlatmadan sonra da yalnızca saklanan argümanla aynı listeyi vermeli. `enqueue` anında, argüman kodlanırken bir kez çağrılır; argümanı sonradan değiştirmek onu etkilemez.
- Verilmezse kuyruk bugünkü gibi çalışır.

**2. Ne zaman görünür.** Çağrı kuyruktayken: beklerken, çalışırken, yeniden denenirken ve kuyruk durmuşken.
- Değişiklikler çağrı sırasıyla, sunucu verisinin üstüne uygulanır. Aynı değeri değiştiren iki çağrının ikisi de görünür.
- Sonradan oluşan node'lar da değişikliği alır: yeniden başlatmadan sonra, bırakılıp yeniden oluşan bir aile üyesinde ve `changeEach`'in ailesine sonradan katılan üyede. `optimisticAll`'da sonradan oluşan üye işleme dahil değildir; orada işlem bir istek kadar, burada saatlerce sürebilir.
- Aynı hedefi değiştiren iki kuyruğun değişiklikleri, kuyruğa alınma sırasıyla uygulanır. Önceki oturumdan kalan çağrılarda bu sıra yalnızca aynı kuyruğun içinde bilinir.
- Bir değişikliğin fonksiyonu hata fırlatırsa veri o değişiklik olmadan gösterilir ve hata bir kez bildirilir. `enqueue` başarısız olmaz: çağrı kuyruktadır ve çalışır.
- Kuyruk hedefi kendisi oluşturmaz ve yüklemez.

**3. Çağrı biterse.**
- **Başarı:** `ref.optimistic` gibi. Hedef yeniden yüklenir, değişiklik yeni veri gelene kadar kalır. Action'ın hedefi ayrıca `invalidate` etmesi gerekmez. `reload: false`, değişikliği veriye katar ve yüklemez (ADR-0048).
- **`discardHead`:** yalnızca o çağrının değişikliği kalkar, sonrakiler kalır.
- **Kuyruk durursa:** değişiklik kalır. Çağrı hâlâ kuyrukta ve `retryQueue` ile gidebilir; onu geri almak, kullanıcının işini söylemeden silmek gibi görünür. Ekran `status.isBlocked` ile durumu gösterir.

**4. Yeniden başlatma.** Değişiklikler, kuyruk ilk okunduğunda (ADR-0030, madde 4) ve saklanan argümanlar çözülünce görünür. Çözülemeyen ya da action'ı artık olmayan bir çağrının değişikliği yoktur; kuyruk onda zaten durur.
- Argüman geç çözülürse değişiklik, bu oturumda yapılan değişikliklerin altına girer; önce kuyruğa alınmıştır. Ekrandaki diğer değişikliklerin yeri değişmez.
- Çağrı, değişikliği çözülmeden başarıyla biterse kuyruktan ancak çözülünce çıkar. Yoksa hedef yeniden yüklenmezdi.

**5. Tekrar uygulanabilir olmalı.** Sunucu çağrıyı uyguladıktan sonra, yanıt istemciye ulaşmadan gelen veri değişikliği zaten içerir ve üstüne bir kez daha uygulanır. Kural ADR-0027'dekiyle aynı: `s.liked ? s : ...`.

**6. Scope.** Kuyruk ait olduğu container'da çalışır. Bir scope'un kendi override'ıyla ayrıca hesapladığı bir hedef başka bir sunucunun verisi olabilir; kuyruk onu değiştirmez.

## Değişmez (INV-74)
Bir hedefin görünen verisi her an, sunucu verisinin üstüne kuyruktaki çağrıların değişikliklerinin çağrı sırasıyla uygulanmış halidir; hedefin node'u çağrıdan önce de sonra da oluşmuş olsa. Kuyruktan atılan çağrının değişikliği kalkar, başarıyla bitenin değişikliği INV-44'e uyar.

## Reddedilen seçenekler
- **Elle yazmayı sürdürmek:** iki kopya sessizce ayrışır; unutulan ekran sessizce eski değeri gösterir.
- **Değişikliği action'ın içine koymak** (`ref.optimistic` çağıran bir action'ı kuyruğa almak): action bağlantı gelene kadar başlamaz, değişiklik de o ana kadar görünmez.
- **Değişmiş veriyi saklamak:** sunucunun o arada değişen verisini ezer. Argüman saklanıp değişiklik yeniden hesaplanır.
- **Kuyruk durunca değişikliği geri almak:** yukarıda, madde 3.

## Sonuçlar
- Ekranlar sunucu sorgusunu okur; bekleyen çağrıyı bilmeleri gerekmez.
- Aynı değişiklik fonksiyonu `ref.optimistic` ile de kullanılabilir.
- Bir node oluşurken bekleyen değişiklikler aranır; kuyrukta değişiklik yokken bu tek bir boşluk kontrolüdür.

## Doğrulama
- Birim testleri: her karar maddesi.
- Property testi: rastgele çağrı, bağlantı, başarı, hata, atma, yenileme, node bırakma ve yeniden başlatma ile INV-74.
- Hikâye akışı karşılaştırması `shown` olmadan aynı davranış testlerinden geçer.
