import AppKit
import SwiftUI
import NetworkCore
import YerAcCore

enum NetworkPanelSettings{
    static let onTopKey="networkPanelOnTop",openKey="networkPanelOpen"
    static var onTop:Bool{UserDefaults.standard.object(forKey:onTopKey) as? Bool ?? true}
}

/// Detachable floating window with the network controls, speed and recent blocks.
@MainActor final class NetworkControlPanelWindow:NSObject,NSWindowDelegate {
    private let controller:NetworkController
    private let profiles:NetworkProfilesController
    private var panel:NSPanel?
    init(controller:NetworkController,profiles:NetworkProfilesController){self.controller=controller;self.profiles=profiles}
    var isVisible:Bool{panel?.isVisible ?? false}
    func show(){
        if panel==nil{
            let value=NSPanel(contentRect:NSRect(x:0,y:0,width:340,height:520),styleMask:[.titled,.closable,.resizable,.utilityWindow,.nonactivatingPanel],backing:.buffered,defer:false)
            value.title="Yer Aç · "+L("Kontrol paneli");value.isReleasedWhenClosed=false;value.minSize=NSSize(width:300,height:420);value.hidesOnDeactivate=false;value.delegate=self
            let hosting=NSHostingController(rootView:NetworkControlPanelView(controller:controller,profiles:profiles,setOnTop:{[weak self] in self?.setOnTop($0)}));hosting.sizingOptions=[]
            value.contentViewController=hosting
            value.setContentSize(NSSize(width:340,height:520));value.center()
            value.setFrameAutosaveName("YerAcNetworkControlPanel")
            panel=value
            applyLevel(NetworkPanelSettings.onTop)
        }
        controller.panelVisible=true;controller.sampleTraffic();UserDefaults.standard.set(true,forKey:NetworkPanelSettings.openKey)
        panel?.makeKeyAndOrderFront(nil)
    }
    func toggle(){if isVisible{panel?.close()}else{show()}}
    /// Reopens the panel at launch when it was open when the app last quit.
    func restoreIfOpen(){if UserDefaults.standard.bool(forKey:NetworkPanelSettings.openKey){show()}}
    private func setOnTop(_ value:Bool){UserDefaults.standard.set(value,forKey:NetworkPanelSettings.onTopKey);applyLevel(value)}
    private func applyLevel(_ onTop:Bool){
        guard let panel else{return}
        panel.isFloatingPanel=onTop;panel.level=onTop ? .floating:.normal
    }
    func windowWillClose(_ notification:Notification){controller.panelVisible=false;UserDefaults.standard.set(false,forKey:NetworkPanelSettings.openKey)}
}

struct NetworkControlPanelView:View {
    @ObservedObject var controller:NetworkController
    @ObservedObject var profiles:NetworkProfilesController
    let setOnTop:(Bool)->Void
    @State private var onTop=NetworkPanelSettings.onTop
    private var cutoff:Date{Date().addingTimeInterval(-86400)}
    private var blockedCount:Int{controller.events.filter{$0.action == .block && $0.date>cutoff}.count}
    private var connectionCount:Int{controller.events.filter{$0.date>cutoff}.count}
    private var recentBlocked:[NetworkEvent]{Array(controller.events.filter{$0.action == .block && $0.direction == .outbound}.sorted{$0.date>$1.date}.prefix(4))}
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:12){
        HStack{
            NetworkBadge(title:controller.enabled ? controller.mode.badge:L("Filtre kapalı"),symbol:controller.enabled ? "checkmark.shield":"shield.slash",color:controller.enabled ? NetworkTheme.accent:.secondary)
            Spacer()
            Toggle(L("Her zaman üstte"),isOn:Binding(get:{onTop},set:{onTop=$0;setOnTop($0)})).toggleStyle(.switch).controlSize(.small)
        }
        tile{HStack(spacing:6){modeButton(L("Yalnız izle"),.monitor);modeButton(L("Sessiz mod"),.silent);modeButton(L("Sor"),.ask)}.controlSize(.small)}
        if profiles.set.profiles.count>1{tile{
            Menu(L("Profil: %@",profiles.set.activeProfile.name)){
                ForEach(profiles.set.profiles){profile in Button(profile.name){profiles.activate(profile.id)}.disabled(profile.id==profiles.set.active)}
            }.disabled(!controller.connected || controller.working).font(.caption).fixedSize()
        }}
        tile{
            HStack(spacing:12){rate(L("İndirme"),controller.rates?.download,"arrow.down",NetworkTheme.download);rate(L("Yükleme"),controller.rates?.upload,"arrow.up",NetworkTheme.upload)}
            NetworkTrafficPlot(points:controller.traffic).frame(height:70)
        }
        tile{HStack(alignment:.top,spacing:8){
            stat(L("Engellenen · 24 sa"),"\(blockedCount)",NetworkTheme.deny)
            Button{controller.openWorkspace?()}label:{stat(L("Gözden geçir"),"\(controller.pendingReview.count)",NetworkTheme.warning)}.buttonStyle(.plain)
            stat(L("Bağlantı · 24 sa"),"\(connectionCount)",.primary)
        }}
        tile{
            Text(L("Son engellenenler")).font(.caption.bold())
            if recentBlocked.isEmpty{Text(L("Engellenen bağlantı yok")).font(.caption).foregroundStyle(.secondary)}
            ForEach(recentBlocked){event in HStack(spacing:8){NetworkAppIcon(app:event.app,size:24);VStack(alignment:.leading,spacing:2){Text(event.app.name).font(.caption.bold()).lineLimit(1);Text(event.host).font(.caption2).foregroundStyle(.secondary).lineLimit(1)};Spacer(minLength:6);if event.app.controllable{Button(L("10 dk izin ver")){controller.set(app:event.app,action:.allow,temporary:true,host:event.host)}.buttonStyle(.bordered).controlSize(.small).disabled(controller.working)}}}
        }
        Button{controller.openWorkspace?()}label:{Label(L("Ağ merkezini aç"),systemImage:"rectangle.split.3x1").font(NetworkTheme.emphasisFont).frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).tint(NetworkTheme.primary)
        if !controller.enabled{Text(L("Filtre kapalı; hız göstergesi yine çalışır.")).font(.caption2).foregroundStyle(.secondary)}
    }.padding(14)}}
    @ViewBuilder private func modeButton(_ title:String,_ mode:NetworkMode)->some View{
        let button=Button(title){controller.setMode(mode)}.frame(maxWidth:.infinity).disabled(!controller.connected || controller.working)
        if controller.mode == mode{button.buttonStyle(.borderedProminent)}else{button.buttonStyle(.bordered)}
    }
    private func tile<Content:View>(@ViewBuilder _ content:()->Content)->some View{
        VStack(alignment:.leading,spacing:8){content()}.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:12))
    }
    private func rate(_ title:String,_ value:Double?,_ symbol:String,_ color:Color)->some View{
        VStack(alignment:.leading,spacing:3){Label(title,systemImage:symbol).font(.caption2).foregroundStyle(.secondary);Text(networkRateText(value)).font(.system(size:15,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(color)}.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func stat(_ title:String,_ value:String,_ color:Color)->some View{
        VStack(alignment:.leading,spacing:3){Text(value).font(.system(size:18,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(color);Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(2)}.frame(maxWidth:.infinity,alignment:.leading)
    }
}
