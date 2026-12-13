import AppKit
import SwiftUI
import CoreLocation
import CoreWLAN
import NetworkCore
import YerAcCore

/// Named rule sets that switch with the Wi-Fi network (or by hand) while the filter is on.
@MainActor final class NetworkProfilesController:NSObject,ObservableObject,CLLocationManagerDelegate {
    @Published private(set) var set:NetworkProfileSet
    @Published var currentNetwork:String?
    @Published var notice:String?
    @Published var locationAllowed=false
    private let network:NetworkController
    private let locationManager=CLLocationManager()
    private var timer:Timer?
    private var autoNetwork:String?
    /// Right after a switch, the extension reports the new rules; they must not overwrite the target profile.
    private var ignoreStoreUntil=Date.distantPast
    init(network:NetworkController){
        self.network=network
        let saved=UserDefaults.standard.data(forKey:"networkProfiles").flatMap{$0.count<=64_000 ? try? JSONDecoder().decode(NetworkProfileSet.self,from:$0):nil}
        set=saved ?? NetworkProfileSet(defaultName:L("Varsayılan"),rules:[])
        super.init()
        // Persist the generated default so its profile id is the same on the next launch.
        if saved == nil{persist()}
        locationManager.delegate=self
        locationAllowed=locationManager.authorizationStatus == .authorizedAlways
        updateTimer()
    }
    private func persist(){
        if let data=try? JSONEncoder().encode(set){UserDefaults.standard.set(data,forKey:"networkProfiles")}
    }
    /// Keeps the active profile's stored rules in step with the rules the extension reports.
    func store(_ rules:[NetworkRule]){
        guard Date()>=ignoreStoreUntil else{return}
        var next=set;next.storeActiveRules(rules)
        guard next != set else{return}
        set=next;persist()
    }
    func activate(_ id:UUID){
        let previous=set.active
        guard id != previous else{return}
        do{
            let rules=try set.activate(id)
            guard network.applyProfileRules(rules) else{
                _ = try? set.activate(previous)
                notice=network.status
                return
            }
            ignoreStoreUntil=Date().addingTimeInterval(10)
            notice=nil;persist()
        }catch{notice=L("Profil adı geçersiz, kullanılıyor ya da profil sınırına ulaşıldı.")}
    }
    private func change(_ work:(inout NetworkProfileSet) throws->Void)->Bool {
        var next=set
        do{try work(&next)}catch{notice=L("Profil adı geçersiz, kullanılıyor ya da profil sınırına ulaşıldı.");return false}
        set=next;notice=nil;persist();return true
    }
    func add(name:String,copying:UUID?)->Bool {change{_ = try $0.add(name:name,copying:copying)}}
    func rename(_ id:UUID,to name:String)->Bool {change{try $0.rename(id,to:name)}}
    func remove(_ id:UUID)->Bool {change{try $0.remove(id)}}
    func setNetworks(_ id:UUID,_ names:[String])->Bool {change{try $0.setNetworks(id,names)}}
    func setAutomatic(_ on:Bool){
        set.automatic=on;autoNetwork=nil;persist()
        if on && !locationAllowed{locationManager.requestWhenInUseAuthorization()}
        updateTimer()
    }
    private func updateTimer(){
        timer?.invalidate();timer=nil
        guard set.automatic && locationAllowed else{currentNetwork=nil;return}
        timer=Timer.scheduledTimer(withTimeInterval:30,repeats:true){[weak self] _ in Task{@MainActor in self?.checkNetwork()}}
        checkNetwork()
    }
    /// Switches only when the Wi-Fi name changes, so a manual choice on the same network is kept.
    private func checkNetwork(){
        let name=CWWiFiClient.shared().interface()?.ssid()
        if currentNetwork != name {currentNetwork=name}
        guard set.automatic,name != autoNetwork,network.enabled,network.connected,!network.working,let id=set.profile(forNetwork:name) else{return}
        autoNetwork=name
        if id != set.active{activate(id)}
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager:CLLocationManager){
        let allowed=manager.authorizationStatus == .authorizedAlways
        Task{@MainActor in self.locationAllowed=allowed;self.updateTimer()}
    }
}

