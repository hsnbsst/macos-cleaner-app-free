import AppKit
import SwiftUI
import NetworkExtension
import SystemExtensions
import NetworkCore
import FanIPC
import YerAcCore

@MainActor final class NetworkController:NSObject,ObservableObject,OSSystemExtensionRequestDelegate {
    @Published var workspaceVisible=false
    @Published var traffic:[NetworkTrafficPoint]=[]
    @Published var rates:NetworkReading?
    @Published var lastFailure:String?
    var openWorkspace:(()->Void)?
    var trafficChanged:(()->Void)?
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
    private var connection:NSXPCConnection?
    private var pending:UUID?
    private var lastHistory=Date.distantPast
    private let uid=UInt32(geteuid())
    override init(){
        super.init()
        if let data=UserDefaults.standard.data(forKey:"networkPolicy"),data.count<=256_000,let saved=try? JSONDecoder().decode(NetworkPolicy.self,from:data){
            try? policy.replace(uid:uid,rules:saved.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())},paused:saved.pausedUsers[uid] ?? true)
        }
        if let data=UserDefaults.standard.data(forKey:"networkHistory"),data.count<=1_500_000,let saved=try? JSONDecoder().decode([NetworkEvent].self,from:data){events=Array(saved.filter{$0.app.uid==uid && $0.date>Date().addingTimeInterval(-86400)}.suffix(2000));if let pruned=try? JSONEncoder().encode(events),pruned != data{UserDefaults.standard.set(pruned,forKey:"networkHistory")}}
    }
    var paused:Bool{policy.pausedUsers[uid] ?? true}
    var rules:[NetworkRule]{policy.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())}}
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
                if value{self.lastFailure=nil;self.refresh()}else{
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
            c.invalidationHandler={[weak self] in Task{@MainActor in guard let self,self.connectionID==id else{return};self.connectionID=nil;self.connection=nil;self.connected=false}}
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
            if let error=snapshot.error{self.status=error;return}
            self.connected=true;self.status=L("Ağ filtresi bağlı. Yalnız giden bağlantılar izlenir.")
            self.policy=snapshot.policy;UserDefaults.standard.set(try? JSONEncoder().encode(self.policy),forKey:"networkPolicy")
            if clear{self.events=[]}
            var merged=Dictionary(self.events.map{($0.id,$0)},uniquingKeysWith:{$1})
            for event in snapshot.events where event.app.uid==self.uid{merged[event.id]=event}
            self.events=Array(merged.values.filter{$0.date>Date().addingTimeInterval(-86400)}.sorted{$0.date<$1.date}.suffix(2000))
            if clear || Date().timeIntervalSince(self.lastHistory)>10 {
                if let data=try? JSONEncoder().encode(self.events),data.count<=1_500_000{if UserDefaults.standard.data(forKey:"networkHistory") != data{UserDefaults.standard.set(data,forKey:"networkHistory")}};self.lastHistory=Date()
            }
        }}
        if clear{remote.clearHistory(reply:reply)}else if let change,let data=try? JSONEncoder().encode(change){remote.configure(data,reply:reply)}else{remote.snapshot(reply:reply)}
        Task{try? await Task.sleep(for:.seconds(6));guard pending==id else{return};pending=nil;working=false;connectionFailed(L("Ağ filtresi yanıt vermedi. macOS uzantı ve filtre onayını kontrol et."))}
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
    private func save(_ rules:[NetworkRule],paused:Bool){
        guard !working,enabled else{return}
        var next=policy
        do{try next.replace(uid:uid,rules:rules,paused:paused)}catch{status=L("Ağ kuralı geçersiz veya kural sınırı aşıldı.");return}
        working=true;let manager=NEFilterManager.shared()
        manager.loadFromPreferences{[weak self] error in Task{@MainActor in
            guard let self else{return};if let error{self.fail(error);return}
            guard let config=manager.providerConfiguration else{self.working=false;return}
            self.configurationGraceUntil=Date().addingTimeInterval(8)
            config.vendorConfiguration=["policy":(try? JSONEncoder().encode(next)) ?? Data()];manager.providerConfiguration=config
            manager.saveToPreferences{[weak self] error in Task{@MainActor in
                guard let self else{return};self.working=false;if let error{self.fail(error);return}
                self.policy=next;UserDefaults.standard.set(try? JSONEncoder().encode(next),forKey:"networkPolicy")
                self.send(change:NetworkChange(rules:rules,paused:paused))
            }}
        }}
    }
    func pause(_ paused:Bool){save(rules,paused:paused)}
    func remove(_ rule:NetworkRule){save(rules.filter{$0.id != rule.id},paused:paused)}
    func set(app:NetworkApp,action:NetworkAction,temporary:Bool=false,host:String?=nil,port:Int?=nil){
        guard app.uid==uid,app.controllable else{return}
        var next=rules.filter{!($0.app.id==app.id && $0.host==host && $0.port==port && ($0.expires != nil)==temporary)}
        next.append(NetworkRule(app:app,action:action,host:host,port:port,expires:temporary ? Date().addingTimeInterval(600):nil))
        save(next,paused:false)
    }
    func clearHistory(){guard !working else{return};events=[];UserDefaults.standard.removeObject(forKey:"networkHistory");if enabled && connected{send(clear:true)}}
}

struct NetworkTrafficPoint:Identifiable {var id:Date{date};let date:Date,download:Double,upload:Double}
