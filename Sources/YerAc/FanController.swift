import AppKit
import Combine
import FanIPC
import ServiceManagement
import YerAcCore

@MainActor final class FanController:ObservableObject {
    @Published private(set) var state=FanControlState()
    @Published private(set) var status:SMAppService.Status = .notRegistered
    @Published private(set) var working=false
    @Published var error:String?
    private let service=SMAppService.daemon(plistName:FanService.plist)
    private var connection:NSXPCConnection?
    private var pulsePending=false
    private var generation=UUID()
    private var pulseStarted=Date.distantPast
    var active:Bool {state.mode != .system || state.resetPending}
    var installed:Bool {
        let path=Bundle.main.bundleURL
        return path.isWithin(URL(fileURLWithPath:"/Applications")) || path.isWithin(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
    }
    var canEnable:Bool {installed && FanService.team() != nil}
    func refresh(){status=service.status}
    func enable() {
        guard canEnable,!working else{return}
        do{try service.register();error=nil}catch{self.error=error.localizedDescription}
        refresh()
    }
    func openApproval(){SMAppService.openSystemSettingsLoginItems()}
    private func connect() -> NSXPCConnection? {
        guard status == .enabled,let team=FanService.team() else{return nil}
        if let connection{return connection}
        let c=NSXPCConnection(machServiceName:FanService.label,options:.privileged)
        c.remoteObjectInterface=NSXPCInterface(with:FanControlIPC.self)
        c.setCodeSigningRequirement(FanService.requirement(identifier:FanService.helperIdentifier,team:team))
        c.invalidationHandler={[weak self] in Task{@MainActor in
            self?.connection=nil;self?.pulsePending=false
            if self?.active==true {self?.error=L("Fan yardımcısıyla bağlantı kesildi; sistem moduna dönüş gözcüsü devrede.")}
        }}
        c.interruptionHandler={[weak self] in Task{@MainActor in self?.connection?.invalidate()}}
        c.resume();connection=c;return c
    }
    private func request(mode:FanControlMode?,release:Bool=false,completion:((Bool)->Void)?=nil) {
        guard let c=connect() else{completion?(false);return}
        let id=UUID();generation=id;working=true
        var finished=false
        let finish:(Data?)->Void={ [weak self] data in Task{@MainActor in
            guard let self,self.generation==id,!finished else{return};finished=true;self.working=false
            if let data,let value=try? JSONDecoder().decode(FanControlState.self,from:data) {
                self.state=value;self.error=value.error;completion?(value.error==nil && !value.resetPending)
            }else{self.error=L("Fan yardımcısı yanıt vermedi; donanım kontrolünü yeniden dene.");completion?(false)}
        }}
        guard let proxy=c.remoteObjectProxyWithErrorHandler({_ in finish(nil)}) as? FanControlIPC else{finish(nil);return}
        if release{proxy.releaseControl{finish($0)}}else if let mode{proxy.setMode(mode.rawValue){finish($0)}}
        Task{try? await Task.sleep(for:.seconds(4));finish(nil)}
    }
    func select(_ mode:FanControlMode){guard !working else{return};request(mode:mode)}
    func release(completion:@escaping(Bool)->Void){request(mode:nil,release:true,completion:completion)}
    func disable(){
        guard !working else{return}
        release{[weak self] success in
            guard let self,success else{return}
            do{try self.service.unregister();self.connection?.invalidate();self.connection=nil;self.error=nil}catch{self.error=error.localizedDescription}
            self.refresh()
        }
    }
    func pulse() {
        guard active else{return}
        if pulsePending {
            if Date().timeIntervalSince(pulseStarted)>5 {connection?.invalidate();pulsePending=false}
            return
        }
        guard !working,let c=connect(),let proxy=c.remoteObjectProxyWithErrorHandler({[weak self] _ in Task{@MainActor in self?.pulsePending=false}}) as? FanControlIPC else{return}
        pulsePending=true;pulseStarted=Date()
        proxy.heartbeat{[weak self] data in Task{@MainActor in
            guard let self else{return};self.pulsePending=false
            if let state=try? JSONDecoder().decode(FanControlState.self,from:data){self.state=state;self.error=state.error}
        }}
    }
}