/// Profile list, Wi-Fi switching, and the add row for the Profiles section.
struct NetworkProfilesView:View {
    @ObservedObject var controller:NetworkProfilesController
    @ObservedObject var network:NetworkController
    @State private var newName=""
    @State private var copyRules=true
    @State private var networkTarget:NetworkProfile?
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:24){
        section(L("Profiller"),symbol:"person.2.badge.gearshape"){
            Text(L("Profiller ayrı kural setleridir; etkin profil değişince kalıcı kurallar o profildekilerle değiştirilir. Geçici kurallar korunur.")).font(.callout).foregroundStyle(.secondary)
            if (network.extensionVersion ?? 0) < NetworkService.protocolVersion{Label(L("Profillerin uygulanması için ağ uzantısını güncelle: filtreyi kapatıp yeniden etkinleştir."),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning)}
            if let notice=controller.notice{Label(notice,systemImage:"info.circle").font(.caption).foregroundStyle(NetworkTheme.warning)}
        }
        card{ForEach(Array(controller.set.profiles.enumerated()),id:\.element.id){index,profile in
            if index>0{Divider()}
            profileRow(profile)
        }}
        card{
            HStack{TextField(L("Yeni profil adı"),text:$newName);Toggle(L("Etkin profilin kurallarını kopyala"),isOn:$copyRules).toggleStyle(.checkbox);Button(L("Profil ekle")){if controller.add(name:newName,copying:copyRules ? controller.set.active : nil){newName=""}}.disabled(newName.trimmingCharacters(in:.whitespaces).isEmpty)}
        }
        card{
            Toggle(L("Wi-Fi ağına göre otomatik değiştir"),isOn:Binding(get:{controller.set.automatic},set:{controller.setAutomatic($0)})).toggleStyle(.switch)
            Text(L("Wi-Fi adını okumak için macOS konum izni ister. Konum bilgisi yalnız ağ adını okumak için kullanılır, saklanmaz ve gönderilmez.")).font(.caption).foregroundStyle(.secondary)
            if controller.set.automatic && !controller.locationAllowed{Label(L("Konum izni verilmedi."),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning)}
            if controller.set.automatic,let name=controller.currentNetwork{Text(L("Şu anki ağ: %@",name)).font(.caption).foregroundStyle(.secondary)}
        }
    }.padding(32).frame(maxWidth:720,alignment:.leading).frame(maxWidth:.infinity)}
    .sheet(item:$networkTarget){profile in NetworkNamesSheet(controller:controller,profile:profile)}
    }
    private func profileRow(_ profile:NetworkProfile)->some View{
        let active=profile.id == controller.set.active
        return HStack(alignment:.top,spacing:12){
            VStack(alignment:.leading,spacing:4){
                HStack(spacing:6){if active{Label(L("Etkin"),systemImage:"checkmark.circle.fill").font(.caption.weight(.medium)).foregroundStyle(NetworkTheme.accent).labelStyle(.titleAndIcon)};Text(profile.name).font(.headline).lineLimit(1)}
                Text(L("%ld kural",profile.rules.count)).font(.caption).foregroundStyle(.secondary)
                if !profile.networks.isEmpty{Text(profile.networks.joined(separator:", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)}
            }
            Spacer(minLength:8)
            HStack(spacing:8){
                Button(L("Etkinleştir")){controller.activate(profile.id)}.disabled(active || !network.connected || network.working)
                Button(L("Yeniden adlandır…")){rename(profile)}
                Button(L("Wi-Fi ağları…")){networkTarget=profile}
                Button(L("Sil")){_ = controller.remove(profile.id)}.disabled(active || controller.set.profiles.count<=1)
            }.controlSize(.small)
        }
    }
    private func rename(_ profile:NetworkProfile){
        let alert=NSAlert();alert.messageText=L("Yeniden adlandır…");alert.addButton(withTitle:L("Kaydet"));alert.addButton(withTitle:L("Vazgeç"))
        let field=NSTextField(string:profile.name);field.frame=NSRect(x:0,y:0,width:260,height:24);alert.accessoryView=field
        if alert.runModal() == .alertFirstButtonReturn{_ = controller.rename(profile.id,to:field.stringValue)}
    }
    private func section<Content:View>(_ title:String,symbol:String,@ViewBuilder content:()->Content)->some View{VStack(alignment:.leading,spacing:16){Label(title,systemImage:symbol).font(.system(size:17,weight:.semibold));content()}.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:NetworkTheme.radius))}
    private func card<Content:View>(@ViewBuilder content:()->Content)->some View{VStack(alignment:.leading,spacing:14){content()}.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:NetworkTheme.radius))}
}

/// One Wi-Fi name per line; the profile is chosen automatically when one of these networks is joined.
private struct NetworkNamesSheet:View {
    @ObservedObject var controller:NetworkProfilesController
    let profile:NetworkProfile
    @Environment(\.dismiss) private var dismiss
    @State private var text:String
    init(controller:NetworkProfilesController,profile:NetworkProfile){
        self.controller=controller;self.profile=profile
        _text=State(initialValue:profile.networks.joined(separator:"\n"))
    }
    var body:some View{VStack(alignment:.leading,spacing:14){
        Text(L("Wi-Fi ağları…")+" · "+profile.name).font(.headline)
        Text(L("Her satıra bir Wi-Fi adı yaz. Bu ağa bağlanınca profil otomatik seçilir.")).font(.caption).foregroundStyle(.secondary)
        TextEditor(text:$text).font(.system(size:12,design:.monospaced)).frame(width:320,height:140).overlay(RoundedRectangle(cornerRadius:6).stroke(.quaternary))
        HStack{Spacer();Button(L("Vazgeç")){dismiss()}.keyboardShortcut(.cancelAction);Button(L("Kaydet")){
            let names=text.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
            if controller.setNetworks(profile.id,names){dismiss()}
        }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)}
    }.padding(20).frame(width:360)}
}
