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
struct NetworkDomainRow:View {
    let summary:NetworkDomainSummary,open:()->Void
    var body:some View{Button(action:open){HStack(spacing:12){
        Image(systemName:"globe").font(.system(size:18)).foregroundStyle(NetworkTheme.accent).frame(width:32)
        VStack(alignment:.leading,spacing:5){Text(summary.domain).font(NetworkTheme.emphasisFont).lineLimit(1);HStack(spacing:8){Text(L("%ld bağlantı · %ld uygulama",summary.connections,summary.appIDs.count));if summary.blocked>0{Label("\(summary.blocked)",systemImage:"hand.raised.fill").foregroundStyle(NetworkTheme.deny)}}.font(.caption2).foregroundStyle(.secondary);Text(summary.hosts.prefix(3).joined(separator:", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)}
        Spacer(minLength:8)
        VStack(alignment:.trailing,spacing:4){Text("↓ "+byteText(Int64(clamping:summary.inbound))).foregroundStyle(NetworkTheme.download);Text("↑ "+byteText(Int64(clamping:summary.outbound))).foregroundStyle(NetworkTheme.upload)}.font(.system(size:10,weight:.medium,design:.monospaced))
    }.padding(.vertical,8).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())}.buttonStyle(.plain)}
}
struct NetworkCountryRow:View {
    let summary:NetworkCountrySummary,name:String,open:()->Void
    var body:some View{Button(action:open){HStack(spacing:12){
        Text(NetworkCountry.flag(summary.code)).font(.system(size:22)).frame(width:32)
        VStack(alignment:.leading,spacing:5){Text(name).font(NetworkTheme.emphasisFont).lineLimit(1);HStack(spacing:8){Text(L("%ld bağlantı · %ld uygulama",summary.connections,summary.appIDs.count));if summary.blocked>0{Label("\(summary.blocked)",systemImage:"hand.raised.fill").foregroundStyle(NetworkTheme.deny)}}.font(.caption2).foregroundStyle(.secondary)}
        Spacer(minLength:8)
        VStack(alignment:.trailing,spacing:4){Text("↓ "+byteText(Int64(clamping:summary.inbound))).foregroundStyle(NetworkTheme.download);Text("↑ "+byteText(Int64(clamping:summary.outbound))).foregroundStyle(NetworkTheme.upload)}.font(.system(size:10,weight:.medium,design:.monospaced))
    }.padding(.vertical,8).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())}.buttonStyle(.plain).disabled(summary.code == "?")}
}
struct NetworkReviewRow:View {
    @ObservedObject var controller:NetworkController
    let item:NetworkReviewItem
    private var disabled:Bool{!controller.connected || controller.working}
    private var hostText:String{let shown=item.hosts.prefix(3).joined(separator:", ");let extra=item.hosts.count-3;return extra>0 ? shown+" "+L("+%ld daha",extra):shown}
    var body:some View{HStack(spacing:12){
        NetworkAppIcon(app:item.app,size:32)
        VStack(alignment:.leading,spacing:5){Text(item.app.name).font(NetworkTheme.emphasisFont).lineLimit(1);Text(L("%ld bağlantı",item.connections)).font(.caption2).foregroundStyle(.secondary);Text(hostText).font(.caption).foregroundStyle(.secondary).lineLimit(1)}
        Spacer(minLength:8)
        VStack(alignment:.trailing,spacing:6){Text(item.latest,style:.relative).font(.caption2).foregroundStyle(.secondary);HStack(spacing:6){Button(L("İzin ver")){controller.allowReviewed(item)}.disabled(disabled);Button(L("Engelle")){controller.blockReviewed(item)}.disabled(disabled);Button(L("Gördüm")){controller.markReviewed(item)}}.controlSize(.small)}
    }.padding(.vertical,8)}
}
struct NetworkWorkspaceRuleRow:View {
    @ObservedObject var controller:NetworkController
    let rule:NetworkRule,select:()->Void
    private var target:String{(rule.host ?? L("Tüm hedefler"))+(rule.port.map{":\($0)"} ?? "")}
    var body:some View{HStack(spacing:12){
        Image(systemName:rule.action == .block ? "hand.raised.fill":"checkmark.shield.fill").foregroundStyle(rule.action == .block ? Color.red:NetworkTheme.accent).frame(width:24)
        Button(action:select){VStack(alignment:.leading,spacing:5){HStack(spacing:6){Text(rule.app.name).font(NetworkTheme.emphasisFont);if rule.direction == .inbound{Text(L("Gelen")).font(.caption2.weight(.semibold)).padding(.horizontal,6).padding(.vertical,2).background(.secondary.opacity(0.15),in:Capsule())}};Text(target).font(.caption).foregroundStyle(.secondary).lineLimit(1)}}.buttonStyle(.plain)
        Spacer()
        VStack(alignment:.trailing,spacing:4){Text(rule.action == .block ? L("Engelle"):L("İzin ver")).font(.caption.bold());if let expires=rule.expires{Text(expires,style:.timer).font(.caption2).foregroundStyle(.secondary)}else{Text(L("Kalıcı")).font(.caption2).foregroundStyle(.secondary)}}
        Button{controller.remove(rule)}label:{Image(systemName:"trash").frame(width:24,height:24)}.buttonStyle(.borderless).help(L("Kuralı kaldır")).disabled(!controller.connected || controller.working)
    }.padding(.vertical,8).contextMenu{Button(L("Kuralı kaldır"),role:.destructive){controller.remove(rule)}.disabled(!controller.connected || controller.working)}}
}
