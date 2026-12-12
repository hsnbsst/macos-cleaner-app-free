# Yer Aç 1.6.0 (9) — Doğrulama kaydı

Tarih: 12 Aralık 2026. macOS 14+ universal dağıtım; canlı kontrol Intel ve iki fanlı geliştirme Mac’inde yapıldı.

## Tamamlanan kontroller

- 80 Swift testi, 0 hata. Fabrika alt/üst RPM sınırları; eksik/tekrarlı fan kimlikleri; NaN/sonsuz hedefler; moddan sonra hedef yazımı; gecikmeli mod okuması; kısmi hata ve geri dönüş; sensör kaybı; manuel/otomatik ısı koruması; süresi dolan kalp atışı; eski yardımcı yanıtı; hafif menü örneklemesi kapsamı.
- 4 Python dağıtım testi geçti. Çeviri anahtarları kontrol edildi.
- Canlı Maksimum denemesinde iki fanın manuel denetim durumu ve yaklaşık 6000 RPM değerleri doğrulandı. Yazılan hedefin doğrulanması, anlık gerçek RPM’ye eşit olma şartından ayrıdır.
- Manuel hedefler sol **5500**, sağ **5600 RPM** olarak ayrı ayrı uygulandı. Ölçümler hedeflere yaklaşarak yaklaşık 5535 / 5601 RPM düzeyinde görüldü. Sistem moduna geçiş iki fan için de doğrulandı.
- Salt okunur SMC kontrolünde test sonunda `F0Md=0`, `F1Md=0` görüldü. Kalıcı hız tercihi bırakılmadı.
- Bu deneme, önceden kullanıcı tarafından etkinleştirilmiş aynı imzalı yardımcıyla yapıldı; yeni bir güvenlik izni komut satırından verilmedi.
- 1.5 yardımcı yanıtının yeni istemcide çözümlenip uyumsuz olarak algılandığı birim testinde doğrulandı. Mevcut kurulumun güncellenmesinde yeni yardımcı otomatik başlatılabildi; ayrıca yeniden onay akışını her macOS sürümünde sınama yapılmadı.
- Son arayüzde sayısal 5500 / 5600 girişlerinin kaydırıcılarla aynı taslağı gösterdiği ve Uygula sonrasında yaklaşık 5495 / 5602 RPM okunduğu doğrulandı. Test sonunda yeniden Sistem seçildi.
- Gerçek kullanıcı dosyalarında silme veya Çöp Kutusu boşaltma testi yapılmadı.

## Düzeltilen nedenler

Intel/T2’de otomatik mod RPM hedefini yönetir. Bu nedenle doğrulanmış önceki hedef fabrika sınırındayken önce manuel moda geçilir, sonra istenen hedef yazılır. Başarısızlıkta yalnız bu yardımcının üstlendiği fanlar sisteme bırakılır.

Canlı geçiş kaydında sağ fanın modunun eski 100 ms penceresinden sonra görünür olduğu gözlendi. Mod/hedef geri okuma penceresi **en fazla bir saniyeye** çıkarıldı; istemci yanıt süresi sekiz saniyedir. SMC paket boyutu, firmware sonucu ve hedef/mode geri okuması kontrolleri korunur. Hata durumunda ilgili anahtar ve varsa yazma hata kodu, geri dönüş hatasının arkasında kaybolmaz.

## Sınırlar

- Canlı sonuçlar bu Intel Mac içindir; diğer modellerin fiziksel denemesi yapılmadı.
- Apple Silicon’da fan yazma kontrolü kapalıdır; erişilebilen sensör okumaları desteklenir.
- CPU/GPU 90 °C ve OS ciddi/ kritik ısı durumu korumaları sahte donanım/saatlerle sınandı; Mac kasten aşırı ısıtılmadı.
- Çökme/uyku/bağlantı kaybı için yazılım gözcüleri vardır; işletim sistemi veya firmware kilitlenmesine karşı donanım garantisi verilmez.
- Menü çubuğu özeti yalnız CPU sensörleri ve fan RPM’sini okur; tüm sensör keşfini ve süreç listesini arka planda çalıştırmaz. Okumalar en fazla 12 saniye güncel sayılır.

İmzalı dağıtım, noter biletleri, Gatekeeper, SHA256 ve Sparkle doğrulama sonuçları release hazırlanırken ayrıca kontrol edilir. Dosya özetleri release’in `SHA256SUMS.txt` dosyasındadır.
