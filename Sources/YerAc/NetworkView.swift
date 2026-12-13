import SwiftUI
import NetworkCore
import YerAcCore

struct NetworkView:View {
    @ObservedObject var controller:NetworkController
    @ObservedObject var profiles:NetworkProfilesController
    private var apps:[NetworkAppSummary]{Array(NetworkAppSummary.aggregate(controller.events).prefix(5))}
    private var blocked:[NetworkEvent]{Array(controller.events.filter{$0.action == .block}.sorted{$0.date>$1.date}.prefix(5))}
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:16){
        HStack(alignment:.top){
            VStack(alignment:.leading,spacing:5){Text(L("Ağ izleyici")).font(NetworkTheme.titleFont);Text(L("Bağlantıların kontrolü sende.")).font(.caption).foregroundStyle(.secondary)}
            Spacer();NetworkBadge(title:controller.enabled ? controller.mode.badge:L("Filtre kapalı"),symbol:controller.enabled ? "checkmark.shield":"shield.slash",color:controller.enabled ? NetworkTheme.accent:.secondary)
        }
        HStack(spacing:12){rateCard(L("İndirme"),value:controller.rates?.download,symbol:"arrow.down",color:NetworkTheme.download);rateCard(L("Yükleme"),value:controller.rates?.upload,symbol:"arrow.up",color:NetworkTheme.upload)}
        NetworkTrafficPlot(points:controller.traffic).frame(height:80).padding(10).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:12))
        Text(L("Mac’in ağ hızı. Bu gösterge için bağlantı filtresi gerekmez.")).font(.caption2).foregroundStyle(.secondary)
        Button{controller.openWorkspace?()}label:{HStack{Image(systemName:"rectangle.split.3x1");Text(L("Ağ izleyicisini aç"));Spacer();Image(systemName:"arrow.up.right")}.font(NetworkTheme.emphasisFont).padding(12).foregroundStyle(.white).background(NetworkTheme.primary,in:RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain)
        Button{controller.openControlPanel?()}label:{Label(L("Paneli ayır"),systemImage:"rectangle.on.rectangle")}.buttonStyle(.bordered).controlSize(.small).frame(maxWidth:.infinity,alignment:.trailing)
        HStack{
            if controller.enabled || controller.working{Button(L("Filtreyi kapat")){controller.setEnabled(false)}}
            else{Button(L("Filtreyi etkinleştir…")){controller.activate()}}
            Spacer()
            if controller.working{ProgressView().controlSize(.small)}
            Menu(L("İşlem modu")){
                Button(L("Yalnız izle")){controller.setMode(.monitor)}
                Button(L("Sessiz mod")){controller.setMode(.silent)}
                Button(L("Sor")){controller.setMode(.ask)}
            }.disabled(!controller.connected || controller.working)
        }.font(.caption)
        if profiles.set.profiles.count>1{HStack{Menu(L("Profil: %@",profiles.set.activeProfile.name)){
            ForEach(profiles.set.profiles){profile in Button(profile.name){profiles.activate(profile.id)}.disabled(profile.id==profiles.set.active)}
        }.disabled(!controller.connected || controller.working);Spacer()}.font(.caption)}
        if let error=controller.lastFailure{Label(error,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning)}
        if !controller.status.isEmpty{Text(controller.status).font(.caption2).foregroundStyle(.secondary)}
        if controller.enabled && !controller.pendingReview.isEmpty{Button{controller.openWorkspace?()}label:{Label(L("%ld yeni bağlantı gözden geçirilmeyi bekliyor",controller.pendingReview.count),systemImage:"tray.full")}.font(.caption).buttonStyle(.plain)}
        if controller.enabled && controller.connected && !blocked.isEmpty{
            Text(L("Son engellenenler")).font(.headline)
            ForEach(blocked){event in HStack(spacing:10){NetworkAppIcon(app:event.app);VStack(alignment:.leading,spacing:3){Text(event.app.name).font(.caption.bold()).lineLimit(1);Text(event.host).font(.caption2).foregroundStyle(.secondary).lineLimit(1)};Spacer(minLength:8);Text(event.date,style:.time).font(.caption2).foregroundStyle(.secondary);if event.app.controllable{Button(L("10 dk izin ver")){controller.set(app:event.app,action:.allow,temporary:true,host:event.host)}.buttonStyle(.bordered).controlSize(.small).disabled(controller.working)}}}
        }
        if !apps.isEmpty{
            HStack{Text(L("Son uygulamalar")).font(.headline);Spacer();Text(L("Yerel geçmiş")).font(.caption).foregroundStyle(.secondary)}
            ForEach(apps){summary in HStack(spacing:10){NetworkAppIcon(app:summary.app);VStack(alignment:.leading,spacing:3){Text(summary.app.name).font(.caption.bold()).lineLimit(1);Text(L("%ld bağlantı",summary.connections)).font(.caption2).foregroundStyle(.secondary)};Spacer();Text(byteText(Int64(clamping:NetworkAppSummary.add(summary.inbound,summary.outbound)))).font(.caption.monospacedDigit())}}
        }else{Text(L("Uygulama ve hedef listeleri, isteğe bağlı filtre onaylandıktan sonra yeni bağlantılarla oluşur.")).font(.caption).foregroundStyle(.secondary)}
    }.padding(18)}}
    private func rateCard(_ title:String,value:Double?,symbol:String,color:Color)->some View{
        VStack(alignment:.leading,spacing:8){Label(title,systemImage:symbol).font(.caption).foregroundStyle(.secondary);Text(networkRateText(value)).font(.system(size:20,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(color)}.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:12))
    }
}
