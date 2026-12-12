import AppKit
import Combine
import FanIPC
import ServiceManagement
import YerAcCore

@MainActor final class FanController:ObservableObject {
    @Published private(set) var state=FanControlState()
    @Published private(set) var status:SMAppService.Status = .notRegistered
    @Published private(set) var working=false
    @Published private(set) var synchronized=false
    @Published var error:String?
    private let service=SMAppService.daemon(plistName:FanService.plist)
    private var connection:NSXPCConnection?
    private var pulsePending=false
    private var generation=UUID()
    private var pulseStarted=Date.distantPast
    var active:Bool {state.mode != .system || state.resetPending}
    var needsHelperRefresh:Bool {synchronized && state.protocolVersion != 2}
    var ready:Bool {status == .enabled && synchronized && !needsHelperRefresh}
    var installed:Bool {
        let path=Bundle.main.bundleURL
        return path.isWithin(URL(fileURLWithPath:"/Applications")) || path.isWithin(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
    }
    var canEnable:Bool {installed && FanService.team() != nil}
    func refresh(){status=service.status;if status == .enabled,!working{request(probe:true)}}
    func enable(){
        guard canEnable,!working else{return}
        do{try service.register();error=nil}catch{self.error=error.localizedDescription}
        refresh()
    }
    func openApproval(){SMAppService.openSystemSettingsLoginItems()}
    private func connect()->NSXPCConnection? {
        guard status == .enabled,let team=FanService.team() else{return nil}
        if let connection{return connection}
        let c=NSXPCConnection(machServiceName:FanService.label,options:.privileged)
        c.remoteObjectInterface=NSXPCInterface(with:FanControlIPC.self)
        c.setCodeSigningRequirement(FanService.requirement(identifier:FanService.helperIdentifier,team:team))
        c.invalidationHandler={[weak self,weak c] in Task{@MainActor in
            guard let self,self.connection === c else{return}
            self.connection=nil;self.pulsePending=false;self.synchronized=false
            if self.active{self.error=L("Fan yardımcısıyla bağlantı kesildi; sistem moduna dönüş gözcüsü devrede.")}
        }}
        c.interruptionHandler={[weak self] in Task{@MainActor in self?.connection?.invalidate()}}
        c.resume();connection=c;return c
    }
    private func request(mode:FanControlMode?=nil,targets:[FanTarget]?=nil,release:Bool=false,probe:Bool=false,completion:((Bool)->Void)?=nil){
        guard let c=connect() else{error=L("Fan yardımcısı yanıt vermedi; donanım kontrolünü yeniden dene.");completion?(false);return}
        let id=UUID();generation=id;working=true
        var finished=false
        let finish:(Data?)->Void={ [weak self] data in Task{@MainActor in
            guard let self,self.generation==id,!finished else{return};finished=true;self.working=false
            if let data,let value=try? JSONDecoder().decode(FanControlState.self,from:data){
                self.state=value;self.synchronized=true;self.error=value.error
                completion?(value.error==nil && !value.resetPending)
            }else{self.error=L("Fan yardımcısı yanıt vermedi; donanım kontrolünü yeniden dene.");completion?(false)}
        }}
        guard let proxy=c.remoteObjectProxyWithErrorHandler({_ in finish(nil)}) as? FanControlIPC else{finish(nil);return}
        if probe{proxy.heartbeat{finish($0)}}
        else if release{proxy.releaseControl{finish($0)}}
        else if let targets,let data=try? JSONEncoder().encode(targets){proxy.setManual(data){finish($0)}}
        else if let mode{proxy.setMode(mode.rawValue){finish($0)}}
        else{finish(nil)}
        Task{try? await Task.sleep(for:.seconds(8));finish(nil)}
    }
    func select(_ mode:FanControlMode){guard ready,!working else{return};request(mode:mode)}
    func setManual(_ targets:[FanTarget]){guard ready,!working else{return};request(targets:targets)}
    func release(completion:@escaping(Bool)->Void){request(release:true,completion:completion)}
    private func unregister()throws {try service.unregister();connection?.invalidate();connection=nil;synchronized=false}
    func disable(){
        guard !working else{return}
        release{[weak self] success in
            guard let self,success else{return}
            do{try self.unregister();self.error=nil}catch{self.error=error.localizedDescription}
            self.refresh()
        }
    }
    func refreshHelper(){
        guard canEnable,!working else{return}
        release{[weak self] success in
            guard let self,success else{return}
            do{try self.unregister();try self.service.register();self.error=nil}catch{self.error=error.localizedDescription}
            self.refresh()
        }
    }
    func pulse(){
        guard active else{return}
        if pulsePending {
            if Date().timeIntervalSince(pulseStarted)>5{connection?.invalidate();pulsePending=false}
            return
        }
        guard !working,let c=connect(),let proxy=c.remoteObjectProxyWithErrorHandler({[weak self] _ in Task{@MainActor in self?.pulsePending=false}}) as? FanControlIPC else{return}
        pulsePending=true;pulseStarted=Date()
        proxy.heartbeat{[weak self] data in Task{@MainActor in
            guard let self else{return};self.pulsePending=false
            if let state=try? JSONDecoder().decode(FanControlState.self,from:data){self.state=state;self.error=state.error;self.synchronized=true}
        }}
    }
}
