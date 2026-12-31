# Özellik Spec'i: Hızla değil, doğru davranışla öne çıkmak

**Dal**: `002-correct-by-default` | **Tarih**: 2026-12-31 | **Durum**: Taslak

**İstek**: "Testlerden gelen sonuçları iyi değerlendirmek gerek, bunlar projeyi ileriye taşıyacak. Yapmamız gerekenleri Spec Kit ile planlayıp repoya issue aç."

## Dayanak
[RESULTS.md, 16. tur, 2026-12-31](../../packages/orvo/benchmark/RESULTS.md#round-16-2026-12-31-orvo-bloc-and-riverpod-on-githubs-machine) ([koşu](https://github.com/abdullahtas0/orvo/actions/runs/52947156957)):
- Hücre başına `Cubit` ile yazılan bloc ve orvo üç iş yükünde de başa baş.
- orvo, yeniden çizilen widget başına sade Flutter'a yaklaşık 1 µs ekliyor. Çekirdeği hızlandırmak kullanıcıya görünür bir şey kazandırmaz.
- Aynı özellik orvo'da 57, riverpod'da 181, bloc'ta 223 satır (15. tur). Ayrışan yer burası.

## Kullanıcı senaryoları

### Senaryo 1: Paketi doğru nedenle seçmek (P1), [#96](https://github.com/abdullahtas0/orvo/issues/96)
README'yi okuyan geliştirici önce doğru davranışı ve az kodu görür. Hız bölümü günceldir ve bloc'a haksızlık etmez.

**Kabul**:
1. Davranış ve az kod bölümleri hız bölümünden önce gelir.
2. Flutter grafiği 16. turun yöntemiyle ölçülmüştür: paketsiz taban, iki bloc yazımı, `Notifier`, dengeli sırada 10 koşu.
3. Her sayının tarihi, makinesi ve hangi yazıma ait olduğu bellidir; tek bir yazım "bloc" diye genellenmez.

### Senaryo 2: Davranışı karşılaştırmak (P1), [#97](https://github.com/abdullahtas0/orvo/issues/97)
Sonuç sayfası milisaniyelerin yanında, hangi kütüphanenin hangi senaryoyu geçtiğini ve bunun kaç satır tuttuğunu gösterir.

**Kabul**:
1. Sayfa her kütüphane için sürümü, geçen ve kalan senaryoları, satır sayısını, yazılan tipleri ve ek paketleri gösterir.
2. Kütüphanede hazır olmadığı için elle yazılan parçalar başarısızlık değil, "elle yazıldı" diye işaretlenir.
3. Bir rakibin geçip orvo'nun kaldığı senaryo da görünür; bunun testi vardır.

### Senaryo 3: Çift dokunuşu yazarken fark etmek (P2), [#98](https://github.com/abdullahtas0/orvo/issues/98)
`action` varsayılan olarak eşzamanlı çalışır; `Concurrency.drop` yazılmazsa ödeme iki kez gider. Lint, dokunuşla başlayan ve politikası yazılmamış action'ı bildirir.

**Kabul**:
1. Politikası açıkça yazılmış action için uyarı yoktur; `Concurrency.concurrent` da açık bir seçimdir.
2. Tanım başka dosyadayken de doğru çalışır.
3. Hızlı düzeltme politikayı ekler.

### Senaryo 4: Yapay zekâ aracının doğru kod yazıp yazmadığını bilmek (P2), [#99](https://github.com/abdullahtas0/orvo/issues/99)
Aynı görevler üç kütüphane için bir araca verilir, aracın görmediği davranış testleriyle denetlenir.

**Kabul**:
1. Her görev her kütüphane için birden çok kez koşar; sonuç geçen koşuların oranı ve koşu sayısıdır.
2. Model, sürümü, görev metinleri ve gizli testler kayıtlıdır.
3. orvo `llms-full.txt` ile ve onsuz ölçülür.
4. Sonuç kim önde olursa olsun yayınlanır; orvo'daki hatalar issue olur.

### Senaryo 5: Telefondaki maliyeti bilmek (P3), [#100](https://github.com/abdullahtas0/orvo/issues/100)
Aynı ölçüm bağlı bir telefonda tek komutla çalışır.

**Kabul**:
1. Komut 10 dengeli koşuyu profil modunda yapar, aynı raporu yazar.
2. Rapor cihazı ve işletim sistemini adıyla söyler.
3. Orta seviye bir Android telefondaki ölçüm RESULTS.md'dedir.

### Senaryo 6: `orvo_lint`'i etiketle yayınlamak (P3), [#101](https://github.com/abdullahtas0/orvo/issues/101)
Lint kuralları artacak; her yayın bir bilgisayardaki oturuma bağlı kalmamalı.

**Kabul**:
1. `orvo_lint-vX.Y.Z` etiketi testleri ve deneme yayınını koşar, etiketin sürümle aynı olduğunu denetler, sonra yayınlar.
2. İş akışını ya da pubspec'i değiştiren PR deneme yayınını koşar, yayınlamaz.
3. pub.dev'de zaten olan sürüm atlanır.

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
