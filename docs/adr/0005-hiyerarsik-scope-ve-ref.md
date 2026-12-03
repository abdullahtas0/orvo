# ADR-0005: Hiyerarşik scope + context'siz ref
- Durum: Uygulandı (kök scope 0.x'te, iç içe scope'lar 1.4'te: [ADR-0031](0031-alt-agac-scope.md))
- Tarih: 2026-12-01

## Bağlam
provider'da route/dialog geçişlerinde context kopuyor (#862). Riverpod'un `ProviderScope` + `ref` modeli bunu çözüyor ve yaygın kabul görmüş durumda.

## Karar
- Uygulamanın kökünde tek bir scope widget'ı. Alt ağaçta override için iç içe scope'lar.
- Durum, `BuildContext` gerektirmeyen bir `ref` üzerinden okunur ve yazılır.

## Açık sorular
- İç içe scope'ların bellek modeli: alt scope dispose edilince, sadece o scope'ta oluşmuş node'lar mı gider? (Risk P1: scope bellek sızıntısı.)
- Widget dışı (servis, test) kullanımda scope'un adı ve yaşam süresi.

## Uygulama durumu (01.12.2026)
- **Uygulandı:** kök `OrvoScope` (container'ı kurar, yaşam döngüsünü bağlar, kendisiyle birlikte dispose eder); context gerektirmeyen `Ref` (`OrvoContainer` ve widget'larda); container düzeyinde override'lar.
- **Henüz yok:** iç içe scope'lar (alt ağaçta override). Bellek modeli ve "override edilmemiş türetilmiş tanım, override edilmiş bir tanımı okursa hangisini görür" sorusu hâlâ açık. Talep ve tasarımla birlikte ayrı bir adımda ele alınacak.

## 1.0 kararı (02.12.2026)
İç içe scope'lar 1.0'da yok. Kendi container'ını kuran iç içe bir `OrvoScope` `NestedScopeError` (OV010) fırlatıyor. Böylece hiyerarşik scope sonradan, mevcut uygulamaların davranışını değiştirmeden eklenebilir ([ADR-0022](0022-1.0-api-dondurma.md)). Yalıtılmış bir container için `OrvoScope.withContainer` kullanılır.

## 1.4 (03.12.2026)
İç içe scope'lar [ADR-0031](0031-alt-agac-scope.md) ile geldi. Açık sorular orada kapandı: override edilmemiş hesaplanan bir tanım, override'a bağlıysa scope'ta, değilse ebeveynde yaşar; bu, bildirim olmadan bağımlılıklar izlenerek belirlenir. Scope kaldırılınca yalnızca onun oluşturduğu node'lar gider.

