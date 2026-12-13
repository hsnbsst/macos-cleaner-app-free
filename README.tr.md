# Yer Aç

macOS 14 ve sonrası için, Türkçe ve İngilizce kullanılabilen menü çubuğu disk temizleyicisi.

## 1.7 yenilikleri

- [Disk haritası, klasör büyümesi karşılaştırması ve yinelenen dosya inceleme](ANALYSIS.md). Yalnız seçilen kopyalar Çöp’e taşınır; en az bir kopya korunur.
- Hariç tutulan klasörler, isteğe bağlı temizlik hatırlatıcıları ve adlandırılmış fan profilleri.
- [İsteğe bağlı uygulama ağ filtresi](NETWORK.md): Yalnız izle, Sessiz mod ve Sor modu; uygulama ve hedef kuralları, geçici izinler, gelen kurallar, isteğe bağlı engelleme listeleri, Wi-Fi ağına göre geçen profiller, gözden geçirme kuyruğu ve ülke görünümü. Yalnız bağlantı bilgisi bu Mac’te tutulur; paket içeriği incelenmez. macOS uzantı/filtre onayı gerekir. Kimlik kontrolü gecikirse bağlantı açık bırakılır; uzantı yanıt vermezse Yer Aç kendi filtresini kapatır. [Ağ merkezi](NETWORK-UI.md) arama, gruplama, filtre kapalıyken de çalışan canlı hız grafiği ve ayrılabilir kontrol paneli içerir.

## Yeni özellikler

Ayarlar bölümünden **Sistem / Türkçe / English** dili seçilebilir. İsteğe bağlı **girişte otomatik açılma** ayarı macOS’un Giriş Öğeleri hizmetini kullanır. Uygulamayı önce Applications veya kullanıcı Applications klasörüne taşı. macOS onay istiyorsa ayarlardaki düğmeyle Giriş Öğeleri’ni aç. Bu seçenek dosya temizliğini otomatik çalıştırmaz.

