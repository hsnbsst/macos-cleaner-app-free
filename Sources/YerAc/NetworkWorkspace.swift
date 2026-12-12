import SwiftUI
import AppKit
import NetworkCore
import YerAcCore

enum NetworkSection:String,CaseIterable {
    case connections,rules,blocked,temporary,settings
    var title:String{switch self{case .connections:return L("Bağlantılar");case .rules:return L("Tüm kurallar");case .blocked:return L("Engellenenler");case .temporary:return L("Geçici kurallar");case .settings:return L("Ağ ayarları")}}
    var symbol:String{switch self{case .connections:return "network";case .rules:return "slider.horizontal.3";case .blocked:return "hand.raised";case .temporary:return "clock";case .settings:return "gearshape"}}
}
struct NetworkWorkspace:View {
    @ObservedObject var controller:NetworkController
    @State private var section=NetworkSection.connections
    @State private var search=""
    @State private var selected:String?
    @State private var showClear=false
    private var allApps:[NetworkAppSummary]{NetworkAppSummary.aggregate(controller.events)}
    private var matchedEvents:[NetworkEvent]{controller.events.filter{event in (section != .blocked || event.action == .block) && (search.isEmpty || [event.app.name,event.app.path,event.host,event.transport].contains{$0.localizedCaseInsensitiveContains(search)})}}
    private var apps:[NetworkAppSummary]{NetworkAppSummary.aggregate(matchedEvents)}
    private var rules:[NetworkRule]{controller.rules.filter{rule in (section != .temporary || rule.expires != nil) && (search.isEmpty || rule.app.name.localizedCaseInsensitiveContains(search) || (rule.host?.localizedCaseInsensitiveContains(search) ?? false))}}
    var body:some View{
        HStack(spacing:0){
            sidebar.frame(width:200)
            Divider()
            VStack(spacing:0){
                toolbar
                Divider()
                if section == .settings {NetworkPreferencesView(controller:controller).frame(maxWidth:.infinity,maxHeight:.infinity)}
                else{
                    HStack(spacing:0){
                        center.frame(minWidth:420,maxWidth:.infinity)
                        Divider()
                        NetworkInspector(controller:controller,summary:allApps.first{$0.id==selected} ?? controller.rules.first{$0.app.id==selected}.map{NetworkAppSummary(app:$0.app)}).frame(width:280)
                    }
                }
            }
        }.frame(minWidth:940,maxWidth:.infinity,minHeight:600,maxHeight:.infinity).background(NetworkTheme.background).tint(NetworkTheme.accent).environment(\.locale,AppLanguage.current.locale)
        .alert(L("Yerel ağ geçmişi temizlensin mi?"),isPresented:$showClear){Button(L("Vazgeç"),role:.cancel){};Button(L("Temizle"),role:.destructive){controller.clearHistory()}}message:{Text(L("Yalnız bağlantı kayıtları silinir; kurallar korunur."))}
    }
    private var sidebar:some View{
        VStack(alignment:.leading,spacing:24){
            HStack(spacing:10){Image(systemName:"network.badge.shield.half.filled").font(.system(size:27)).foregroundStyle(NetworkTheme.accent);VStack(alignment:.leading,spacing:2){Text("Yer Aç").font(.system(size:18,weight:.semibold,design:.rounded));Text(L("Ağ merkezi")).font(.caption).foregroundStyle(.secondary)}}.padding(.top,16)
            VStack(spacing:5){ForEach(NetworkSection.allCases,id:\.rawValue){item in
                Button{section=item;selected=nil}label:{HStack(spacing:10){Image(systemName:item.symbol).frame(width:18);Text(item.title).lineLimit(1).layoutPriority(1);Spacer();if let count=count(item){Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)}}.font(.system(size:12,weight:section==item ? .semibold:.regular)).padding(.horizontal,10).frame(height:36).background(section==item ? NetworkTheme.accent.opacity(0.13):.clear,in:RoundedRectangle(cornerRadius:8))}.buttonStyle(.plain)
            }}
            Spacer()
            VStack(alignment:.leading,spacing:8){NetworkBadge(title:controller.enabled ? (controller.paused ? L("Yalnız izle"):L("Kurallar etkin")):L("Filtre kapalı"),symbol:controller.enabled ? "checkmark.shield":"shield.slash",color:controller.enabled ? NetworkTheme.accent:.secondary);Text(L("Verilerin bu Mac’te kalır.")).font(.caption2).foregroundStyle(.secondary)}
            Text("KustaSoft · 1.7").font(.caption2).foregroundStyle(.secondary)
        }.padding(16).background(.ultraThinMaterial)
    }
    private func count(_ section:NetworkSection)->Int?{switch section{case .connections:return allApps.count;case .rules:return controller.rules.count;case .blocked:return controller.events.filter{$0.action == .block}.count;case .temporary:return controller.rules.filter{$0.expires != nil}.count;case .settings:return nil}}
    private var toolbar:some View{
        HStack(spacing:16){
            VStack(alignment:.leading,spacing:4){Text(section.title).font(NetworkTheme.titleFont);Text(L("Yalnız giden bağlantılar · en fazla 24 saatlik yerel kayıt")).font(.caption).foregroundStyle(.secondary)}
            Spacer()
            if section != .settings {TextField(L("Uygulama veya hedef ara"),text:$search).textFieldStyle(.roundedBorder).frame(maxWidth:220).accessibilityLabel(L("Uygulama veya hedef ara"))}
            if controller.enabled || controller.working{Button(L("Filtreyi kapat")){controller.setEnabled(false)}.buttonStyle(.bordered)}
            else{Button(L("Etkinleştir…")){controller.activate()}.buttonStyle(.borderedProminent).tint(NetworkTheme.primary).foregroundStyle(.white)}
                    Menu{Button(L("Uygulamadan çık")){NSApp.terminate(nil)}.keyboardShortcut("q",modifiers:.command)}label:{Image(systemName:"ellipsis.circle").frame(width:24,height:24)}.menuStyle(.borderlessButton).fixedSize().help(L("Diğer seçenekler")).accessibilityLabel(L("Diğer seçenekler"))
        }.padding(.horizontal,24).padding(.vertical,20)
    }
    private var center:some View{
        VStack(spacing:0){
            if section == .connections || section == .blocked {
                trafficHeader
                Divider()
                if apps.isEmpty {emptyState}else{List(selection:$selected){ForEach(apps){summary in NetworkAppRow(controller:controller,summary:summary).tag(summary.id)}}.listStyle(.inset).scrollContentBackground(.hidden)}
                Divider();plot
            }else{
                HStack{Text(L("Uygulama / hedef")).font(.caption.weight(.medium));Spacer();Text(L("%ld kural",rules.count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)}.padding(16)
                Divider()
                if rules.isEmpty{emptyState}else{List{ForEach(rules){rule in NetworkWorkspaceRuleRow(controller:controller,rule:rule,select:{selected=rule.app.id})}}.listStyle(.inset).scrollContentBackground(.hidden)}
            }
            HStack{Image(systemName:"internaldrive");Text(controller.connected ? L("Canlı bağlantı kayıtları"):L("Önbellekteki yerel kayıtlar"));Spacer();Button(L("Geçmişi temizle…")){showClear=true}.buttonStyle(.plain).disabled(controller.working)}.font(.caption2).foregroundStyle(.secondary).padding(12)
        }
    }
    private var trafficHeader:some View{
        HStack(spacing:24){trafficMetric(L("İndirme"),value:controller.rates?.download,color:NetworkTheme.download,symbol:"arrow.down");trafficMetric(L("Yükleme"),value:controller.rates?.upload,color:NetworkTheme.upload,symbol:"arrow.up");Spacer();VStack(alignment:.trailing,spacing:4){Text("\(matchedEvents.count)").font(NetworkTheme.metricFont).monospacedDigit();Text(L("kayıtlı bağlantı")).font(.caption).foregroundStyle(.secondary)}}.padding(20)
    }
    private func trafficMetric(_ title:String,value:Double?,color:Color,symbol:String)->some View{VStack(alignment:.leading,spacing:5){Label(title,systemImage:symbol).font(.caption).foregroundStyle(.secondary);Text(networkRateText(value)).font(NetworkTheme.metricFont).monospacedDigit().foregroundStyle(color)}}
    private var plot:some View{VStack(alignment:.leading,spacing:8){HStack{Text(L("Mac’in ağ trafiği")).font(.caption.bold());Spacer();Text(L("Son 6 dakika")).font(.caption2).foregroundStyle(.secondary)};NetworkTrafficPlot(points:controller.traffic).frame(height:94);HStack{Label(L("İndirme"),systemImage:"arrow.up.right").foregroundStyle(NetworkTheme.download);Label(L("Yükleme"),systemImage:"arrow.down.right").foregroundStyle(NetworkTheme.upload);Spacer();Text(L("Ağ arabirimi sayaçları")).foregroundStyle(.secondary)}.font(.caption2)}.padding(16)}
    private var emptyState:some View{VStack(spacing:12){Image(systemName:search.isEmpty ? "network":"magnifyingglass").font(.system(size:32)).foregroundStyle(.secondary);Text(search.isEmpty ? L("Henüz kayıt yok"):L("Sonuç bulunamadı")).font(.headline);Text(search.isEmpty ? L("Filtre kapalıyken ağ hızını görebilirsin. Uygulama bağlantıları filtre onaylandıktan sonra listelenir."):L("Başka bir uygulama adı veya hedef dene.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:300)}.frame(maxWidth:.infinity,maxHeight:.infinity).padding(24)}
}
