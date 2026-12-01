# ADR-0001: Kararlar ADR ile kayıt altına alınır
- Durum: Kabul
- Tarih: 2026-12-01

## Bağlam
Proje AI ile birlikte sıfırdan yazılıyor. Kararlar yazılı olmazsa her oturumda baştan tartışılır, ya da AI farkında olmadan bir kararı bozar.

## Karar
Mimariyi, public API'yi, bağımlılıkları veya bir değişmezi etkileyen her karar `docs/adr/` altında yazılır. Kod, kabul edilmiş ADR'lere uyar. Bir ADR'yi değiştirmek için yeni bir ADR yazılır.

## Sonuçlar
- Repo kökündeki `CLAUDE.md`, AI oturumlarını bu klasöre yönlendirir.
- Her PR açıklaması, etkilediği ADR'leri listeler.
