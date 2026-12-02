# ADR-0027: `ref.optimistic`: sunucu verisinde iyimser güncelleme
- Durum: Kabul
- Tarih: 2026-12-03
- Kod: `packages/orvo/lib/src/api/optimistic.dart`, `packages/orvo/lib/src/api/container.dart`

## Bağlam
İyimser güncelleme: kullanıcının yaptığı değişiklik sunucu cevap vermeden ekranda görünür; istek başarısız olursa geri alınır.

**Bugünkü tarif** (`doc/guide/08-recipes.md`) değişikliği bir state'e yazıp hatada tersini uyguluyor (`n + 1`, sonra `n - 1`).
- Bir sayaç için doğru, genel değil: her değişikliğin tersi yazılamaz.
- Tersi yerine eski değeri geri yazmak (anlık görüntü) da yanlış. İstek sürerken gelen başka bir değişiklik ya da sunucudan gelen yeni veri silinir.

**Rakipler:**
- riverpod ve bloc'ta yardımcı yok; tarif anlık görüntü ile yazılıyor.
- TanStack Query (`onMutate`'te anlık görüntü, `onError`'da geri yazma) da anlık görüntü kullanıyor. Eşzamanlı iki değişiklikte biri kaybolabiliyor; dokümanı bunun için iptal ve yeniden yükleme öneriyor.

## Karar
**1. Katmanlar.** `ref.optimistic(target, update, request)` değişikliği bir katman olarak tutar.
- `target` bir async tanım (`query`, `asyncDerived`, anahtarlı bir üye).
- Ekranda görünen değer, sunucudan gelen son verinin üzerine bekleyen katmanların sırayla uygulanmasıdır.
- Bekleyen katmanlar şunların üzerinde de kalır:
  - sunucudan yeni veri gelince;
  - bir yenileme sürerken `previous` içinde.

**2. Hata.** İstek başarısız olursa yalnızca o katman kalkar. Diğer katmanlar ve sunucu verisi yerinde kalır. Hata `request`'in future'ından yeniden fırlatılır, böylece bir action içinden çağrılınca hata action'ın durumuna düşer.

**3. Başarı.** İstek başarılı olursa hedef invalidate edilir (ADR-0023): izleniyorsa yeniden yüklenir.
- Katman, istek bittikten sonra başlayan bir yüklemenin verisi gelince kalkar. Böylece eski değer bir an görünüp geri gelmez.
- Hedefi izleyen yoksa yeniden yükleme yapılmaz ve katman hemen kalkar.

**4. Veri yokken.** Hedefin henüz verisi yoksa (ilk yükleme, hata) katman bekler, veri gelince uygulanır.

**5. Yaşam döngüsü.** Hedefin node'u bırakılınca (INV-34) ya da container dispose edilince katmanlar düşer. İstek yine sonuçlanır; sonucu artık bir şey göstermez.

**6. Yerel state yok.** `state` sunucu verisi değil. Uzlaştırılacak bir "doğru" değeri yok, tarif yeterli. `optimistic` yalnızca async tanım alır.

**7. Yer.** `package:orvo/query.dart`'tan bir `Ref` extension'ı olarak gelir (ADR-0022: `Ref`'e üye eklenemez).

**8. Değişiklik iki kez uygulanabilir olmalı.** Sunucu değişikliği kaydedip cevabı istemciye ulaşmadan önce bir yeniden yükleme gelebilir. O veri değişikliği zaten içerir, katman da hâlâ uygulanır.
- Bu yüzden değişiklik "yoksa ekle", "işaretle" gibi tekrar uygulanınca aynı sonucu veren bir fonksiyon olmalı.
- Rehber bunu yazar; property testi böyle değişikliklerle çalışır.

## Değişmez (INV-44)
**İyimser katmanlar birbirini ezmez.**
- Görünen değer her an sunucu verisinin üzerine bekleyen katmanların sırayla uygulanmasıdır.
- Başarısız bir isteğin katmanı yalnızca kendisini geri alır.
- Başarılı bir isteğin katmanı, ondan sonra başlamış bir yüklemenin verisi gelmeden kalkmaz (izleyeni olmayan hedef hariç).

## Reddedilen seçenekler
- **Anlık görüntü ve geri yazma** (TanStack Query, riverpod tarifleri): eşzamanlı değişikliklerde veri kaybeder.
- **Kullanıcının ters fonksiyon vermesi:** her değişikliğin tersi yok (bir listeye ekleme, sıralama).
- **Başarıda katmanı hemen kaldırmak:** yeniden yükleme bitene kadar eski değer görünür, sonra yeni değer gelir. Ekran titrer.

## Doğrulama
- **Birim testleri:** her karar maddesi için.
- **Property testi:** rastgele iyimser değişiklikler, başarı, hata, sunucu verisi güncellemeleri ve yeniden yüklemelerle INV-44'ü bir kâhine karşı sınar.
- **Dogfood:** orvo news'te yer imi ya da okundu işareti uygun değil, çünkü ikisi de yerel state. Sunucuya yazan bir özellik yok; bu yüzden örnek uygulama (`example`) bir yapılacaklar listesiyle gösterir.
