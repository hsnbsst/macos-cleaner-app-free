import SwiftUI
import AppKit
import NetworkCore
import YerAcCore

enum NetworkSection:String,CaseIterable {
    case connections,review,rules,profiles,blocked,temporary,blocklists,settings
    var title:String{switch self{case .connections:return L("Bağlantılar");case .review:return L("Gözden geçir");case .rules:return L("Tüm kurallar");case .profiles:return L("Profiller");case .blocked:return L("Engellenenler");case .temporary:return L("Geçici kurallar");case .blocklists:return L("Engelleme listeleri");case .settings:return L("Ağ ayarları")}}
    var symbol:String{switch self{case .connections:return "network";case .review:return "tray.full";case .rules:return "slider.horizontal.3";case .profiles:return "person.2.badge.gearshape";case .blocked:return "hand.raised";case .temporary:return "clock";case .blocklists:return "list.bullet.rectangle";case .settings:return "gearshape"}}
}
enum NetworkGrouping{case app,domain,country}
struct NetworkWorkspace:View {
    @ObservedObject var controller:NetworkController
    @ObservedObject var lists:NetworkListsController
    @ObservedObject var profiles:NetworkProfilesController
    @ObservedObject var geo:NetworkGeoController
    @State private var section=NetworkSection.connections
    @State private var search=""
    @State private var selected:String?
    @State private var showClear=false
    @State private var grouping=NetworkGrouping.app
    private var allApps:[NetworkAppSummary]{NetworkAppSummary.aggregate(controller.events)}
    private var matchedEvents:[NetworkEvent]{let query=NetworkSearch(search);return controller.events.filter{event in (section != .blocked || event.action == .block) && query.matches(event,country:{geo.country($0)})}}
    private var apps:[NetworkAppSummary]{NetworkAppSummary.aggregate(matchedEvents)}
    private var domains:[NetworkDomainSummary]{NetworkDomainSummary.aggregate(matchedEvents)}
    private var countries:[NetworkCountrySummary]{NetworkCountrySummary.aggregate(matchedEvents,country:{geo.country($0)})}
    private var effectiveGrouping:NetworkGrouping{grouping == .country && geo.database == nil ? .app:grouping}
    private var groupingEmpty:Bool{switch effectiveGrouping{case .app:return apps.isEmpty;case .domain:return domains.isEmpty;case .country:return countries.isEmpty}}
    private func countryLabel(_ code:String)->String{code == "?" ? L("Bilinmeyen"):geo.countryName(code)}
    private var rules:[NetworkRule]{let query=NetworkSearch(search);return controller.rules.filter{rule in (section != .temporary || rule.expires != nil) && query.matches(rule)}}
    var body:some View{
        HStack(spacing:0){
            sidebar.frame(width:200)
            Divider()
            VStack(spacing:0){
                toolbar
                Divider()
                if section == .settings {NetworkPreferencesView(controller:controller,geo:geo).frame(maxWidth:.infinity,maxHeight:.infinity)}
                else if section == .blocklists {NetworkListsView(controller:lists,network:controller).frame(maxWidth:.infinity,maxHeight:.infinity)}
                else if section == .profiles {NetworkProfilesView(controller:profiles,network:controller).frame(maxWidth:.infinity,maxHeight:.infinity)}
                else{
                    HStack(spacing:0){
                        center.frame(minWidth:420,maxWidth:.infinity)
                        Divider()
                        NetworkInspector(controller:controller,geo:geo,summary:allApps.first{$0.id==selected} ?? controller.rules.first{$0.app.id==selected}.map{NetworkAppSummary(app:$0.app)}).frame(width:280)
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
                Button {
                    section = item
                    selected = nil
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).frame(width: 18)
                        Text(item.title).lineLimit(1).layoutPriority(1)
                        Spacer()
                        if let count = count(item) {
                            Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 12, weight: section == item ? .semibold : .regular))
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(section == item ? NetworkTheme.accent.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }}
            Spacer()
            VStack(alignment:.leading,spacing:8){NetworkBadge(title:controller.enabled ? controller.mode.badge:L("Filtre kapalı"),symbol:controller.enabled ? "checkmark.shield":"shield.slash",color:controller.enabled ? NetworkTheme.accent:.secondary);Text(L("Verilerin bu Mac’te kalır.")).font(.caption2).foregroundStyle(.secondary)}
            Text("KustaSoft · 2.0").font(.caption2).foregroundStyle(.secondary)
        }.padding(16).background(.ultraThinMaterial)
    }
    private func count(_ section:NetworkSection)->Int?{switch section{case .connections:return allApps.count;case .review:return controller.pendingReview.count;case .rules:return controller.rules.count;case .profiles:return profiles.set.profiles.count;case .blocked:return controller.events.filter{$0.action == .block}.count;case .temporary:return controller.rules.filter{$0.expires != nil}.count;case .blocklists:let enabled=lists.sources.filter{$0.enabled}.count;return enabled==0 ? nil:enabled;case .settings:return nil}}
    private var toolbar:some View{
        HStack(spacing:16){
            VStack(alignment:.leading,spacing:4){Text(section.title).font(NetworkTheme.titleFont);Text(L("Giden ve gelen bağlantılar · en fazla 24 saatlik yerel kayıt")).font(.caption).foregroundStyle(.secondary)}
            Spacer()
            if section != .settings && section != .blocklists && section != .profiles {TextField(L("Ara · uyg: alan: port: durum:"),text:$search).textFieldStyle(.roundedBorder).frame(maxWidth:220).accessibilityLabel(L("Uygulama veya hedef ara")).help(L("Örnek: uyg:Safari alan:apple.com durum:engellendi yön:gelen ülke:TR"))}
            if controller.enabled || controller.working{Button(L("Filtreyi kapat")){controller.setEnabled(false)}.buttonStyle(.bordered)}
            else{Button(L("Etkinleştir…")){controller.activate()}.buttonStyle(.borderedProminent).tint(NetworkTheme.primary).foregroundStyle(.white)}
                    Menu{Button(L("Kontrol panelini göster")){controller.openControlPanel?()};Divider();Button(L("Uygulamadan çık")){NSApp.terminate(nil)}.keyboardShortcut("q",modifiers:.command)}label:{Image(systemName:"ellipsis.circle").frame(width:24,height:24)}.menuStyle(.borderlessButton).fixedSize().help(L("Diğer seçenekler")).accessibilityLabel(L("Diğer seçenekler"))
        }.padding(.horizontal,24).padding(.vertical,20)
    }
    private var center:some View{
        VStack(spacing:0){
            if section == .review {reviewPanel}
            else if section == .connections || section == .blocked {
                trafficHeader
                Divider()
                if groupingEmpty {emptyState}
                else if effectiveGrouping == .domain{List{ForEach(domains){summary in NetworkDomainRow(summary:summary,open:{search="alan:"+summary.domain;grouping = .app})}}.listStyle(.inset).scrollContentBackground(.hidden)}
                else if effectiveGrouping == .country{List{ForEach(countries){summary in NetworkCountryRow(summary:summary,name:countryLabel(summary.code),open:{search="ülke:"+summary.code;grouping = .app})}}.listStyle(.inset).scrollContentBackground(.hidden)}
                else{List(selection:$selected){ForEach(apps){summary in NetworkAppRow(controller:controller,summary:summary).tag(summary.id)}}.listStyle(.inset).scrollContentBackground(.hidden)}
                Divider();plot
            }else{
                HStack{Text(L("Uygulama / hedef")).font(.caption.weight(.medium));Spacer();Text(L("%ld kural",rules.count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)}.padding(16)
                Divider()
                if rules.isEmpty{emptyState}else{List{ForEach(rules){rule in NetworkWorkspaceRuleRow(controller:controller,rule:rule,select:{selected=rule.app.id})}}.listStyle(.inset).scrollContentBackground(.hidden)}
            }
            HStack{Image(systemName:"internaldrive");Text(controller.connected ? L("Canlı bağlantı kayıtları"):L("Önbellekteki yerel kayıtlar"));Spacer();Button(L("Geçmişi temizle…")){showClear=true}.buttonStyle(.plain).disabled(controller.working)}.font(.caption2).foregroundStyle(.secondary).padding(12)
        }
    }
    private var reviewPanel:some View{
        let items=controller.pendingReview
        return VStack(spacing:0){
            HStack{Text(L("Yeni bağlantılar")).font(.caption.weight(.medium));Spacer();Button(L("Tümünü gördüm")){controller.markAllReviewed()}.buttonStyle(.bordered).controlSize(.small).disabled(items.isEmpty)}.padding(16)
            Divider()
            if items.isEmpty{reviewEmptyState}else{List(selection:$selected){ForEach(items){item in NetworkReviewRow(controller:controller,item:item).tag(item.id)}}.listStyle(.inset).scrollContentBackground(.hidden)}
        }
    }
    private var reviewEmptyState:some View{VStack(spacing:12){Image(systemName:"tray").font(.system(size:32)).foregroundStyle(.secondary);Text(L("Gözden geçirilecek yeni bağlantı yok")).font(.headline);Text(L("Sessiz modda kuralı olmayan bağlantılara izin verilir ve burada listelenir.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:300)}.frame(maxWidth:.infinity,maxHeight:.infinity).padding(24)}
    private var trafficHeader:some View{
        HStack(spacing:24){trafficMetric(L("İndirme"),value:controller.rates?.download,color:NetworkTheme.download,symbol:"arrow.down");trafficMetric(L("Yükleme"),value:controller.rates?.upload,color:NetworkTheme.upload,symbol:"arrow.up");Spacer();Picker(L("Gruplama"),selection:$grouping){Text(L("Uygulama")).tag(NetworkGrouping.app);Text(L("Alan adı")).tag(NetworkGrouping.domain);if geo.database != nil{Text(L("Ülke")).tag(NetworkGrouping.country)}}.pickerStyle(.segmented).labelsHidden().frame(width:geo.database == nil ? 200:260);VStack(alignment:.trailing,spacing:4){Text("\(matchedEvents.count)").font(NetworkTheme.metricFont).monospacedDigit();Text(L("kayıtlı bağlantı")).font(.caption).foregroundStyle(.secondary)}}.padding(20)
    }
    private func trafficMetric(_ title:String,value:Double?,color:Color,symbol:String)->some View{VStack(alignment:.leading,spacing:5){Label(title,systemImage:symbol).font(.caption).foregroundStyle(.secondary);Text(networkRateText(value)).font(NetworkTheme.metricFont).monospacedDigit().foregroundStyle(color)}}
    private var plot:some View{VStack(alignment:.leading,spacing:8){HStack{Text(L("Mac’in ağ trafiği")).font(.caption.bold());Spacer();Text(L("Son 6 dakika")).font(.caption2).foregroundStyle(.secondary)};NetworkTrafficPlot(points:controller.traffic).frame(height:94);HStack{Label(L("İndirme"),systemImage:"arrow.up.right").foregroundStyle(NetworkTheme.download);Label(L("Yükleme"),systemImage:"arrow.down.right").foregroundStyle(NetworkTheme.upload);Spacer();Text(L("Ağ arabirimi sayaçları")).foregroundStyle(.secondary)}.font(.caption2)}.padding(16)}
    private var emptyState:some View{VStack(spacing:12){Image(systemName:search.isEmpty ? "network":"magnifyingglass").font(.system(size:32)).foregroundStyle(.secondary);Text(search.isEmpty ? L("Henüz kayıt yok"):L("Sonuç bulunamadı")).font(.headline);Text(search.isEmpty ? L("Filtre kapalıyken ağ hızını görebilirsin. Uygulama bağlantıları filtre onaylandıktan sonra listelenir."):L("Başka bir uygulama adı veya hedef dene.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:300)}.frame(maxWidth:.infinity,maxHeight:.infinity).padding(24)}
}
