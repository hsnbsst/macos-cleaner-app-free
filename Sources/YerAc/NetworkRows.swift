import SwiftUI
import NetworkCore
import YerAcCore

struct NetworkAppRow:View {
    @ObservedObject var controller:NetworkController
    let summary:NetworkAppSummary
    var body:some View{
        HStack(spacing:12){
            NetworkAppIcon(app:summary.app,size:32)
            VStack(alignment:.leading,spacing:5){Text(summary.app.name).font(NetworkTheme.emphasisFont).lineLimit(1);HStack(spacing:8){Text(L("%ld bağlantı",summary.connections));if summary.blocked>0{Label("\(summary.blocked)",systemImage:"hand.raised.fill").foregroundStyle(NetworkTheme.deny)}}.font(.caption2).foregroundStyle(.secondary)}
            Spacer(minLength:8)
            VStack(alignment:.trailing,spacing:4){Text("↓ "+byteText(Int64(clamping:summary.inbound))).foregroundStyle(NetworkTheme.download);Text("↑ "+byteText(Int64(clamping:summary.outbound))).foregroundStyle(NetworkTheme.upload)}.font(.system(size:10,weight:.medium,design:.monospaced))
            if summary.app.controllable{
                HStack(spacing:4){
                    Button{controller.set(app:summary.app,action:.block)}label:{Image(systemName:"xmark").frame(width:24,height:24)}.help(L("Uygulamayı engelle")).accessibilityLabel(L("%@ uygulamasını engelle",summary.app.name))
                    Button{controller.set(app:summary.app,action:.allow)}label:{Image(systemName:"checkmark").frame(width:24,height:24)}.help(L("Uygulamaya izin ver")).accessibilityLabel(L("%@ uygulamasına izin ver",summary.app.name))
                }.buttonStyle(.borderless).disabled(!controller.connected || controller.working)
            }else{Image(systemName:"lock.shield").foregroundStyle(.secondary).frame(width:52).help(L("Bu uygulama yalnız izlenebilir."))}
        }.padding(.vertical,8).contextMenu{
            if summary.app.controllable{
                Button(L("Uygulamayı engelle")){controller.set(app:summary.app,action:.block)}.disabled(!controller.connected || controller.working)
                Button(L("10 dakika izin ver")){controller.set(app:summary.app,action:.allow,temporary:true)}.disabled(!controller.connected || controller.working)
            }
        }
    }
}
struct NetworkWorkspaceRuleRow:View {
    @ObservedObject var controller:NetworkController
    let rule:NetworkRule,select:()->Void
    private var target:String{(rule.host ?? L("Tüm hedefler"))+(rule.port.map{":\($0)"} ?? "")}
    var body:some View{HStack(spacing:12){
        Image(systemName:rule.action == .block ? "hand.raised.fill":"checkmark.shield.fill").foregroundStyle(rule.action == .block ? Color.red:NetworkTheme.accent).frame(width:24)
        Button(action:select){VStack(alignment:.leading,spacing:5){Text(rule.app.name).font(NetworkTheme.emphasisFont);Text(target).font(.caption).foregroundStyle(.secondary).lineLimit(1)}}.buttonStyle(.plain)
        Spacer()
        VStack(alignment:.trailing,spacing:4){Text(rule.action == .block ? L("Engelle"):L("İzin ver")).font(.caption.bold());if let expires=rule.expires{Text(expires,style:.timer).font(.caption2).foregroundStyle(.secondary)}else{Text(L("Kalıcı")).font(.caption2).foregroundStyle(.secondary)}}
        Button{controller.remove(rule)}label:{Image(systemName:"trash").frame(width:24,height:24)}.buttonStyle(.borderless).help(L("Kuralı kaldır")).disabled(!controller.connected || controller.working)
    }.padding(.vertical,8).contextMenu{Button(L("Kuralı kaldır"),role:.destructive){controller.remove(rule)}.disabled(!controller.connected || controller.working)}}
}
