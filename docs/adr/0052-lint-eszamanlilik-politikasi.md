# ADR-0052: Lint: dokunuşla başlayan action'ın eşzamanlılık politikası
- Durum: Kabul
- Tarih: 2026-12-31
- Kod: `packages/orvo_lint/lib/src/rules.dart` (`ActionWithoutPolicy`), `fixes.dart` (`AddPolicy`)
- Dayandığı: [ADR-0010](0010-iptal-modeli.md), [ADR-0037](0037-action-ve-ref-ergonomisi.md)
- Kapattığı issue: #98

## Bağlam
`action` ve `task` varsayılan olarak eşzamanlı çalışır. "Öde" düğmesine çift dokunmak, tanımda `Concurrency.drop` yazmıyorsa iki kez öder. Politika tek satır, ama unutulduğunu gösteren bir şey yok. Varsayılanı değiştirmek var olan uygulamaları bozar (ADR-0022).

## Karar
**`orvo_action_without_policy`**: olay işleyicisinin başlattığı, zaman uyumsuz iş yapan ve tanımında `concurrency:` yazmayan action'ı bildirir.
1. **Nerede bildirilir.** Başlatan yerde (`ref.run(pay, ...)`), çünkü sorun ancak bir olayla başlatılınca doğar. Hızlı düzeltme tanımı değiştirir, tanım başka dosyada olsa da. `Concurrency` o dosyada görünmüyorsa (`show task`) düzeltme sunulmaz.
2. **Olay işleyicisi.** `on...` argümanına verilen kapanış; aynı dosyada bu argümana verilen (`onPressed: _pay`) ya da işleyicinin çağırdığı metot ve fonksiyon (#106, bir düzey). `onCreate` ve `onInit` hariç: kullanıcı başlatmaz, bir kez çalışır.
3. **Yalnızca üst üste binebilen iş.** Gövde `async` ise ya da düz bir yazma (`ref.set`, `ref.update`, ...) dışında bir değer döndürüyorsa. Yalnızca durum yazan action dönünce bitmiştir.
4. **Zaten korunan düğme bildirilmez.** İşleyici koşullu (`busy ? null : ...`) ve koşul o action'ın izlenen durumundan geliyorsa (`ref.watch(pay)` ya da ondan hesaplanan bir yerel değişken). Koşul başka bir şeyse (form geçerli mi) bildirilir. İşleyici, action çalışırken onu başlatamıyorsa da bildirilmez (`if (ref.read(pay).isLoading) return;`, #106). Durumu okumak yetmez: koşul çalışan action'ı dışlamalı (`isLoading`, `is AsyncLoading`, ya da durumun verildiği bir fonksiyon), okuma işleyicinin içinde olmalı ve okuma ile başlatma arasında `await` bulunmamalı. Kontrol, metodu çağıran işleyicide de olabilir.
5. **Susturmak.** `concurrency:` yazmak yeter; `Concurrency.concurrent` da açık bir seçimdir.
6. **Hızlı düzeltmenin politikası.** `drop`; `onChanged` için `restart`, çünkü yazarken son değer geçerli olmalı.
7. **Varsayılan açık, düzeyi ipucu (`INFO`).** Kural çift çalışmanın zararlı olup olmadığını bilemez; bu yüzden uyarı değil.

## Nasıl çalışır
Kural çalışırken başka dosyanın çözümlenmiş kodu alınamaz, sözdizimi ağacı alınabilir (`getParsedLibraryByElement`). Bu yüzden 3. madde sözdizimine bakar. Tipi yazılmamış bir değişkenin başlatıcısı analyzer'ın API imzasına girer (`analyzer@14.8.0:lib/src/dart/analysis/unlinked_api_signature.dart:257-265`): tanıma politika eklenince çağıran dosya yeniden incelenir. Tipi açıkça yazılmış bir tanımda IDE'deki ipucu, çağıran dosya değişene kadar eski kalabilir.

## Ölçüm
Orvo news, örnek uygulama, belge örnekleri ve DevTools uzantısında ilk sürüm iki yer bildirdi:
- `signOut` (belge örneği): haklı, çift dokunuş iki çıkış isteği gönderiyordu. Örnek düzeltildi.
- `restoreSession` (`onCreate`): gereksiz. 2. maddedeki istisna bundan geldi.

Son hâlinde gereksiz uyarı kalmadı. #106'nın eklediği metotlar aynı kodda yeni bir yer bildirmedi. DevTools uzantısı kök ayarları almıyordu, eklenti orada çalışmıyordu; artık `.github/scripts/lint_own_code.py` üç uygulamayı da denetliyor. Örneklem küçük ve hepsi orvo'yu bilen birinin kodu; başka uygulamalardan gelen gereksiz uyarılar kuralın kapsamını yeniden açar.

## Bilinen sınırlar
Bildirilmeyenler: başka dosyanın işleyici olarak verdiği metot ve parametreyle gelen action. Bunlar gürültü değil, kaçırılan durumlardır. `family` üyesi action diye bir durum yok: `family()` action kurmaz, çalışırken hata verir (#113).

## Reddedilenler
- **Tanımda bildirmek.** Tanım kimin başlattığını bilmez; arka planda çalışan her action bildirilirdi.
- **Varsayılan kapalı.** Kuralı açacak kadar sorunu bilen, politikayı zaten yazar.
- **`WARNING`.** İki kez çalışması zararsız action'lar var.
- **`action`'ın varsayılanını `drop` yapmak.** Var olan uygulamaları sessizce değiştirir.

## Sonuçlar
- `orvo_lint` 1.5.0. `flutter analyze` ipuçlarını da hata sayar: yükselten uygulamalarda analiz adımı yeni ipucuyla kırılabilir; değişiklik kaydı kuralı ve nasıl susturulacağını yazar.
- `packages/orvo_lint/test/rules_test.dart` (`ActionWithoutPolicyTest`), `test/edits_test.dart` (`addPolicy`).
