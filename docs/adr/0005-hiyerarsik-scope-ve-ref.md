# ADR-0005: Hiyerarşik scope + context'siz ref
- Durum: Önerildi
- Tarih: 2026-12-01

## Bağlam
provider'da route/dialog geçişlerinde context kopuyor (#862). Riverpod'un `ProviderScope` + `ref` modeli bunu çözüyor ve yaygın kabul görmüş durumda.

## Karar
- Uygulamanın kökünde tek bir scope widget'ı. Alt ağaçta override için iç içe scope'lar.
- Durum, `BuildContext` gerektirmeyen bir `ref` üzerinden okunur ve yazılır.

## Açık sorular
- İç içe scope'ların bellek modeli: alt scope dispose edilince, sadece o scope'ta oluşmuş node'lar mı gider? (Risk P1: scope bellek sızıntısı.)
- Widget dışı (servis, test) kullanımda scope'un adı ve yaşam süresi.
