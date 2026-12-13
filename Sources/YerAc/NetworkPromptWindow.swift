import AppKit
import SwiftUI
import NetworkCore
import YerAcCore

@MainActor final class NetworkPromptWindow {
    private let controller:NetworkController
    private let window:NSPanel
    /// Screen Y of the panel's top edge; kept fixed when the card changes height.
    private var top:CGFloat=0
    init(controller:NetworkController){
        self.controller=controller
        let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:420,height:200),styleMask:[.titled,.fullSizeContentView,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="Yer Aç";panel.titlebarAppearsTransparent=true;panel.isReleasedWhenClosed=false
        panel.level = .floating;panel.isFloatingPanel=true;panel.becomesKeyOnlyIfNeeded=true;panel.hidesOnDeactivate=false;panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        // One hosting controller for the panel's lifetime: the card's @State survives queue changes and resets only per prompt id.
        let hosting=NSHostingController(rootView:NetworkPromptPanel(controller:controller));hosting.sizingOptions=[.preferredContentSize]
        panel.contentViewController=hosting
        window=panel
        NotificationCenter.default.addObserver(forName:NSWindow.didResizeNotification,object:panel,queue:.main){[weak self] _ in MainActor.assumeIsolated{self?.keepTopEdge()}}
    }
    func show(_ prompt:NetworkPrompt?){
        guard prompt != nil else{window.orderOut(nil);return}
        // Already on screen: the hosted view updates itself; moving the panel would look like a new window.
        guard !window.isVisible else{return}
        let visible=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800),size=window.frame.size
        top=visible.maxY-20
        window.setFrameOrigin(NSPoint(x:visible.maxX-size.width-20,y:top-size.height))
        // Never steal focus: a keystroke meant for another app must not answer the prompt.
        window.orderFrontRegardless()
    }
    private func keepTopEdge(){
        guard window.isVisible else{return}
        let frame=window.frame
        guard abs(frame.maxY-top)>0.5 else{return}
        window.setFrameOrigin(NSPoint(x:frame.minX,y:top-frame.height))
    }
}

/// Root of the stable panel: shows the first queued prompt; the id keeps each card's state per prompt.
struct NetworkPromptPanel:View {
    @ObservedObject var controller:NetworkController
    var body:some View{
        Group{
            if let prompt=controller.prompts.first{NetworkPromptView(controller:controller,prompt:prompt).id(prompt.id)}
            else{Color.clear.frame(width:420,height:1)}
        }
    }
}

struct NetworkPromptView:View {
    @ObservedObject var controller:NetworkController
    let prompt:NetworkPrompt
    @State private var duration=NetworkPromptDuration.once
    @State private var scope=NetworkPromptScope.host
    private var target:String{prompt.host+(prompt.port.map{":\($0)"} ?? "")}
    private var categoryTitle:String{
        switch NetworkKnowledge.category(for:prompt.host){
        case .apple:return L("Apple hizmeti")
        case .google:return L("Google hizmeti")
        case .microsoft:return L("Microsoft hizmeti")
        case .cdn:return L("İçerik dağıtım ağı (CDN)")
        case .analytics:return L("Analitik / kullanım ölçümü")
        case .advertising:return L("Reklam")
        case .update:return L("Güncelleme")
        case .social:return L("Sosyal medya")
        case .messaging:return L("Mesajlaşma")
        case .developer:return L("Geliştirici hizmeti")
        case .unknown:return L("Bilinmeyen hedef")
        }
    }
    var body:some View{
        // Re-renders each second so the countdown and the expired state stay current.
        TimelineView(.periodic(from:.now,by:1)){_ in card}
    }
    private var card:some View{
        let expired=controller.isExpired(prompt)
        // An expired prompt has no "once" choice: its connection is already allowed, so the answer is for later connections.
        let effective=expired && duration == .once ? NetworkPromptDuration.forever:duration
        let choice=Binding(get:{effective},set:{duration=$0})
        let sameApp=controller.prompts.filter{$0.id != prompt.id && $0.app.id == prompt.app.id}
        let left=max(0,Int(ceil(prompt.deadline.timeIntervalSinceNow)))
        return VStack(alignment:.leading,spacing:14){
            HStack(alignment:.top,spacing:12){
                NetworkAppIcon(app:prompt.app,size:44)
                VStack(alignment:.leading,spacing:5){
                    Text(prompt.app.name).font(.title3.bold()).lineLimit(1)
                    Text(L("Bağlanmak istiyor:")).font(.caption).foregroundStyle(.secondary)
                    Text(target).font(.system(size:13,design:.monospaced)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    if !sameApp.isEmpty{
                        VStack(alignment:.leading,spacing:1){
                            Text(L("Bu uygulamadan %ld istek daha",sameApp.count)).font(.caption2).foregroundStyle(.secondary)
                            Text(sameApp.prefix(3).map(\.host).joined(separator:", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                        }
                    }
                    Text(categoryTitle).font(.caption2.weight(.semibold)).foregroundStyle(NetworkTheme.accent).padding(.horizontal,8).padding(.vertical,3).background(NetworkTheme.accent.opacity(0.12),in:Capsule())
                }
            }
            if expired{Text(L("Süre doldu; bu bağlantıya izin verildi. Sonraki bağlantılar için karar verebilirsin.")).font(.caption).foregroundStyle(.secondary)}
            else{Text(L("Yanıt verilmezse %ld sn içinde izin verilecek.",left)).font(.caption).foregroundStyle(.secondary).monospacedDigit()}
            Picker(L("İzin süresi"),selection:choice){Text(L("Bir kez")).tag(NetworkPromptDuration.once).disabled(expired);Text(L("10 dakika")).tag(NetworkPromptDuration.tenMinutes);Text(L("Her zaman")).tag(NetworkPromptDuration.forever)}.pickerStyle(.segmented).labelsHidden()
            Picker(L("İzin kapsamı"),selection:$scope){Text(L("Yalnız bu hedef")).tag(NetworkPromptScope.host);Text(L("Tüm bağlantılar")).tag(NetworkPromptScope.app)}.pickerStyle(.segmented).labelsHidden()
            if controller.prompts.count>1{
                HStack{
                    Text(L("+%ld bekleyen istek",controller.prompts.count-1)).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Tümünü kapat")){controller.dismissAll()}.buttonStyle(.link).controlSize(.small)
                }
            }
            HStack{
                Button(L("Engelle"),role:.destructive){controller.answer(prompt,action:.block,duration:effective,scope:scope)}
                Spacer()
                Button(L("Kapat")){controller.dismiss(prompt)}
                Button(L("İzin ver")){controller.answer(prompt,action:.allow,duration:effective,scope:scope)}.buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width:420)
    }
}
