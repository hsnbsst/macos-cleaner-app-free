import AppKit
import SwiftUI
import NetworkExtension
import SystemExtensions
import NetworkCore
import FanIPC
import YerAcCore

enum NetworkMode:Equatable {case monitor,silent,ask
    var badge:String{switch self{case .monitor:return L("Yalnız izle");case .silent:return L("Sessiz mod");case .ask:return L("Sor modu")}}
}
/// Receives prompts pushed by the network extension over the exported XPC interface.
final class NetworkPromptReceiver:NSObject,NetworkPromptIPC {
    private let handler:@Sendable (Data)->Void
    init(handler:@escaping @Sendable (Data)->Void){self.handler=handler}
    func prompt(_ data:Data){handler(data)}
}
@MainActor final class NetworkController:NSObject,ObservableObject,OSSystemExtensionRequestDelegate {
    @Published var workspaceVisible=false
    @Published var panelVisible=false
    @Published var prompts:[NetworkPrompt]=[]
    @Published var extensionVersion:Int?
    var showPrompt:((NetworkPrompt?)->Void)?
    private var registeredConnection:UUID?
    private var keepAlive:Timer?
    @Published var traffic:[NetworkTrafficPoint]=[]
    @Published var rates:NetworkReading?
    @Published var lastFailure:String?
    var openWorkspace:(()->Void)?
    var openControlPanel:(()->Void)?
    var trafficChanged:(()->Void)?
    var rulesChanged:(([NetworkRule])->Void)?
    var blocklist:(()->NetworkBlocklist)?
    private var pushedBlocklist:(connection:UUID?,count:Int,name:String)?
    private let trafficMonitor=SystemMonitor()
    private let trafficQueue=DispatchQueue(label:"com.kustasoft.yerac.traffic",qos:.utility)
    private var samplingTraffic=false
    private var configurationGeneration=UUID()
    private var desiredEnabled=false
    private var activationPending=false
    private var connectionID:UUID?
    private var configurationGraceUntil=Date.distantPast
    @Published var enabled=false
    @Published var connected=false
    @Published var working=false
    @Published var status=""
    @Published var policy=NetworkPolicy()
    @Published var events:[NetworkEvent]=[]
    @Published private(set) var ledger=NetworkTrafficLedger()
    private var lastLedgerSave=Date.distantPast
    @Published var reviewLog=NetworkReviewLog(){didSet{if let data=try? JSONEncoder().encode(reviewLog),data.count<=1_000_000{UserDefaults.standard.set(data,forKey:"networkReviewLog")}}}
    private var connection:NSXPCConnection?
    private var pending:UUID?
    private var lastHistory=Date.distantPast
    private var ledgerURL:URL{FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Yer Aç",isDirectory:true).appendingPathComponent("network-traffic.json")}
    private let uid=UInt32(geteuid())
    override init(){
        super.init()
        if let data=UserDefaults.standard.data(forKey:"networkPolicy"),data.count<=256_000,let saved=try? JSONDecoder().decode(NetworkPolicy.self,from:data){
            try? policy.replace(uid:uid,rules:saved.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())},paused:saved.pausedUsers[uid] ?? true)
        }
        if let data=UserDefaults.standard.data(forKey:"networkReviewLog"),data.count<=1_000_000,let saved=try? JSONDecoder().decode(NetworkReviewLog.self,from:data){reviewLog=saved}
        if let size=(try? FileManager.default.attributesOfItem(atPath:ledgerURL.path))?[.size] as? Int,size<=5_000_000,let data=try? Data(contentsOf:ledgerURL),let saved=try? JSONDecoder().decode(NetworkTrafficLedger.self,from:data){ledger=saved}
        NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main){[weak self] _ in MainActor.assumeIsolated{self?.saveLedger(force:true)}}
        if let data=UserDefaults.standard.data(forKey:"networkHistory"),data.count<=1_500_000,let saved=try? JSONDecoder().decode([NetworkEvent].self,from:data){events=Array(saved.filter{$0.app.uid==uid && $0.date>Date().addingTimeInterval(-86400)}.suffix(2000));if let pruned=try? JSONEncoder().encode(events),pruned != data{UserDefaults.standard.set(pruned,forKey:"networkHistory")}}
        keepAlive=Timer.scheduledTimer(withTimeInterval:4,repeats:true){[weak self] _ in Task{@MainActor in self?.keepAliveTick()}}
    }
    var paused:Bool{policy.pausedUsers[uid] ?? true}
    var mode:NetworkMode{paused ? .monitor:(policy.askUsers[uid]==true ? .ask:.silent)}
    func setMode(_ mode:NetworkMode){
        switch mode{
        case .monitor:save(rules,paused:true,ask:false);clearPrompts()
        case .silent:save(rules,paused:false,ask:false);clearPrompts()
        case .ask:
            if (extensionVersion ?? 0) < NetworkService.protocolVersion{status=L("Sor modu için ağ uzantısını güncelle: filtreyi kapatıp yeniden etkinleştir.")}
            else{save(rules,paused:false,ask:true)}
        }
    }
    private func clearPrompts(){guard !prompts.isEmpty else{return};prompts=[];showPrompt?(nil)}
    func receivePrompt(_ data:Data){
        guard data.count<=64_000,mode == .ask,let prompt=try? JSONDecoder().decode(NetworkPrompt.self,from:data),prompt.app.uid==uid,prompt.deadline>Date(),!prompts.contains(where:{$0.id==prompt.id}) else{return}
        prompts.append(prompt)
        // The displayed prompt stays first; queued prompts of the same app come next, then the rest, each by creation time.
        if let head=prompts.first{
            let rest=prompts.dropFirst()
            prompts=[head]+rest.filter{$0.app.id == head.app.id}.sorted{$0.created<$1.created}+rest.filter{$0.app.id != head.app.id}.sorted{$0.created<$1.created}
        }
        // Over the cap: drop the oldest expired prompt first, then the oldest.
        while prompts.count>32{
            if let index=prompts.firstIndex(where:{isExpired($0)}){prompts.remove(at:index)}else{prompts.removeFirst()}
        }
        showPrompt?(prompts.first)
    }
    private func keepAliveTick(){
        guard enabled,mode == .ask,!working else{return}
        if !connected || registeredConnection != connectionID{refresh()}
    }
    private func ensurePromptRegistration(){
        guard enabled,mode == .ask,(extensionVersion ?? 0) >= NetworkService.protocolVersion,let remote=remote(),registeredConnection != connectionID else{return}
        registeredConnection=connectionID
        remote.registerPrompts{_ in}
    }
    func isExpired(_ p:NetworkPrompt)->Bool{p.deadline<=Date()}
    /// Closes one card without a decision; an active flow is allowed by the extension at its timeout.
    func dismiss(_ prompt:NetworkPrompt){prompts.removeAll{$0.id==prompt.id};showPrompt?(prompts.first)}
    func dismissAll(){clearPrompts()}
    func answer(_ prompt:NetworkPrompt,action:NetworkAction,duration:NetworkPromptDuration,scope:NetworkPromptScope){
        // Scope app covers every queued prompt of the app; a host rule (not once) covers the same app and host.
        let related=prompts.filter{p in p.id != prompt.id && p.app.id == prompt.app.id && (scope == .app || (duration != .once && p.host == prompt.host))}
        let ids=Set(related.map(\.id)+[prompt.id])
        prompts.removeAll{ids.contains($0.id)}
        for p in [prompt]+related where !isExpired(p){
            if let data=try? JSONEncoder().encode(NetworkPromptDecision(promptID:p.id,action:action,duration:duration,scope:scope)){remote()?.answer(data){_ in}}
        }
        if duration != .once{set(app:prompt.app,action:action,temporary:duration == .tenMinutes,host:scope == .host ? prompt.host:nil)}
        showPrompt?(prompts.first)
    }
    var rules:[NetworkRule]{policy.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())}}
    var pendingReview:[NetworkReviewItem]{NetworkReview.pending(events:events,rules:rules,log:reviewLog,uid:uid)}
    func markReviewed(_ item:NetworkReviewItem){reviewLog.markSeen(item.hosts.map{NetworkReviewKey(appID:item.app.id,host:$0)})}
    func markAllReviewed(){reviewLog.markSeen(pendingReview.flatMap{item in item.hosts.map{NetworkReviewKey(appID:item.app.id,host:$0)}})}
    func allowReviewed(_ item:NetworkReviewItem){guard enabled,connected,!working else{return};set(app:item.app,action:.allow);markReviewed(item)}
    func blockReviewed(_ item:NetworkReviewItem){guard enabled,connected,!working else{return};set(app:item.app,action:.block);markReviewed(item)}
    func activate(){
        guard !working else{return}
        guard Bundle.main.bundleURL.path.hasPrefix("/Applications/") else{status=L("Ağ uzantısı için Yer Aç’ı /Applications klasörüne taşı.");return}
        activationPending=true;working=true;status=L("macOS ağ uzantısı onayı bekleniyor…")
        let request=OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier:NetworkService.identifier,queue:.main);request.delegate=self
        OSSystemExtensionManager.shared.submitRequest(request)
    }
    nonisolated func requestNeedsUserApproval(_ request:OSSystemExtensionRequest){Task{@MainActor in working=false;status=L("Sistem Ayarları → Genel → Giriş Öğeleri ve Uzantılar bölümünde Yer Aç ağ uzantısını onayla, ardından Etkinleştir’e yeniden bas.")}}
    nonisolated func request(_ request:OSSystemExtensionRequest,actionForReplacingExtension existing:OSSystemExtensionProperties,withExtension ext:OSSystemExtensionProperties)->OSSystemExtensionRequest.ReplacementAction{.replace}
    nonisolated func request(_ request:OSSystemExtensionRequest,didFinishWithResult result:OSSystemExtensionRequest.Result){Task{@MainActor in
        working=false
        guard activationPending else{return};activationPending=false
        if result == .completed{setEnabled(true)}else{status=L("Ağ uzantısı değişikliği için Mac’i yeniden başlat.")}
    }}
    nonisolated func request(_ request:OSSystemExtensionRequest,didFailWithError error:Error){Task{@MainActor in working=false;status=error.localizedDescription}}
    func setEnabled(_ value:Bool,reason:String?=nil){
        guard !value || !working else{return}
        let generation=UUID();configurationGeneration=generation;desiredEnabled=value
        if !value{activationPending=false;pending=nil;connected=false;connectionID=nil;connection?.invalidate();connection=nil}
        working=true
        let manager=NEFilterManager.shared()
        manager.loadFromPreferences{[weak self] error in Task{@MainActor in
            guard let self,self.configurationGeneration==generation else{return};if let error{self.fail(error);return}
            if value {
                let config=NEFilterProviderConfiguration();config.filterSockets=true;config.filterPackets=false
                config.filterDataProviderBundleIdentifier=NetworkService.identifier
                config.vendorConfiguration=["policy":(try? JSONEncoder().encode(self.policy)) ?? Data()]
                manager.providerConfiguration=config;manager.localizedDescription="Yer Aç · KustaSoft"
            }
            manager.isEnabled=value
            manager.saveToPreferences{[weak self] error in Task{@MainActor in
                guard let self else{return}
                guard self.configurationGeneration==generation else{if !self.desiredEnabled{self.setEnabled(false)};return}
                self.working=false
                if let error{self.fail(error);return}
                self.enabled=value;self.status=value ? L("Filtre açılıyor; macOS bağlantı filtresi onayını tamamla."):L("Ağ filtresi kapalı.")
                if value{self.lastFailure=nil;self.configurationGraceUntil=Date().addingTimeInterval(15);self.refresh()}else{
                    self.connected=false
                    if let reason{self.lastFailure=reason;self.status=L("Filtre yanıt vermediği için bağlantıyı korumak üzere otomatik kapatıldı.")}
                }
            }}
        }}
    }
    private func fail(_ error:Error){working=false;status=error.localizedDescription;connected=false}
    func refresh(){
        guard !working else{return}
        let manager=NEFilterManager.shared()
        manager.loadFromPreferences{[weak self] error in Task{@MainActor in
            guard let self,!self.working else{return}
            if let error{self.status=error.localizedDescription;return}
            self.enabled=manager.isEnabled
            guard manager.isEnabled else{self.connected=false;return}
            self.send()
        }}
    }
    private func remote()->NetworkControlIPC? {
        if connection==nil {
            guard let team=FanService.team() else{status=L("Ağ filtresi için Developer ID imzalı sürüm gerekli.");return nil}
            let id=UUID();connectionID=id
            let c=NSXPCConnection(machServiceName:NetworkService.machName(team),options:.privileged)
            c.setCodeSigningRequirement(FanService.requirement(identifier:NetworkService.identifier,team:team))
            c.remoteObjectInterface=NSXPCInterface(with:NetworkControlIPC.self)
            c.exportedInterface=NSXPCInterface(with:NetworkPromptIPC.self)
            c.exportedObject=NetworkPromptReceiver{[weak self] data in Task{@MainActor in self?.receivePrompt(data)}}
            c.invalidationHandler={[weak self] in Task{@MainActor in guard let self,self.connectionID==id else{return};self.connectionID=nil;self.connection=nil;self.connected=false;self.registeredConnection=nil;self.pushedBlocklist=nil}}
            c.resume();connection=c
        }
        let id=connectionID
        return connection?.remoteObjectProxyWithErrorHandler{[weak self] error in Task{@MainActor in guard let self,self.connectionID==id else{return};self.connectionFailed(error.localizedDescription)}} as? NetworkControlIPC
    }
    private func send(change:NetworkChange?=nil,clear:Bool=false){
        guard !working,let remote=remote() else{return};working=true;let id=UUID();pending=id
        let reply:(Data)->Void={[weak self] data in Task{@MainActor in
            guard let self,self.pending==id else{return};self.pending=nil;self.working=false
            guard data.count<=1_500_000,let snapshot=try? JSONDecoder().decode(NetworkSnapshot.self,from:data) else{self.connectionFailed(L("Ağ filtresi yanıtı doğrulanamadı."));return}
            self.extensionVersion=snapshot.version
            if let error=snapshot.error{self.status=error;return}
            self.connected=true;self.lastFailure=nil;self.status=L("Ağ filtresi bağlı. Giden ve gelen bağlantılar izlenir.")
            self.policy=snapshot.policy;UserDefaults.standard.set(try? JSONEncoder().encode(self.policy),forKey:"networkPolicy");self.rulesChanged?(self.rules)
            if clear{self.events=[]}
            var merged=Dictionary(self.events.map{($0.id,$0)},uniquingKeysWith:{$1})
            for event in snapshot.events where event.app.uid==self.uid{merged[event.id]=event}
            self.events=Array(merged.values.filter{$0.date>Date().addingTimeInterval(-86400)}.sorted{$0.date<$1.date}.suffix(2000))
            if self.ledger.record(self.events){self.saveLedger(force:false)}
            if clear || Date().timeIntervalSince(self.lastHistory)>10 {
                if let data=try? JSONEncoder().encode(self.events),data.count<=1_500_000{if UserDefaults.standard.data(forKey:"networkHistory") != data{UserDefaults.standard.set(data,forKey:"networkHistory")}};self.lastHistory=Date()
            }
            self.ensurePromptRegistration()
            self.pushBlocklist()
        }}
        if clear{remote.clearHistory(reply:reply)}else if let change,let data=try? JSONEncoder().encode(change){remote.configure(data,reply:reply)}else{remote.snapshot(reply:reply)}
        Task{try? await Task.sleep(for:.seconds(6));guard pending==id else{return};pending=nil;working=false;connectionFailed(L("Ağ filtresi yanıt vermedi. macOS uzantı ve filtre onayını kontrol et."))}
    }
    /// Sends the merged blocklist to the extension; skipped when the same list was already pushed on this connection.
    func pushBlocklist(force:Bool=false){
        guard enabled,connected,(extensionVersion ?? 0) >= NetworkService.protocolVersion,let list=blocklist?() else{return}
        if !force,let pushed=pushedBlocklist,pushed.connection==connectionID,pushed.count==list.count,pushed.name==list.name{return}
        guard let data=try? JSONEncoder().encode(list) else{return}
        remote()?.setBlocklist(data){_ in}
        pushedBlocklist=(connectionID,list.count,list.name)
    }
    private func connectionFailed(_ message:String){
        pending=nil;working=false;connected=false;status=message;lastFailure=message
        if enabled{
            if Date()<configurationGraceUntil{connectionID=nil;connection?.invalidate();connection=nil;status=L("Ağ kuralları güncelleniyor…")}
            else{setEnabled(false,reason:message)}
        }
    }
    func sampleTraffic(){
        guard !samplingTraffic else{return};samplingTraffic=true
        if let last=traffic.last,Date().timeIntervalSince(last.date)>15{rates=nil;traffic=[]}
        let monitor=trafficMonitor
        trafficQueue.async{[weak self] in
            let sample=monitor.sample(includeProcesses:false,includeHardware:false)
            Task{@MainActor [weak self] in
                guard let self else{return};self.samplingTraffic=false
                guard let rate=sample.network else{return}
                self.rates=rate;self.traffic=Array((self.traffic+[NetworkTrafficPoint(date:sample.sampledAt,download:rate.download,upload:rate.upload)]).suffix(120));self.trafficChanged?()
            }
        }
    }
    @discardableResult private func save(_ rules:[NetworkRule],paused:Bool,ask:Bool?=nil)->Bool{
        guard !working,enabled else{return false}
        let ask=ask ?? (policy.askUsers[uid] ?? false)
        var next=policy
        do{try next.replace(uid:uid,rules:rules,paused:paused,ask:ask)}catch{status=L("Ağ kuralı geçersiz veya kural sınırı aşıldı.");return false}
        working=true;let manager=NEFilterManager.shared()
        manager.loadFromPreferences{[weak self] error in Task{@MainActor in
            guard let self else{return};if let error{self.fail(error);return}
            guard let config=manager.providerConfiguration else{self.working=false;return}
            self.configurationGraceUntil=Date().addingTimeInterval(8)
            config.vendorConfiguration=["policy":(try? JSONEncoder().encode(next)) ?? Data()];manager.providerConfiguration=config
            manager.saveToPreferences{[weak self] error in Task{@MainActor in
                guard let self else{return};self.working=false;if let error{self.fail(error);return}
                self.policy=next;UserDefaults.standard.set(try? JSONEncoder().encode(next),forKey:"networkPolicy");self.rulesChanged?(self.rules)
                self.send(change:NetworkChange(rules:rules,paused:paused,ask:ask))
            }}
        }}
        return true
    }
    /// Replaces the permanent rules with a profile's rules; temporary rules are kept.
    func applyProfileRules(_ profileRules:[NetworkRule])->Bool{
        guard enabled,connected,!working else{status=L("Profil değiştirmek için filtre açık ve bağlı olmalı.");return false}
        let temporary=rules.filter{$0.expires != nil}
        return save(profileRules.filter{$0.expires==nil}+temporary,paused:paused)
    }
    func pause(_ paused:Bool){save(rules,paused:paused)}
    func remove(_ rule:NetworkRule){save(rules.filter{$0.id != rule.id},paused:paused)}
    func set(app:NetworkApp,action:NetworkAction,temporary:Bool=false,host:String?=nil,port:Int?=nil,direction:NetworkDirection = .outbound){
        guard app.uid==uid,app.controllable else{return}
        var next=rules.filter{!($0.app.id==app.id && $0.host==host && $0.port==port && ($0.expires != nil)==temporary && $0.direction==direction)}
        next.append(NetworkRule(app:app,action:action,host:host,port:port,expires:temporary ? Date().addingTimeInterval(600):nil,direction:direction))
        save(next,paused:false)
    }
    func clearHistory(){guard !working else{return};events=[];UserDefaults.standard.removeObject(forKey:"networkHistory");if enabled && connected{send(clear:true)}}
    private func saveLedger(force:Bool){
        guard force || Date().timeIntervalSince(lastLedgerSave)>60 else{return};lastLedgerSave=Date()
        let url=ledgerURL
        do{
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(ledger).write(to:url,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        }catch{}
    }
    func clearLedger(){ledger=NetworkTrafficLedger();saveLedger(force:true)}
    func exportRules()->Data?{try? NetworkRuleTransfer.export(rules)}
    func importRules(_ data:Data){
        guard enabled,connected,!working else{status=L("Kuralları içe aktarmak için filtre açık ve bağlı olmalı.");return}
        do{
            let result=try NetworkRuleTransfer.importRules(data,into:rules,uid:uid)
            save(result.rules,paused:paused);status=L("%ld kural eklendi, %ld atlandı.",result.added,result.skipped)
        }catch{status=L("Kural dosyası okunamadı veya geçersiz.")}
    }
}

struct NetworkTrafficPoint:Identifiable {var id:Date{date};let date:Date,download:Double,upload:Double}
