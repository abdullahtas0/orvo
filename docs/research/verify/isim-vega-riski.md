# İsim Çakışma Değerlendirmesi: `vega` ve alternatifleri

Tarih: 2026-12-01. Hukuki tavsiye değildir. Bütün kontroller bu tarihte canlı olarak yapıldı. Doğrulanamayan her şey **DOĞRULANAMADI** olarak işaretlendi.

## Özet

| İsim | pub.dev (`x` / `x_lint`) | Yazılım markası / karışıklık | Arama (SEO) | Risk |
|---|---|---|---|---|
| **vega** | boş / boş | Vega görselleştirme dilbilgisi (12k yıldız, npm'de haftada 2,4M indirme), Amazon **Vega OS** (React Native SDK) | "vega flutter" ve "vega state management" aramalarında hep başka projeler çıkıyor | **yüksek** |
| braid | boş / boş | SEEK braid-design-system (1,6k yıldız), Braid HTTP protokolü, Dart'ta `braid_ui` (UI framework) | arama gürültüsü braintree paketlerinden geliyor | orta |
| strand | boş / boş | AWS **Strands Agents** (çok popüler AI framework'ü) | orta | orta |
| rill | boş / boş | Rill Data BI (3k yıldız), Go `destel/rill` (1,9k), Dart'ta **celados/rill**: "Reactive foundation for Dart and Flutter: signals…" (aynı alan, 2026-11-28'de güncellenmiş) | orta | **yüksek** (doğrudan rakip) |
| fluxion | boş / boş | Fluxion WiFi kırma / evil-twin aracı (6k yıldız, kötü çağrışım), pub.dev'de zaten **`flutter_fluxion`** adlı bir state management paketi var | kötü | **yüksek** |
| axis | boş / boş | Apache Axis, Axis Communications, npm `axis`, Flutter'daki `Axis` sınıfı (API'de isim çakışması) | çok gürültülü | **yüksek** |
| pivot | boş / boş | Pivot table ekosistemi, Pivotal, pub.dev'de `pivot_table` | çok gürültülü | orta-yüksek |
| **eddy** (yeni) | boş / boş | Ciddi bir yazılım markası yok (npm `eddy` 0.7.0, haftada 28 indirme) | "eddy flutter" araması aerodinamik flutter makaleleri getiriyor, rakip yazılım yok | **düşük** |
| **orbis** (yeni) | boş / boş | OpenOrbis PS4 toolchain (742 yıldız), npm `orbis` (haftada 21 indirme) | düşük gürültü | **düşük** |
| **spica** (yeni) | boş / boş | spica-engine BaaS (102 yıldız), Spica weather Flutter uygulaması (64 yıldız) | düşük-orta | düşük |
| rigel (yeni) | boş / boş | RigelEngine (1k yıldız, oyun), rigel vim teması | kişi adları çıkıyor | düşük (telaffuz sorunu var) |
| vela (yeni) | boş / boş | **KubeVela** (7,9k yıldız, CNCF), Target Vela CI, docs.vela.run'da "Connect with Flutter & Dart" | gürültülü | orta-yüksek |

## 1. `vega` ve pub.dev

`https://pub.dev/api/packages/<n>` bütün bu isimler için **404** döndü, yani hepsi boş: `vega`, `vega_lint`, `vega_core`, `vega_flutter`, `vega_state`, `vega_dart`, `vega_lite`, `vega_test`, `vega_devtools`, `flutter_vega`, `vegalite`, `dart_vega`, `vega_lite_dart`, `flutter_vega_lite`.

