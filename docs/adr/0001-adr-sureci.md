# ADR-0001: Kararlar ADR ile kayıt altına alınır
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Proje sıfırdan yazılıyor. Kararlar yazılı olmazsa her çalışma oturumunda baştan tartışılır ya da farkında olmadan bozulur.

## Karar
Mimariyi, public API'yi, bağımlılıkları veya bir değişmezi etkileyen her karar `docs/adr/` altında yazılır. Kod, kabul edilmiş ADR'lere uyar. Bir ADR'yi değiştirmek için yeni bir ADR yazılır.

## Sonuçlar
- Repo kökündeki `CLAUDE.md` geliştirme kurallarını ve bu klasörü gösterir.
- Her PR açıklaması, etkilediği ADR'leri listeler.
