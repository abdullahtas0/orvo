# Özellik Spec'i: Hızla değil, doğru davranışla öne çıkmak

**Dal**: `002-correct-by-default` | **Tarih**: 2026-12-31 | **Durum**: Taslak

**İstek**: "Testlerden gelen sonuçları iyi değerlendirmek gerek, bunlar projeyi ileriye taşıyacak. Yapmamız gerekenleri Spec Kit ile planlayıp repoya issue aç."

## Dayanak
[RESULTS.md, 16. tur](../../packages/orvo/benchmark/RESULTS.md):
- Hücre başına `Cubit` ile yazılan bloc ve orvo üç iş yükünde de başa baş.
- orvo, yeniden çizilen widget başına sade Flutter'a yaklaşık 1 µs ekliyor. Çekirdeği hızlandırmak kullanıcıya görünür bir şey kazandırmaz.
- Aynı özellik orvo'da 57, riverpod'da 181, bloc'ta 223 satır (15. tur). Ayrışan yer burası.

## Kullanıcı senaryoları

### Senaryo 1: Paketi doğru nedenle seçmek (P1), [#96](https://github.com/abdullahtas0/orvo/issues/96)
README'yi okuyan geliştirici önce doğru davranışı ve az kodu görür. Hız bölümü günceldir ve bloc'a haksızlık etmez.

**Kabul**: **Verilen** README, **ne zaman** hız bölümü okunursa, **o zaman** her sayının tarihi, makinesi ve hangi yazıma ait olduğu bellidir.

### Senaryo 2: Davranışı karşılaştırmak (P1), [#97](https://github.com/abdullahtas0/orvo/issues/97)
Sonuç sayfası milisaniyelerin yanında, hangi kütüphanenin hangi senaryoyu geçtiğini ve bunun kaç satır tuttuğunu gösterir.

**Kabul**: **Verilen** orvo'nun geçemediği bir senaryo, **ne zaman** sayfa üretilirse, **o zaman** o da görünür.

### Senaryo 3: Çift dokunuşu yazarken fark etmek (P2), [#98](https://github.com/abdullahtas0/orvo/issues/98)
`action` varsayılan olarak eşzamanlı çalışır; `Concurrency.drop` yazılmazsa ödeme iki kez gider. Lint, dokunuşla başlayan ve politikası yazılmamış action'ı bildirir.

**Kabul**: **Verilen** politikası açıkça yazılmış bir action, **ne zaman** analiz çalışırsa, **o zaman** uyarı yoktur; `Concurrency.concurrent` da açık bir seçimdir.

### Senaryo 4: Yapay zekâ aracının doğru kod yazıp yazmadığını bilmek (P2), [#99](https://github.com/abdullahtas0/orvo/issues/99)
Aynı görevler üç kütüphane için bir araca verilir, aracın görmediği davranış testleriyle denetlenir.

**Kabul**: **Verilen** orvo'nun geride kaldığı bir sonuç, **ne zaman** ölçüm biterse, **o zaman** yine yayınlanır ve hatalar issue olur.

### Senaryo 5: Telefondaki maliyeti bilmek (P3), [#100](https://github.com/abdullahtas0/orvo/issues/100)
Aynı ölçüm bağlı bir telefonda tek komutla çalışır.

### Senaryo 6: `orvo_lint`'i etiketle yayınlamak (P3), [#101](https://github.com/abdullahtas0/orvo/issues/101)
Lint kuralları artacak; her yayın bir bilgisayardaki oturuma bağlı kalmamalı.

## Gereksinimler
- **FR-001**: README'de tek bir bloc yazımının sonucu "bloc" diye genellenmemeli.
- **FR-002**: Davranış sonuçları elle kopyalanmamalı, testten üretilmeli.
- **FR-003**: Lint kuralının kapsamı ve varsayılanı önce ADR'de kararlaştırılmalı.
- **FR-004**: Lint kuralı gerçek uygulamada denenmeli; gereksiz uyarısı çoksa yayınlanmamalı.
- **FR-005**: Yapay zekâ ölçümü elle çalışmalı, modeli, sürümü ve koşu sayısını kaydetmeli.
- **FR-006**: Ölçüm yapılmadan yapay zekâ hakkında README'ye iddia yazılmamalı.

## Başarı ölçütleri
- **SC-001**: README'deki her karşılaştırma bir ölçüme ve tarihine bağlanır.
- **SC-002**: Sonuç sayfası davranışı ve kare maliyetini birlikte gösterir.
- **SC-003**: Bir sonraki `orvo_lint` sürümü etiketle yayınlanır.

## Kapsam dışı
- Çekirdeği hızlandırmak: 16. tur bunun için neden vermiyor.
- `action` varsayılanını değiştirmek: var olan uygulamaları bozar.
- `paged` için yeniden bağlanınca yenileme: [ADR-0050](../../docs/adr/0050-paged-retry-ve-birakma.md) bilerek dışarıda bıraktı.

## Açık sorular
- Senaryo 3: kural varsayılan olarak açık mı? ADR'de kararlaştırılacak.
- Senaryo 4: hangi model, kaç koşu ve ne kadar bütçe? Koşular ücretli; repo sahibi onaylamadan çalıştırılmaz.
- Senaryo 5: hangi telefon? Fiziksel cihaz gerekiyor.
