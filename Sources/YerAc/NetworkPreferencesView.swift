import SwiftUI
import AppKit
import UniformTypeIdentifiers
import YerAcCore

struct NetworkPreferencesView:View {
    @ObservedObject var controller:NetworkController
    @ObservedObject var geo:NetworkGeoController
    @State private var confirmClear=false
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:24){
        section(L("Bağlantı filtresi"),symbol:"checkmark.shield"){
            HStack{VStack(alignment:.leading,spacing:5){Text(controller.enabled ? L("Filtre açık"):L("Filtre kapalı")).font(.headline);Text(controller.connected ? L("Ağ uzantısı bağlı"):L("Ağ uzantısı bağlantısı yok")).font(.caption).foregroundStyle(.secondary)};Spacer();if controller.enabled || controller.working{Button(L("Filtreyi kapat")){controller.setEnabled(false)}}else{Button(L("Etkinleştir…")){controller.activate()}}}
            Text(controller.status).font(.caption).foregroundStyle(.secondary)
            if let failure=controller.lastFailure{Label(failure,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning).textSelection(.enabled)}
            Text(L("Filtre etkinleştirmek macOS onayı gerektirir. Kapat düğmesi işlem sürerken de kullanılabilir. Uzantı yanıt vermezse filtre otomatik kapatılır.")).font(.callout).foregroundStyle(.secondary)
        }
        section(L("İşlem modu"),symbol:"switch.2"){
            Picker(L("İşlem modu"),selection:Binding(get:{controller.mode},set:{controller.setMode($0)})){Text(L("Yalnız izle")).tag(NetworkMode.monitor);Text(L("Sessiz mod")).tag(NetworkMode.silent);Text(L("Sor")).tag(NetworkMode.ask)}.pickerStyle(.segmented).disabled(!controller.connected || controller.working)
            Text(L("Yalnız izle tüm bağlantılara izin verir. Sessiz modda kuralların uygulanır, kuralı olmayan bağlantılara izin verilir ve Gözden geçir listesine eklenir. Sor modunda kuralı olmayan yeni bağlantı için uyarı gösterilir; 20 saniye içinde yanıt verilmezse veya Yer Aç kapalıysa bağlantıya izin verilir.")).font(.callout).foregroundStyle(.secondary)
        }
        section(L("Bağlantı koruması"),symbol:"bolt.shield"){
            Label(L("Kimlik kontrolünde 250 ms zaman aşımı."),systemImage:"timer")
            Label(L("Geciken veya doğrulanamayan bağlantılar açık bırakılır."),systemImage:"checkmark.circle")
            Label(L("Sistem servisleri ve yerel döngü bağlantıları korunur."),systemImage:"lock.shield")
            Text(L("Bu davranış bağlantı sürekliliğini önceler; her işlemi kapsayan mutlak bir ağ engeli değildir.")).font(.caption).foregroundStyle(.secondary)
        }
        section(L("Kurallar"),symbol:"square.and.arrow.up.on.square"){
            HStack{Button(L("Kuralları dışa aktar…")){exportRules()}.disabled(controller.rules.isEmpty);Button(L("Kuralları içe aktar…")){importRules()}.disabled(!controller.enabled || !controller.connected || controller.working)}
            Text(L("Yalnız kalıcı kurallar aktarılır. İçe aktarılan kurallar doğrulanır; aynı kurallar ve geçersiz satırlar atlanır.")).font(.caption).foregroundStyle(.secondary)
        }
        section(L("Ülke bilgisi"),symbol:"globe.europe.africa"){
            HStack(spacing:12){
                VStack(alignment:.leading,spacing:5){Text(geo.database.map{L("Konum verisi yüklü · %ld aralık",$0.count)} ?? L("Konum verisi yüklü değil.")).font(.headline);if let built=geo.database?.built{Text(built,style:.date).font(.caption).foregroundStyle(.secondary)}}
                Spacer()
                if geo.busy{ProgressView().controlSize(.small)}
                Button(geo.database == nil ? L("Konum verisini indir"):L("Güncelle")){Task{await geo.download()}}.disabled(geo.busy)
                if geo.database != nil{Button(L("Sil"),role:.destructive){geo.delete()}.disabled(geo.busy)}
            }
            Toggle(L("Ayda bir otomatik güncelle"),isOn:$geo.autoUpdate)
            Text(L("İndirme yalnız bu düğmeyle veya otomatik güncelleme açıkken yapılır; IP adresleri yalnız bu Mac'te ülkeye çevrilir.")).font(.caption).foregroundStyle(.secondary)
            if let notice=geo.notice{Label(notice,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning)}
            HStack(spacing:4){Link("IP Geolocation by DB-IP",destination:URL(string:"https://db-ip.com")!);Text("· CC BY 4.0")}.font(.caption).foregroundStyle(.secondary)
        }
        section(L("Gizlilik ve saklama"),symbol:"internaldrive"){
            Text(L("Giden bağlantılar izlenir ve kurallara tabidir. Gelen bağlantılar kaydedilir; yalnız açıkça oluşturduğun gelen kuralları uygulanır. Uyarılar ve engelleme listeleri yalnız giden bağlantılar içindir.")).font(.callout).foregroundStyle(.secondary)
            Text(L("Paket içerikleri, parolalar ve TLS içeriği okunmaz. Uygulama adı, hedef, port ve sayaçlar yalnız bu Mac’te saklanır. Geçmiş en fazla 24 saat / 2000 bağlantı ile sınırlıdır.")).font(.callout).foregroundStyle(.secondary)
            Text(L("Canlı hız grafiği ağ arabirimi sayaçlarını kullanır. Uygulama sayaçları macOS’un raporladığı bağlantılarla sınırlıdır; hedef adları her zaman bulunamayabilir.")).font(.caption).foregroundStyle(.secondary)
            Text(L("Uzun süreli trafik özeti uygulama başına günlük toplam olarak en fazla 400 gün saklanır.")).font(.caption).foregroundStyle(.secondary)
            Button(L("Trafik özetini sil…"),role:.destructive){confirmClear=true}.alert(L("Trafik özeti silinsin mi?"),isPresented:$confirmClear){Button(L("Sil"),role:.destructive){controller.clearLedger()};Button(L("Vazgeç"),role:.cancel){}}
        }
    }.frame(maxWidth:720,alignment:.leading).padding(32).frame(maxWidth:.infinity)}}
    private func section<Content:View>(_ title:String,symbol:String,@ViewBuilder content:()->Content)->some View{VStack(alignment:.leading,spacing:16){Label(title,systemImage:symbol).font(.system(size:17,weight:.semibold));content()}.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:NetworkTheme.radius))}
    private func exportRules(){
        guard let data=controller.exportRules() else{controller.status=L("Kurallar dışa aktarılamadı.");return}
        let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue="YerAc-ag-kurallari.json"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do{try data.write(to:url,options:.atomic)}catch{controller.status=L("Kurallar dışa aktarılamadı.")}
    }
    private func importRules(){
        let panel=NSOpenPanel();panel.allowedContentTypes=[.json];panel.allowsMultipleSelection=false;panel.canChooseDirectories=false
        guard panel.runModal() == .OK,let url=panel.url else{return}
        guard let size=(try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,size<=1_000_000,let data=try? Data(contentsOf:url) else{controller.status=L("Kural dosyası okunamadı veya geçersiz.");return}
        controller.importRules(data)
    }
}
