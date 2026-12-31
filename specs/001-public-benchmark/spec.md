# Özellik Spec'i: Herkese açık benchmark (orvo, bloc, riverpod)

**Dal**: `001-public-benchmark` | **Tarih**: 2026-12-31 | **Durum**: Kabul

**İstek**: "Kullanıcılara bağımsız bir benchmark göstermek istiyorum, GitHub Actions üzerinden. orvo, bloc ve riverpod benchmark'larını istiyorum."

## Kullanıcı senaryoları ve testler

### Senaryo 1: Sonucu görmek (P1)
Paket seçen bir Flutter geliştiricisi, orvo, bloc ve riverpod'un aynı uygulamadaki kare maliyetini, GitHub'ın makinesinde ölçülmüş hâliyle tek sayfada görür.

**Neden P1**: İstenen şeyin kendisi. Tek başına değer verir.

**Bağımsız test**: İş akışı elle çalıştırılır; sonuç sayfası ve koşu özeti oluşur.

**Kabul**:
1. **Verilen** bitmiş bir ölçüm, **ne zaman** sayfa açılırsa, **o zaman** her iş yükü için her kütüphanenin medyanı, en düşük ve en yüksek koşusu, sürümleri, makine, commit ve koşunun bağlantısı görünür.
2. **Verilen** orvo'nun daha yavaş olduğu bir iş yükü, **ne zaman** tablo üretilirse, **o zaman** orvo hızına göre sıralanan yerinde durur; satır gizlenmez.
3. **Verilen** her koşuda aynı kütüphanenin hızlı olmadığı iki kütüphane, **ne zaman** tablo üretilirse, **o zaman** fark "no clear difference" diye yazılır.

### Senaryo 2: Ölçümü tekrarlamak (P2)
Sonuca güvenmeyen biri repoyu fork'lar ve aynı ölçümü kendi hesabında çalıştırır.

**Neden P2**: Testi orvo'nun yazarı yazdı. Güven, tekrarlanabilirlikten gelir.

**Bağımsız test**: Workflow, repo adına ya da bir secret'a bağlı değildir.

**Kabul**:
1. **Verilen** bir fork, **ne zaman** Actions'tan `benchmark` çalıştırılırsa, **o zaman** sonuç o fork'ta oluşur.

### Senaryo 3: Güncel kalmak (P3)
Sayfa her hafta ve her `orvo` sürümünde elle iş yapılmadan yenilenir. Eski koşular durur.

**Kabul**:
1. **Verilen** yeni bir `vX.Y.Z` etiketi, **ne zaman** ölçüm biterse, **o zaman** sayfa yenilenir ve koşunun ham sonucu arşive eklenir.

### Uç durumlar
- Bir kütüphanenin sonucu eksikse: rapor hata verir, sayfa yenilenmez.
- Bir uygulama ekranda yanlış değer gösterirse: test düşer, ölçüm sayılmaz.
- Ölçümü değiştiren bir PR: kısa bir ölçüm koşar, hiçbir şey yayınlamaz.

## Gereksinimler
- **FR-001**: Üç kütüphane aynı uygulamayı, aynı işte, aynı makinede çalıştırmalı.
- **FR-002**: Ölçüm Flutter'ın belgelediği yöntemi kullanmalı: integration test, `traceAction`, profil modu.
- **FR-003**: Varsayılan 10 ayrı koşu yapılmalı. Sıra dengeli olmalı: her kütüphane her sırada ve her diğerinin hemen ardından eşit sayıda çalışmalı.
- **FR-004**: bloc iki yazımla ölçülmeli: listeyi tutan tek `Cubit` ve hücre başına bir `Cubit`. riverpod güncel `Notifier` API'siyle ölçülmeli.
- **FR-005**: Kütüphaneler aynı koşu içinde karşılaştırılmalı. Hız iddiası ancak en az 8 koşunun hepsinde aynı kütüphane hızlıysa yazılmalı.
- **FR-006**: Satırlar hıza göre sıralanmalı; geride kalınan iş yükleri de gösterilmeli.
- **FR-007**: Sayfa, testi orvo'nun yazarının yazdığını ve sınırları açıkça söylemeli.
- **FR-008**: Ham sonuçlar indirilebilir olmalı.
- **FR-009**: Sayfa İngilizce olmalı ve README'den bağlanmalı.
- **FR-010**: Paketsiz Flutter sürümü de ölçülmeli ve her kütüphanenin ona eklediği süre yazılmalı.
- **FR-011**: Ortalamanın yanında yavaş kareler (p90) gösterilmeli. Eksik kare varsa ölçüm sayılmamalı.

## Başarı ölçütleri
- **SC-001**: README'den bir tıkla son sonuca ulaşılır.
- **SC-002**: Fork'ta tek ayar değişmeden çalışır.
- **SC-003**: Tam ölçüm bir saatin altında biter (ilk ölçüm 29 dakika; işçi makinelerinin hızı değişiyor).

## Varsayımlar ve kapsam dışı
- Makine GitHub'ın Linux işçisi. Telefon ölçümü yok; milisaniyeler telefonu temsil etmez.
- provider, signals ve saf Dart ölçümleri var olan benchmark'larda kalır.
- Sonuç hiçbir PR'ı engellemez; engelleyen ölçüm `ci.yml`'deki.