**Hakkında** bölümünde sürüm, [kustasoft.com](https://kustasoft.com), [info@kustasoft.com](mailto:info@kustasoft.com) ve kaynak kod bağlantıları bulunur.

## Küçük renkli menü çubuğu (1.6)

Üst çubukta boş alan, CPU sıcaklığı ve en yüksek fan RPM’si küçük renkli sütunlarda görünür. Üzerine gelince fanların ayrı RPM değerleri gösterilir. Düşük disk alanı kırmızı; CPU sıcaklığı yeşil/turuncu/kırmızıdır. Ayarlardan yalnız disk göstergesine dönülebilir. Açıkken CPU sensörleri ve fan RPM’si panel kapalıyken de 3 saniyede bir okunur; süreç listesi veya tüm sensör keşfi yapılmaz. Eski/okunamayan ölçüm çizgiyle gösterilir.

## Fanlar ve sıcaklıklar (1.6)

**İzle → Fanlar ve sıcaklıklar** bölümünde sol/sağ fan RPM’si, hız çubukları, fabrika alt/üst sınırları, GPU adları ve okunabilen CPU, GPU, pil, kasa, hava akışı/soğutma ve bellek sıcaklıkları görünür. Ek sıcaklık sensörleri anahtar adlarıyla listelenir. Sensörler modele göre değişir; okunamayan ölçümler N/A gösterilir. Veriler yerel olarak, İzle açıkken üç saniyede bir okunur.

Uyumlu Intel Mac’lerde **Sistem / Manuel / Maksimum / Otomatik Maksimum** kontrolü isteğe bağlıdır. Önce imzalı uygulamayı Applications klasörüne kur, **Fan kontrolünü etkinleştir…** düğmesini kullan ve gerekiyorsa macOS Giriş Öğeleri ve Uzantılar bölümünde yardımcıyı onayla. Kurulum/güncelleme bu izni kendiliğinden açmaz. Otomatik Maksimum CPU 80 °C’de maksimuma geçer; 70 °C ve altında 30 saniye sonra sistem yönetimine döner. Mod kaydedilmez; bağlantı kaybı, uyku ve süresi dolan kalp atışı sistem moduna dönüş ister. Manuel modda fan başına kaydırıcı ve sayısal RPM alanı vardır; Uygula düğmesine basılmadan komut gönderilmez. Hedefler yalnız fabrika sınırlarında kabul edilir. CPU/GPU 90 °C veya macOS ciddi ısınma durumu manuel hedefi maksimuma yükseltebilir; CPU sensörü kaybolursa sistem yönetimine dönülür. Maksimum mod ses ve güç tüketimini artırabilir.

**Apple Silicon fan kontrolü bu sürümde kapalıdır; erişilebilen RPM ve sıcaklıklar okunabilir.** Sensör etiketleri fiziksel konum/çekirdek sayısı veya arıza garantisi değildir. 1.5’te yalnız okumalar doğrulanmıştı; 1.6 canlı test durumu [sürüm doğrulama notundadır](VERIFICATION-1.6.md). Yazma ve güvenlik senaryoları sahte donanımla da test edildi. Teknik ayrıntılar, izinler ve kurtarma sınırları: [FANS.md](FANS.md).

## Çalıştırma

`Dist/Yer Aç.app` dosyasını aç. Uygulamalar klasörüne taşıyabilirsin. Menü çubuğunda boş disk alanı görünür. Panelde **Tara → öğeleri seç → Seçilenleri temizle** yolunu kullan. Silme öncesinde son bir özet ve onay gösterilir. Kendi kendine temizlik yapmaz.

Disk alanı 3 saniyede bir okunur. Varsayılan uyarı eşiği %15 veya 20 GB boş alandır; eşik aşılınca menü çubuğu ve panel kırmızı uyarı verir. Ayarlardan değiştirilebilir. Bu gösterge disk depolamasıdır; RAM değildir.

## Tarama korumaları (1.3.1)

Temizlik taraması önce metadata okur. Dosya sistemi çağrıları arasında toplam 45 saniye / 100.000 öğe; her temizlenecek ağaç için 20 saniye / 50.000 öğe sınırı vardır. Doğrudan klasör çocukları ve korunan yollar 4.096 ile sınırlıdır. Tam doğrulanamayan klasör temizliğe sunulmaz. Tekil macOS dosya/izin istekleri daha uzun sürebilir. Durdur arayüzü serbest bırakır ve sonradan gelen sonucu kullanmaz; bekleyen iş varken ikinci tarama başlatılmaz.

Boş alan 5 GB’ın altına iner, başlangıca göre 256 MB’tan fazla azalır veya uygulamanın yerleşik belleği (RSS) 512 MiB’ı / başlangıca göre 256 MiB artışı aşarsa tarama durur. Kontroller dolaşım sırasında ve 0,5 saniyelik arayüz gözcüsüyle yapılır. Bunlar koruma eşikleridir; diskte alan ayırmaz veya azalmanın uygulamadan kaynaklandığını kanıtlamaz. Başka uygulamalar da alan kullanabilir; macOS düzeyinde kesin disk/bellek kotası değildir.

Geçici Cocoa nesneleri her döngüde bırakılır. Proje tanım dosyaları okunmadan önce boyut kontrolünden geçer; komut çıktıları sınırlanır. Bilinen bulut yolları ve içeriği yerelde olmayan placeholder öğeler atlanır. Tarama `xcrun` veya CoreSimulator başlatmaz, mevcut yerel simülatör kayıtlarını okur. Yalnız kapalı olarak kaydedilen cihazlar listelenebilir; kullanılamayan simülatör keşfi taramada yapılmaz. Canlı durum kontrolü yalnız açık temizleme onayından sonra yapılır.

**Ayarlar → Son tarama raporunu kopyala** ile başlangıç/son boş alan, uygulama RSS belleği, genel takas kullanımı, tepe RSS, öğe sayısı, süre ve durma nedeni kopyalanabilir. `~/Library/Application Support/YerAc/scan-diagnostics.json` küçük ve tek bir yerel kayıttır; her taramada üzerine yazılır. Dosya adı/içeriği saklanmaz, internete gönderilmez. Genel takas veya boş alan farkı tek başına nedeni kanıtlamaz. Disk büyümesi yaşandıysa yeniden taramadan önce 1.3.0’ı kapatıp güncelle; yeni sürüm mevcut takas dosyalarını otomatik silmez veya önceden tüketilen alanı geri kazanmaz.

## Uygulama içinden güncelleme (1.4)

**Ayarlar veya Hakkında → Güncellemeleri kontrol et** Sparkle güncelleme penceresini açar. Günlük otomatik kontrol ve otomatik indirme/kurulum seçenekleri **başlangıçta kapalıdır**. Kurulum seçeneği için otomatik kontrol açık olmalıdır. Açarsan güncelleme uygun olduğunda veya uygulamadan çıkarken kurulabilir; manuel kullanımda Sparkle kurulum/yeniden açma seçimini sunar. Tarama, temizlik ve bekleyen okuma işleri varken kontrol başlatılmaz; yeniden açma bu işlerin bitmesini bekler. Etkin güncelleme oturumu sırasında yeni temizleme işi başlamaz.

GitHub sürüm akışı HTTPS üzerinden okunur. Hem akış hem ZIP Ed25519 imzasıyla doğrulanır; arşiv açılmadan önce imzası kontrol edilir. Doğrulanamayan/indirilemeyen güncelleme mevcut uygulamanın yerine kurulmaz. Sistem profili gönderimi kapalıdır. GitHub, kontrol/indirme sırasında IP ve uygulama/sürüm başlıkları gibi normal bağlantı bilgilerini görebilir; dosyaların ve temizlik raporların gönderilmez.

**1.3.1 ve öncesinde güncelleyiciyi edinmek için bir kez DMG ile manuel kurulum gerekir.** Yeni sürümde imzalı `appcast.xml` ve ona uyan arşiv bulunmalıdır; yalnız GitHub’da sürüm kaydı açmak yeterli değildir. [Yayın talimatları](UPDATES.md). Bu mekanizma site/GitHub dağıtımına aittir. İlerideki Mac App Store sürümünde Sparkle çıkarılıp mağaza güncellemesi kullanılmalıdır.

## İzle ve Çöp Kutusu

**İzle** sekmesi; CPU kullanımı, RAM, kullanılabilir/kablolu/sıkıştırılmış bellek, takas alanı, macOS bellek baskısı, pil ve güç durumu, ağ trafiği, çalışma süresi, ısı durumu ve en çok yerleşik bellek kullanan süreçleri gösterir. Yalnız İzle paneli açıkken 3 saniyede bir örneklenir; grafikler en fazla 40 örneği bellekte tutar. Etkinlik Monitörü’ne geçiş düğmesi vardır; uygulamalar zorla kapatılmaz ve RAM zorla boşaltılmaz.

Pil sağlık durumu ve pil sıcaklığı yalnız macOS güç kaynağı API’si bildirirse görünür. Eksik veriler “Bilgi yok” olarak gösterilir. Isı durumu CPU sıcaklığı veya disk sağlık yüzdesi değildir. Ağ göstergeleri etkin `en*` arayüzlerinin trafik farklarıdır; internet hız testi değildir. RSS süreç belleği paylaşılan sayfalar içerdiğinden toplam RAM ile birebir toplanmaz.

**Çöp** sekmesi yalnız mevcut kullanıcının Mac’teki `~/.Trash` klasörünü inceler; harici disk çöpleri dahil değildir. Öğeler kendiliğinden seçilmez. Silmeden önce seçim, kalıcı silme kabulü ve son onay gerekir. Bu öğeler belgeler/fotoğraflar içerebilir; seçtiğin çöp öğeleri için önbelleklerdeki kaynak dosya koruması uygulanmaz.

Yeni manifest ve dosya kimlikleri doğrulanır. Değişmiş öğeler, bağlantı kökleri, başka dosya sistemleri ve okunamayan içerik reddedilir. Sembolik bağlantıların hedefleri takip edilmez. Sonradan gelen ve seçilmemiş öğeler korunur. Çöp için yönetici yardımcısı kullanılmaz. macOS izin vermiyorsa uygulama durumu bildirir; gerekirse Tam Disk Erişimi’ni kendin etkinleştirip uygulamayı yeniden açabilirsin. Silme kalıcıdır; gerçek çöp üzerinde otomatik silme testi yapılmaz.

## İncele: dosyalar, günlükler ve uygulamalar

Yeni **İncele** sekmesinde hiçbir öğe otomatik seçilmez. Seçilen öğeler son onaydan sonra macOS Çöp Kutusu’na taşınır. **Taşımak tek başına disk alanı açmaz; Çöp Kutusu ayrıca boşaltılmalıdır.** Geçmişte bu işlem “Çöpte” olarak gösterilir; açılmış alan gibi sayılmaz.

- **Dosyalar:** İlk taramada macOS klasör seçimi gerekir; İndirilenler önerilir. Alt klasörler isteğe bağlıdır. Kullanıcı klasöründe başka bir yerel klasör seçilebilir. 14+ gündür değişmemiş DMG/PKG kurulumları, 100+ MB dosyalar ve 180+ gündür değişmemiş dosyalar listelenir. Yaş ve boyut gereksizlik kanıtı değildir; ad, yol araması ve Finder’da göster ile inceleyebilirsin.
- **Günlükler:** Yalnız kullanıcı `Library/Logs` içindeki 30+ gündür değişmemiş `.log`, `.crash`, `.ips` dosyaları. Kullanımdaki veya doğrulanamayan dosyalar taşınmaz.
- **Uygulamalar:** `/Applications` ve `~/Applications` içindeki doğrulanan yerel üçüncü taraf uygulama paketleri. Apple uygulamaları, Yer Aç, bağlantı/betik başlatıcıları ve çalışan uygulamalar/yardımcıları korunur. Paket dışındaki ayarlar, lisanslar, konteynerler ve uygulama verileri kalır; otomatik kalıntı temizliği yapılmaz.

Projeler/Git depoları, SDK işaretçileri, bilinen anahtar/veritabanı/yapılandırma biçimleri, gizli öğeler, dosya taramasındaki paketler, saptanan iCloud öğeleri ve yaygın Dropbox/OneDrive/Google Drive yolları kapsam dışıdır. Dosya kimliği/değişiklik kontrolleri ve uygulama ağacının metadata özeti taşıma öncesinde tekrarlanır. Sembolik bağlantılar izlenmez; dosya/günlük taramasında 20 saniyelik dolaşım bütçesi ve öğe/derinlik sınırları vardır. Tekil macOS erişim istekleri daha uzun sürebilir. Durdur, salt okunur İncele arayüzünü hemen serbest bırakır; bekleyen işin sonradan gelen sonucu kullanılmaz ve ikinci bekleyen iş başlatılmaz. Gerekirse macOS izin isteğini yanıtla veya uygulamayı yeniden aç. İncele için yönetici yardımcısı ve kalıcı silmeye geri dönüş yoktur.

Tarayıcı profilleri, e-posta ekleri, telefon yedekleri, belge sürümleri, kullanıcı hesapları, uygulamaların dil kaynakları ve çalıştırılabilir mimarileri otomatik temizliğe eklenmemiştir. İki sabit Clang modül önbelleği konumu ise derleyiciler kapalıyken temizlenebilir.

## Kapsam

- npm indirme, Gradle derleme, Unity, Arduino staging, Android geçici kurulum ve seçilmiş uygulama önbellekleri.
- Eklenen proje klasörlerinde tanınan Flutter ve Next.js derleme çıktıları. Varsayılan proje klasörü Masaüstü'dür.
- Gelişmiş seçeneklerde Xcode cihaz destek dosyaları, en az 30 gündür değişmeyen eski MySQL `.err` günlükleri ve kapalı emülatörlerin test verileri.

## Koruma

- Kapsam sabit izin listesiyle sınırlıdır; sistem, uygulamalar ve kurulu SDK/araçlar için genel silme özelliği yoktur. Kişisel dosyalar İncele’de açıkça seçilip Çöp Kutusu’na taşınabilir; kalıcı silme ayrı Çöp Kutusu akışında onaylanır. Önbellek temizliği belgeleri, fotoğrafları ve gerçek veritabanlarını hedeflemez.
- Kaynak projeler, Git'te takip edilen dosyalar, `.env`, anahtarlar, veritabanı dosyaları, yayın IPA/APK/AAB çıktıları, `.xcarchive` ve `.dSYM` arşivleri korunur. Önbelleklerin içine konmuş Git depoları da korunur.
- Sembolik bağlantı kökleri ve değişmiş dosya kimlikleri reddedilir. İç sembolik bağlantılar izlenmez.
- Silmeden önce kapsam, dosya kimliği, korunan dosyalar ve çalışan araçlar tekrar kontrol edilir. Kullanımdaki dosyalar atlanır.
- Gelişmiş öğeler önerilen seçime dahil edilmez. Emülatör temizliği uygulama girişleri ve test kayıtlarını geri alınamaz biçimde siler.
- MySQL çalışırken günlük temizliği yapılmaz. Sunucuyu uygulama kendiliğinden durdurmaz.
- Yönetici doğrulaması isteğe bağlıdır. Yalnız doğrulanan sabit önbellek kapsamlarına veya eski `.err` dosyalarına uygulanabilir. Parola macOS penceresine girilir; uygulama parolayı almaz/kaydetmez.
- Tarayıcı geçmişi, çerezler, oturumlar, Playwright/Rust araç kurulumları ve indirilen Gradle modülleri temizlenmez. Boş dosyalar yalnız izin verilen geçici kapsamlar içinde temizlenir.

Silinen dosyalar Çöp Kutusu'na taşınmaz; bu yüzden yalnız yeniden oluşturulabilir dosyalar ve açıkça seçilen test verileri hedeflenir. Yer kazanımı disk boş alanı farkından ölçülür; APFS paylaşılan blokları ve çalışan uygulamalar nedeniyle tarama tahminiyle farklı olabilir. Sonuçlar `~/Library/Application Support/YerAc/history.json` içinde yerel saklanır. Hesap, analitik veya arka planda otomatik silme yoktur. İsteğe bağlı güncelleme kontrolü/indirme GitHub’a bağlanır.

## Derleme ve doğrulama

Xcode / Swift 5.9+ gereklidir. Sparkle 2.10.1 paket bağımlılığı sabitlenmiştir.

```sh
swift test --disable-sandbox --cache-path .swiftpm/cache
bash scripts/build.sh
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --disk-status
```

`bash scripts/build.sh --universal` Intel ve Apple Silicon içeren uygulamayı üretir. Ardından `bash scripts/create-dmg.sh` ile DMG ve SHA256 özetleri hazırlanır. Varsayılan derleme yalnız mevcut işlemci mimarisini kullanır. 1.4.1 ve sonrası resmi dağıtımlar Developer ID imzalı ve Apple notarizasyonludur; uygulama ve DMG’ye noter biletleri eklenir. Önceki dağıtımlar ad-hoc imzalıdır. Yerel kaynak derlemesi, ayrıca imzalama ayarlanmadıysa ad-hoc imzalı kalır. Fastlane hazırlama akışı için [SIGNING.md](SIGNING.md) dosyasına bak. `Dist/YerAc-macOS.zip` uygulamanın arşividir. Testler yalnız geçici test klasörlerini temizler; gerçek kullanıcı dosyalarında otomatik temizlik testi yapılmaz.

## Tanıtım sayfası

Kendi sitende barındırabileceğin bağımsız sayfa `landing/index.html` içindedir. Kurulum için [YUKLEME.md](landing/YUKLEME.md) dosyasına bak. GitHub Pages gerekmez.

## Lisans

Yer Aç, [MIT Lisansı](LICENSE) ile dağıtılır. Telif hakkı © 2026 KustaSoft.

Telif hakkı ve lisans bildirimleri korunmak koşuluyla yazılım kullanılabilir, değiştirilebilir ve ticari amaçla da yeniden dağıtılabilir. Yazılım garanti verilmeden sunulur; koşullar ve sorumluluk sınırlamaları için lisansın tam metnine bakın.
