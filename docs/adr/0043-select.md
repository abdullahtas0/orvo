# ADR-0043: `select`: bir değerin bir parçasını izlemek
- Durum: Kabul
- Tarih: 2026-12-04
- Kod: `packages/orvo/lib/src/api/defs.dart` (`NodeDefSelect`, `_Selection`)
- Dayandığı: [ADR-0006](0006-tek-okuma-kurali.md) (tek okuma kuralı), [ADR-0021](0021-anahtarli-tanimlar.md) (anahtarlı tanımların bırakılması)
- Kapattığı issue: #45

## Bağlam
Bir query, oturum açmış hesabın yalnızca kimliği değişince yeniden yüklenmeli. `me`'nin herhangi bir alanı değişince değil. `MeResponse` `==`'su olmayan üretilmiş bir sınıf, bu yüzden `me`'yi izlemek her profil yenilemesinde yeniden yükletiyor. Uygulama alan başına bir top-level `derived` yazdı. riverpod'da `select` var.

## Karar
**`def.select(selector, {equals})`** bir `DerivedDef<R>` döner. Değeri `selector(ref.watch(def))`'dir ve yalnızca seçilen parça `==` (ya da `equals`) ile değişince değişir.

Seçici her çağrıda yeni bir closure olur ve karşılaştırılmaz. Bu yüzden seçim bir `family` üyesi gibi anahtarlanır. Anahtar (kaynak, seçici fonksiyon) çiftidir:
- **Aynı seçim, aynı node:** aynı tear-off ya da top-level fonksiyonla yapılan seçimler aynı node'u paylaşır. Kaynak aynı family anahtarıysa (`user(3)`) da paylaşılır.
- **Satır içi closure:** her hesaplamada yeni bir seçim node'u yaratır. Eskisi kimse izlemeyince bir sonraki turda bırakılır (INV-34). Bu, riverpod'un her `watch(p.select(...))`'te kurduğu dinleyicinin karşılığıdır. Bağımlı yalnızca bir bağımlılığı değişince yeniden hesaplandığı için bu maliyet nadir ödenir.
- **Closure'ın yakaladığı değişkenler:** bir çalışmanın seçimi o çalışmanın closure'ıdır, eski bir seçicinin sonucu yeni çalışmaya sızmaz.
- **Scope:** kaynak override edilmişse seçim o scope'ta hesaplanır (ADR-0031). Hiçbir şey bildirilmez.

## Değişmezler
- **INV-63:** Bir seçimi izleyen hesaplama tam olarak seçilen parça değişince yeniden çalışır. Her an kaynağın güncel değerinin seçimini görür.

## Reddedilenler
- **Seçiciyi bağımlı node'a bağlı, konuma göre önbelleğe alınan bir yapı** (çağrı sırası, bağımlı node): seçici değişince eski node'un değeri eski seçiciyle hesaplanmış olur. Bunu doğru yapmak çekirdekte yeni bir geçersiz kılma yolu ister. Family anahtarı her durumda doğru ve çekirdeğe dokunmuyor.
- **Grafa filtreli kenar eklemek** (kaynak değişince bağımlıyı kirletmeden önce seçiciyi çalıştırmak): her değişiklik yolunda ek bir kontrol demek. Benchmark'larda ölçülen yol bu.

## Sonuçlar
- Yeni public API: `NodeDefSelect.select`.
- Alan başına `derived` yazmaya gerek kalmıyor. Kalıcı ve adlandırılmış bir parça isteyen yine `derived` yazabilir.
