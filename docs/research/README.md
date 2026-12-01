# Araştırma arşivi

Bu klasör, kod yazılmadan önce yapılan araştırmaları ve rakip analizlerini tutar. Buradaki iddialar, ADR'lerin (`docs/adr/`) kanıt kaynağıdır.

| Dosya | Tarih | İçerik |
|---|---|---|
| [2026-11-29-ortak-baglam.md](2026-11-29-ortak-baglam.md) | 29.11.2026 | Ekosistem verileri, issue kanıtları, rakiplerin kaynak kodu düzeyindeki mekanikleri, Orca/Gemini tartışmasından çıkan 10 karar |
| [2026-11-30-konsolidasyon-brief.md](2026-11-30-konsolidasyon-brief.md) | 30.11.2026 | 13 modülü en az pakete indirme görevi ve cevaplanacak sorular |
| [2026-11-30-urun-yapilandirma-raporu.md](2026-11-30-urun-yapilandirma-raporu.md) | 30.11.2026 | Paket sayısı (2), isim (`nova_state`; sonra `orvo` seçildi), import yolları, dokümantasyon mimarisi, 160/160 kontrol listesi |
| [2026-11-30-isim-ve-nihai-plan-vega.md](2026-11-30-isim-ve-nihai-plan-vega.md) | 30.11.2026 | İlk isim araştırması (`vega`), kullanıcı kararları, nihai plan |
| [gap-matrix.md](gap-matrix.md) | 01.12.2026 | Rakipler bugün ne yapıyor, ne yapmıyor: kaynak koduyla doğrulanmış karşılaştırma |
| [2026-12-01-isim-orvo.md](2026-12-01-isim-orvo.md) | 01.12.2026 | Marka yöntemi, 5 aday turu, `orvo` kararı |
| [2026-12-01-dogrulama.md](2026-12-01-dogrulama.md) | 01.12.2026 | Bağımsız doğrulama turu: bütün düzeltmeler ve raporlar (`verify/`) |

## Kaynak notu

İlk üç dosya, Orca çoklu ajan oturumunda geçici klasörlere yazılmıştı ve oradan silindi. İçerikleri 01.12.2026'da oturum kaydından olduğu gibi geri çıkarıldı. Dosyaların içinde geçen `/private/var/folders/...` ve `/private/tmp/...` yolları artık mevcut değil.

Mimari, red team ve roadmap worker'larının raporları kayıtta bulunamadı. Onların vardığı sonuçlar yalnızca ortak bağlamdaki 10 karar üzerinden biliniyor.

## Kurallar

- Doğrulanmamış iddia `DOĞRULANAMADI` olarak işaretlenir.
- Her iddia bir kaynağa bağlanır: `paket@sürüm:dosya:satır`, issue numarası veya resmi doküman URL'si.
- Rakip verileri zamanla eskir. Bir karar rakip verisine dayanıyorsa, karar verilmeden önce veri yeniden doğrulanır.
