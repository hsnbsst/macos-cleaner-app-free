import SwiftUI
import YerAcCore

struct NetworkPreferencesView:View {
    @ObservedObject var controller:NetworkController
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:24){
        section(L("Bağlantı filtresi"),symbol:"checkmark.shield"){
            HStack{VStack(alignment:.leading,spacing:5){Text(controller.enabled ? L("Filtre açık"):L("Filtre kapalı")).font(.headline);Text(controller.connected ? L("Ağ uzantısı bağlı"):L("Ağ uzantısı bağlantısı yok")).font(.caption).foregroundStyle(.secondary)};Spacer();if controller.enabled || controller.working{Button(L("Filtreyi kapat")){controller.setEnabled(false)}}else{Button(L("Etkinleştir…")){controller.activate()}}}
            Text(controller.status).font(.caption).foregroundStyle(.secondary)
            if let failure=controller.lastFailure{Label(failure,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning).textSelection(.enabled)}
            Text(L("Filtre etkinleştirmek macOS onayı gerektirir. Kapat düğmesi işlem sürerken de kullanılabilir. Uzantı yanıt vermezse filtre otomatik kapatılır.")).font(.callout).foregroundStyle(.secondary)
        }
        section(L("İşlem modu"),symbol:"switch.2"){
            Picker(L("İşlem modu"),selection:Binding(get:{controller.paused},set:{controller.pause($0)})){Text(L("Yalnız izle")).tag(true);Text(L("Kuralları uygula")).tag(false)}.pickerStyle(.segmented).disabled(!controller.connected || controller.working)
            Text(L("Yalnız izle tüm bağlantılara izin verir. Kural modunda yalnız oluşturduğun engeller uygulanır; yeni uygulamalar kendiliğinden engellenmez.")).font(.callout).foregroundStyle(.secondary)
        }
        section(L("Bağlantı koruması"),symbol:"bolt.shield"){
            Label(L("Kimlik kontrolünde 250 ms zaman aşımı."),systemImage:"timer")
            Label(L("Geciken veya doğrulanamayan bağlantılar açık bırakılır."),systemImage:"checkmark.circle")
            Label(L("Sistem servisleri ve yerel döngü bağlantıları korunur."),systemImage:"lock.shield")
            Text(L("Bu davranış bağlantı sürekliliğini önceler; her işlemi kapsayan mutlak bir ağ engeli değildir.")).font(.caption).foregroundStyle(.secondary)
        }
        section(L("Gizlilik ve saklama"),symbol:"internaldrive"){
            Text(L("Paket içerikleri, parolalar ve TLS içeriği okunmaz. Uygulama adı, hedef, port ve sayaçlar yalnız bu Mac’te saklanır. Geçmiş en fazla 24 saat / 2000 bağlantı ile sınırlıdır.")).font(.callout).foregroundStyle(.secondary)
            Text(L("Canlı hız grafiği ağ arabirimi sayaçlarını kullanır. Uygulama sayaçları macOS’un raporladığı bağlantılarla sınırlıdır; hedef adları her zaman bulunamayabilir.")).font(.caption).foregroundStyle(.secondary)
        }
    }.frame(maxWidth:720,alignment:.leading).padding(32).frame(maxWidth:.infinity)}}
    private func section<Content:View>(_ title:String,symbol:String,@ViewBuilder content:()->Content)->some View{VStack(alignment:.leading,spacing:16){Label(title,systemImage:symbol).font(.system(size:17,weight:.semibold));content()}.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:NetworkTheme.radius))}
}