Arama gürültüsü:
- `https://pub.dev/api/search?q=vega` ilk sayfası: `live_game_lib, vega_multi_dropdown, interactive_gantt_chart, adaptive_gamification, flutter_native_gallery, apiverve_gasprices, just_save_gallery, apiverve_gamecharacter, vega_embed_flutter, shad`. Bir sonraki sayfa da var. Sonuçların çoğu "ga" ve "veg" alt dizelerinden gelen bulanık eşleşme.
- `https://pub.dev/api/search?q=package:vega` adı vega ile başlayan iki paket döndürüyor:
  - [`vega_embed_flutter`](https://pub.dev/packages/vega_embed_flutter): "A Flutter widget to embed vega-lite charts to flutter web". Sürüm 0.6.3, son yayın 2020-08-27, 5 beğeni, 30 günde 48 indirme. **Vega-Lite'ın Flutter sarmalayıcısı.** Gerçek bir Dart portu yok, bu paket yalnızca web'de çalışan bir embed.
  - [`vega_multi_dropdown`](https://pub.dev/packages/vega_multi_dropdown): sürüm 3.1.0, 6 beğeni.
- `q=vega state management` aramasında ilgili bir sonuç çıkmıyor.

## 2. Karışıklık yaratabilecek yazılımlar

- **Vega / Vega-Lite** ([vega.github.io](https://vega.github.io), [github.com/vega/vega](https://github.com/vega/vega) 12.058 yıldız, [vega/vega-lite](https://github.com/vega/vega-lite) 5.570 yıldız, aynı organizasyondan [vega/altair](https://github.com/vega/altair) 10.525 yıldız).
  - npm haftalık indirme ([api.npmjs.org](https://api.npmjs.org/downloads/point/last-week/vega)): `vega` 2.420.183, `vega-lite` 2.371.167, `vega-embed` 1.676.993. Güncel sürüm `vega` 6.4.0.
  - Dart veya Flutter için tam bir port yok. Var olan tek şey yukarıdaki web embed paketi.
  - Veri görselleştirme dünyasında "Vega" denince geliştiricinin aklına ilk bu proje geliyor.
- **Amazon Vega OS**: Fire TV'nin yeni nesil işletim sistemi ve "React Native for Vega" SDK'sı.
  - Kaynaklar: [developer.amazon.com/vega](https://developer.amazon.com/vega) (sayfa başlığı "Vega | Amazon Appstore Developer Portal") ve [Vega overview](https://developer.amazon.com/docs/vega/0.21/vega-overview.html). [developer.amazon.com/llms.txt](https://developer.amazon.com/llms.txt) şöyle tanımlıyor: "Vega is Amazon's next-generation operating system for Fire TV devices… supports … React Native". SDK içinde bir "Vega UI Component Library" de var.
  - "vega state management" DuckDuckGo aramasında Amazon'un [KeplerAppState](https://developer.amazon.com/docs/react-native-vega/0.72/keplerappstate.html) sayfası 3. sırada çıkıyor.
  - Bu, **cross-platform mobil/TV geliştirici kitlesinde** doğrudan çakışma demek. Flutter ile aynı pazara hitap ediyor.
- **AMD Radeon Vega** GPU mimarisi. Genel bilgi olduğu için burada ayrıca sorgulanmadı. Yazılım kütüphanesi olarak karışıklık riski düşük, ama arama gürültüsünü artırıyor.
- Diğer projeler:
  - [rajasekarv/vega](https://github.com/rajasekarv/vega): Rust ile yazılmış Spark, 2.225 yıldız.
  - [ApplikeySolutions/VegaScroll](https://github.com/ApplikeySolutions/VegaScroll): Swift, 2.898 yıldız.
  - [vega-org/vega-app](https://github.com/vega-org/vega-app): 1.763 yıldız.
  - [vegaprotocol/vega](https://github.com/vegaprotocol/vega): kripto protokolü.
- GitHub sayıları (abdullahtas0 token'ıyla):
  - `vega in:name`: 25.641 repo
  - `vega language:javascript`: 3.603
  - `vega language:typescript`: 1.949
  - `vega language:dart`: 141 (çoğu "vegan" ve "Las Vegas" eşleşmesi, en büyüğü 24 yıldız)

## 3. Marka (trademark)

Hiçbir kaynak otomatik olarak sorgulanamadı:
- USPTO `tmsearch.uspto.gov` bir SPA. API'ye yapılan POST isteği 405 döndü.
- EUIPO TMview API isteği "Request Rejected" ile reddedildi.
- WIPO Global Brand Database JavaScript gerektiriyor.
- Justia 403 döndü.

**Sonuç: DOĞRULANAMADI.**

"VEGA" çok yaygın bir kelime marka. Sınıf 9 ve 42'de çok sayıda tescil olması muhtemel. Amazon'un "Vega" adını yazılım ve SDK için kullanması, en azından bir başvuru ihtimalini artırıyor (bu da **DOĞRULANAMADI**).

Kullanıcının elle yapması gereken aramalar:
1. **USPTO**: https://tmsearch.uspto.gov/search/search-information adresinde "Expert search" seçin ve `WM:vega AND (IC:009 OR IC:042) AND LD:true` sorgusunu çalıştırın. Bu sorgu canlı kayıtları getirir. Sahip olarak "Amazon Technologies" geçenlere ayrıca bakın.
2. **EUIPO TMview**: https://www.tmdn.org/tmview/ adresinde Trade mark name = `VEGA`, Nice class = `9, 42`, Trade mark status = `Registered` + `Filed` filtreleriyle arayın. Territories alanını hem EM hem TR seçin.
3. **WIPO Global Brand Database**: https://branddb.wipo.int adresinde Brand name = `VEGA` (exact), Nice class = `9` ve `42`, Status = Active.
4. **TÜRKPATENT**: https://www.turkpatent.gov.tr/arastirma-yap adresinde Marka araştırması yapın, Marka adı = `VEGA`, sınıf `09` / `42`.

Aynı aramaları seçilecek alternatif için de tekrarlayın.

## 4. Arama ve SEO

DuckDuckGo HTML (`https://html.duckduckgo.com/html/`) sonuçları:
- **"vega flutter"**: 10 sonucun 7'si `vega_embed_flutter` (GitHub, demo sayfaları, pub.dev, itsallwidgets). Bir sonuç da "Vega Flutter DV" motosiklet kaskı (vegaauto.com). Yeni bir paketin bu aramada öne çıkması zor.
- **"vega state management"**: elastic/vega-view ve vega/editor DeepWiki "State Management" sayfaları, Amazon Vega KeplerAppState, Vega State Park, vega-mgmt.com. Bu arama **tamamen dolu.**
- **"vega dart package"**: Vega Darts (dart oku satan bir mağaza) ilk 7 sonucu kaplıyor.

Değerlendirme: SEO zorluğu **yüksek.** "vega" kelimesi tek başına hiçbir zaman sıralamaya giremez. Ancak "vega flutter state" gibi uzun kuyruklu ifadelerle bulunabilir.

## 5. Yedek isimler

pub.dev'de hepsi boş: `braid`, `braid_lint`, `strand`, `strand_lint`, `rill`, `rill_lint`, `fluxion`, `fluxion_lint`, `axis`, `axis_lint`, `pivot`, `pivot_lint` 404 döndü.

- **braid** (orta):
  - [seek-oss/braid-design-system](https://github.com/seek-oss/braid-design-system) 1.578 yıldız, braidchat/braid 937, Braid HTTP spec ([braid-org](https://github.com/braid-org/braid-spec)).
  - Dart'ta [gliscowo/braid_ui](https://github.com/gliscowo/braid_ui) var, 10 yıldız, UI framework.
  - pub.dev aramasında braintree gürültüsü var. npm `braid` boş.
- **strand** (orta):
  - AWS Strands Agents ekosistemi GitHub'da baskın: [strands-labs/strands-decider](https://github.com/strands-labs/strands-decider) 1.319 yıldız ve birçok aws-samples reposu.
  - npm `strand` 0.0.1, haftada 2 indirme.
- **rill** (yüksek):
  - [rilldata/rill](https://github.com/rilldata/rill) 3.019 yıldız, [destel/rill](https://github.com/destel/rill) 1.896 yıldız (Go eşzamanlılık kütüphanesi), [rill-js/rill](https://github.com/rill-js/rill) 616 yıldız. npm `rill` 7.0.4.
  - En kritik nokta: [celados/rill](https://github.com/celados/rill) "Reactive foundation for Dart and Flutter: signals, async queries, commands and Flutter bindings". 0 yıldız ama 2026-11-28'de aktif olarak güncellenmiş. pub.dev'e yayınlanırsa doğrudan çakışır.
- **fluxion** (yüksek):
  - [FluxionNetwork/fluxion](https://github.com/FluxionNetwork/fluxion) 6.051 yıldız, bir WiFi saldırı aracı.
  - pub.dev'de [`flutter_fluxion`](https://pub.dev/packages/flutter_fluxion): "Reactive, efficient, and super lightweight state management library", 12 beğeni. Aynı kategoride neredeyse aynı isim.
- **axis** (yüksek):
  - Flutter'ın kendi `Axis` enum'ı yüzünden import ve API karışıklığı kaçınılmaz.
  - Apache Axis ([axis.apache.org](https://axis.apache.org/)), npm `axis` (haftada 2.393 indirme), pub.dev'de `axis_layout` (30 günde 1.650 indirme).
  - GitHub'da `axis in:name` 18.285 repo.
- **pivot** (orta-yüksek):
  - Pivot-table ekosistemi var: [nicolaskruchten/pivottable](https://github.com/nicolaskruchten/pivottable) 4.433 yıldız, pub.dev'de `pivot_table`.
  - Kelime jenerik. GitHub'da `pivot in:name` 14.495 repo.

### Yeni aday önerileri

Hepsinde `x` ve `x_lint` pub.dev'de 404 döndü. Aşağıdaki isimler de kontrol edildi ve **dolu** çıktı: nova, lyra, astra, zenith, pulsar, quasar, nebula, orbit, comet, lumen, halo, tide, ripple, vortex, sirius, altair, mira, aurora, orion, atlas, helix, flare, ember, zephyr, astro.

1. **eddy** ("girdap"; akış ve state akışı metaforu; Türkçe "edi", İngilizce "EH-dee")
   - npm `eddy` haftada 28 indirme. GitHub'da göze çarpanlar google/eddystone (alakasız beacon) ve donanım projeleri (bigtreetech Eddy).
   - Dart'ta 15 repo var, en büyüğü 3 yıldız. pub.dev aramasında `eddyter_flutter` ve `feddy_flutter` çıkıyor.
   - "eddy flutter" araması aerodinamik makaleleri getiriyor ama rakip yazılım yok.
   - Risk: **düşük.**
2. **orbis** ("dünya" ya da "yörünge"; kozmik, iki dilde de aynı okunuyor)
   - GitHub'da OpenOrbis PS4 toolchain (742 yıldız) ve orbis-go (587 yıldız) var. npm `orbis` 0.2.7, haftada 21 indirme.
   - Dart'ta 12 repo, en büyüğü 1 yıldız. "orbis flutter" araması dağınık sonuçlar veriyor.
   - Risk: **düşük.**
3. **spica** (Başak takımyıldızındaki parlak yıldız; okunuşu "spika")
   - [spica-engine/spica](https://github.com/spica-engine/spica) 102 yıldız, bir BaaS. Ayrıca spica_weather_flutter uygulaması (64 yıldız) var. npm haftada 241 indirme.
   - pub.dev aramasındaki gürültü "picker" eşleşmelerinden geliyor.
   - Risk: **düşük.**
4. **rigel** (Orion'daki yıldız)
   - Yazılım çakışması zayıf: RigelEngine 1.023 yıldız, oyun. npm haftada 7 indirme.
   - Ancak İngilizce okunuşu "RAY-jel", Türkçe "rigel". Okunuş tutarsız ve "rigel flutter" aramasında kişi adları çıkıyor.
   - Risk: düşük.
5. **cygnus** (Kuğu takımyıldızı)
   - Çakışma zayıf: fiware-cygnus 70 yıldız, Dart'ta `cygnus_core` WebView kiti var.
   - Türkçe okunuşu zor ("signus" mu, "sıgnus" mu belli değil).
   - Risk: düşük, ama telaffuz açısından zayıf.

Değerlendirilip **önerilmeyen** isimler:
- **vela**: KubeVela 7,9k yıldız, Target Vela CI. docs.vela.run'da "Connect with Flutter & Dart" sayfası var.
- **lumo**: Proton'un **Lumo** AI asistanı.
- **gyre**: okunuşu belirsiz; Gyre.ai var.

## Öneri

`vega` **teknik olarak boş, ama marka ve keşfedilebilirlik açısından yüksek riskli.**
- Geliştiriciler büyük olasılıkla Vega/Vega-Lite (haftada milyonlarca npm indirmesi) ile karıştırır.
- Amazon'un React Native tabanlı **Vega OS**'u aynı geliştirici kitlesine hitap ediyor ve "state" aramalarında görünüyor.
- pub.dev'de zaten iki `vega_*` paketi var.
- Marka durumu DOĞRULANAMADI.

Bu yüzden ismi değiştirmeyi öneririm. Sıralama: **eddy**, sonra **orbis**, sonra **spica**.
- Üçünde de pub.dev'de `x` ve `x_lint` boş, yazılım markası çakışması zayıf, Dart/Flutter ekosisteminde gürültü yok.
- Karar vermeden önce seçilen isim için Bölüm 3'teki dört manuel marka aramasını yapın.
- pub.dev'de ismi hemen ayırtmak için (verified publisher ile) `0.0.1` placeholder yayını düşünülebilir.

Yine de `vega`'da kalınırsa:
- Paket açıklaması ve README başlığı "Vega for Flutter: state management" gibi ayırt edici olsun.
- Logo ve renkler Vega-Lite'tan belirgin şekilde farklı olsun.
- Marka araması mutlaka yapılsın.
