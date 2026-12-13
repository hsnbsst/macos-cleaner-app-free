import SwiftUI
import AppKit
import Charts
import NetworkCore
import YerAcCore

struct NetworkInspector:View {
    @ObservedObject var controller:NetworkController
    @ObservedObject var geo:NetworkGeoController
    let summary:NetworkAppSummary?
    @State private var edit=false
    private var ownEvents:[NetworkEvent]{controller.events.filter{summary==nil || $0.app.id==summary!.id}}
    private var inbound:UInt64{ownEvents.reduce(UInt64(0)){NetworkAppSummary.add($0,$1.inbound)}}
    private var outbound:UInt64{ownEvents.reduce(UInt64(0)){NetworkAppSummary.add($0,$1.outbound)}}
    private var targets:[(String,UInt64)]{
        var groups:[String:UInt64]=[:]
        for event in ownEvents{groups[event.host]=NetworkAppSummary.add(groups[event.host] ?? 0,NetworkAppSummary.add(event.inbound,event.outbound))}
        return groups.sorted{$0.value>$1.value}.prefix(8).map{($0.key,$0.value)}
    }
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:24){
        if let summary{
            VStack(alignment:.leading,spacing:12){NetworkAppIcon(app:summary.app,size:48);Text(summary.app.name).font(.system(size:20,weight:.semibold,design:.rounded)).textSelection(.enabled);if !summary.app.path.isEmpty{Text(summary.app.path).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(4)}}
            if summary.app.controllable{
                HStack{Button(L("İzin ver")){controller.set(app:summary.app,action:.allow)};Button(L("Engelle")){controller.set(app:summary.app,action:.block)}}.disabled(!controller.connected || controller.working)
                Button(L("Kural ekle…")){edit=true}.disabled(!controller.connected || controller.working)
            }else{Label(L("Bu uygulama yalnız izlenebilir."),systemImage:"lock.shield").font(.caption).foregroundStyle(.secondary)}
        }else{VStack(alignment:.leading,spacing:6){Text(L("Özet")).font(NetworkTheme.titleFont);Text(L("%ld uygulama · %ld hedef",NetworkAppSummary.aggregate(ownEvents).count,Set(ownEvents.map(\.host)).count)).font(.caption).foregroundStyle(.secondary)}}
        HStack(spacing:16){total(L("İndirilen"),bytes:inbound,color:NetworkTheme.download);total(L("Yüklenen"),bytes:outbound,color:NetworkTheme.upload)}
        Text(L("Sayaçlar tutulan bağlantı kayıtlarına aittir; tüm zamanların toplamı değildir.")).font(.caption2).foregroundStyle(.secondary)
        VStack(spacing:12){stat(L("Bağlantılar"),value:ownEvents.count,symbol:"point.3.connected.trianglepath.dotted");stat(L("Engellendi"),value:ownEvents.filter{$0.action == .block}.count,symbol:"hand.raised");stat(L("Kurallar"),value:controller.rules.filter{summary==nil || $0.app.id==summary!.id}.count,symbol:"slider.horizontal.3")}
        Divider()
        VStack(alignment:.leading,spacing:12){Text(L("Öne çıkan hedefler")).font(.headline);ForEach(targets,id:\.0){host,bytes in VStack(alignment:.leading,spacing:4){Text(host).font(.system(size:12,weight:.medium)).textSelection(.enabled).lineLimit(2);Text(byteText(Int64(clamping:bytes))).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)}}}
        VStack(alignment:.leading,spacing:12){Text(L("Son 12 hafta")).font(.headline);Text(L("Uygulama başına günlük toplamlardan; yalnız bu Mac’te saklanır.")).font(.caption2).foregroundStyle(.secondary);weeklyChart}
        if summary != nil {connectionDetails}
    }.padding(24)}.background(NetworkTheme.surface.opacity(0.45)).sheet(isPresented:$edit){if let summary{NetworkRuleEditor(controller:controller,app:summary.app)}}}
    private var weekly:[(start:Date,traffic:NetworkDailyTraffic)]{controller.ledger.weekly(appID:summary?.id)}
    private var ledgerTotal:NetworkDailyTraffic{controller.ledger.total(appID:summary?.id)}
    @ViewBuilder private var weeklyChart:some View{
        let downloadName=L("İndirilen"),uploadName=L("Yüklenen"),direction=L("Yön"),week=L("Hafta")
        if ledgerTotal.inbound==0 && ledgerTotal.outbound==0{Text(L("Henüz uzun süreli trafik kaydı yok.")).font(.caption).foregroundStyle(.secondary)}
        else{VStack(alignment:.leading,spacing:8){
            Chart{ForEach(weekly.indices,id:\.self){i in
                BarMark(x:.value(week,weekly[i].start,unit:.weekOfYear),y:.value(downloadName,Double(weekly[i].traffic.inbound))).foregroundStyle(by:.value(direction,downloadName)).position(by:.value(direction,downloadName))
                BarMark(x:.value(week,weekly[i].start,unit:.weekOfYear),y:.value(uploadName,Double(weekly[i].traffic.outbound))).foregroundStyle(by:.value(direction,uploadName)).position(by:.value(direction,uploadName))
            }}
            .chartForegroundStyleScale([downloadName:NetworkTheme.download,uploadName:NetworkTheme.upload])
            .chartYAxis{AxisMarks{value in AxisGridLine();AxisValueLabel{if let bytes=value.as(Double.self){Text(byteText(Int64(bytes)))}}}}
            .frame(height:120)
            Text(L("Toplam: ↓ %@ · ↑ %@",byteText(Int64(clamping:ledgerTotal.inbound)),byteText(Int64(clamping:ledgerTotal.outbound)))).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }}
    }
    private func total(_ title:String,bytes:UInt64,color:Color)->some View{VStack(alignment:.leading,spacing:6){Text(title).font(.caption).foregroundStyle(.secondary);Text(byteText(Int64(clamping:bytes))).font(.system(size:18,weight:.semibold,design:.rounded)).foregroundStyle(color).monospacedDigit()}.frame(maxWidth:.infinity,alignment:.leading)}
    private func stat(_ title:String,value:Int,symbol:String)->some View{HStack{Label(title,systemImage:symbol).font(.caption).foregroundStyle(.secondary);Spacer();Text("\(value)").font(.system(size:13,weight:.semibold,design:.monospaced))}}
    private var connectionDetails:some View{VStack(alignment:.leading,spacing:12){Divider();Text(L("Son bağlantılar")).font(.headline);Text(L("Açıklamalar şu anki kurallara göredir.")).font(.caption2).foregroundStyle(.secondary);ForEach(Array(ownEvents.suffix(16).reversed())){event in VStack(alignment:.leading,spacing:5){HStack{Text((geo.country(event).map{NetworkCountry.flag($0)+" "} ?? "")+event.host).lineLimit(1);Spacer();Image(systemName:event.action == .block ? "xmark.circle":"checkmark.circle").foregroundStyle(event.action == .block ? Color.red:NetworkTheme.accent)}.font(.caption);HStack(spacing:6){if event.direction == .inbound{Image(systemName:"arrow.down.left");Text(L("Gelen"))};Text(event.transport+(event.port.map{" · \($0)"} ?? ""));Spacer();Text(event.date,style:.time)}.font(.caption2).foregroundStyle(.secondary);Text(decisionText(event)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)}}}}
    private func decisionText(_ event:NetworkEvent)->String{
        switch controller.policy.explain(app:event.app,host:event.host,port:event.port,direction:event.direction).reason{
        case .protected:return L("Korumalı uygulama · her zaman izinli")
        case .paused:return L("Yalnız izle modu · kurallar uygulanmıyor")
        case .noRule:return L("Kural yok · izin verilir")
        case .rule(let rule):return L("Kural: %@",ruleSummary(rule))
        case .temporaryAllow(let rule):return L("Geçici izin: %@",ruleSummary(rule))
        case .blocklist(let name):return L("Engelleme listesi: %@",name)
        }
    }
    private func ruleSummary(_ rule:NetworkRule)->String{(rule.action == .block ? L("Engelle"):L("İzin ver"))+" · "+(rule.host ?? L("Tüm hedefler"))+(rule.port.map{":\($0)"} ?? "")}
}
struct NetworkRuleEditor:View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller:NetworkController
    let app:NetworkApp
    @State private var action=NetworkAction.block
    @State private var destination=false
    @State private var host=""
    @State private var port=""
    @State private var temporary=false
    @State private var direction=NetworkDirection.outbound
    private var valid:Bool{
        let value=host.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return (!destination || (!value.isEmpty && value.utf8.count<=253 && value.range(of:"^[a-z0-9.:_-]+$",options:.regularExpression) != nil)) && (!destination || port.isEmpty || Int(port).map{(1...65535).contains($0)}==true)
    }
    var body:some View{VStack(alignment:.leading,spacing:20){
        HStack(spacing:12){NetworkAppIcon(app:app,size:36);VStack(alignment:.leading,spacing:3){Text(L("Yeni ağ kuralı")).font(.title2.bold());Text(app.name).foregroundStyle(.secondary)}}
        Form{
            Picker(L("Eylem"),selection:$action){Text(L("Engelle")).tag(NetworkAction.block);Text(L("İzin ver")).tag(NetworkAction.allow)}
            Picker(L("Yön"),selection:$direction){Text(L("Giden")).tag(NetworkDirection.outbound);Text(L("Gelen")).tag(NetworkDirection.inbound)}
            Toggle(L("Yalnız belirli hedef"),isOn:$destination)
            if destination{TextField(L("Hedef adı veya IP"),text:$host);TextField(L("Port (isteğe bağlı)"),text:$port)}
            Toggle(L("10 dakika sonra sona ersin"),isOn:$temporary)
        }.formStyle(.grouped)
        Text(L("Hedef adı yalnız macOS bağlantıda bu adı sağlarsa eşleşir. IP kuralı tek adrese uygulanır. Yeni kural yeni bağlantılarda kullanılır.")).font(.caption).foregroundStyle(.secondary)
        HStack{Spacer();Button(L("Vazgeç")){dismiss()}.keyboardShortcut(.cancelAction);Button(L("Kuralı kaydet")){controller.set(app:app,action:action,temporary:temporary,host:destination ? host.trimmingCharacters(in:.whitespacesAndNewlines).lowercased():nil,port:destination ? Int(port):nil,direction:direction);dismiss()}.buttonStyle(.borderedProminent).tint(NetworkTheme.primary).foregroundStyle(.white).disabled(!valid || controller.working || !controller.connected).keyboardShortcut(.defaultAction)}
    }.padding(24).frame(width:460)}
}
