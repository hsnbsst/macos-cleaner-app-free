import Foundation
import Darwin
import IOKit
import IOKit.pwr_mgt
import FanIPC
import YerAcCore
import CSMC
import SystemConfiguration

// Fixed root-owned journal; no user-supplied paths or credentials enter this service.
private let journal=URL(fileURLWithPath:"/private/var/run/com.kustasoft.yerac.fans.json")
private func recover() throws -> Set<Int> {
    var s=stat()
    if lstat(journal.path,&s) != 0 {if errno==ENOENT{return []};throw HardwareError.reset}
    guard s.st_uid==0,s.st_mode & UInt16(S_IFMT)==S_IFREG,s.st_nlink==1,s.st_size<=128,
          let data=LocalFiles.read(journal,limit:128),let ids=try? JSONDecoder().decode([Int].self,from:data),ids.allSatisfy({(0..<6).contains($0)}) else{throw HardwareError.reset}
    return Set(ids)
}
private func persist(_ ids:Set<Int>) throws {
    if ids.isEmpty {
        if FileManager.default.fileExists(atPath:journal.path){try FileManager.default.removeItem(at:journal)}
    }else{
        try JSONEncoder().encode(ids.sorted()).write(to:journal,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:journal.path)
    }
}
private final class Controller:NSObject,NSXPCListenerDelegate {
    let queue=DispatchQueue(label:"com.kustasoft.yerac.fans.hardware")
    let engine:FanSafetyEngine
    let timer:DispatchSourceTimer
    var owner:UUID?
    var ownerUID:uid_t?
    var connections=0
    var lastClient=ProcessInfo.processInfo.systemUptime
    let hardware:IntelFanHardware
    init(recovering:Set<Int>) {
        hardware=IntelFanHardware(transport:SMCClient(),recovering:recovering,persist:persist)
        engine=FanSafetyEngine(hardware:hardware)
        timer=DispatchSource.makeTimerSource(queue:queue)
        super.init()
        try? engine.reset() // Recovery after helper crash, before accepting any request.
        timer.schedule(deadline:.now()+2,repeating:2)
        timer.setEventHandler{[weak self] in
            guard let self else{return}
            if let ownerUID=self.ownerUID,!Self.isConsoleUser(ownerUID) {try? self.engine.reset();self.owner=nil;self.ownerUID=nil}
            self.engine.tick()
            if self.connections==0 && self.engine.state.mode == .system && !self.engine.state.resetPending && ProcessInfo.processInfo.systemUptime-self.lastClient>30 {exit(0)}
        }
        timer.resume()
    }
    static func isConsoleUser(_ expected:uid_t)->Bool {
        var uid:uid_t=0,gid:gid_t=0
        return SCDynamicStoreCopyConsoleUser(nil,&uid,&gid) != nil && uid != 0 && uid==expected
    }
    func response(error:String?=nil)->Data {
        var state=engine.state;if let error{state.error=error}
        return (try? JSONEncoder().encode(state)) ?? Data()
    }
    func listener(_ listener:NSXPCListener,shouldAcceptNewConnection c:NSXPCConnection)->Bool {
        let uid=c.effectiveUserIdentifier
        guard Self.isConsoleUser(uid) else{return false}
        let id=UUID();let endpoint=Endpoint(controller:self,id:id,uid:uid)
        c.exportedInterface=NSXPCInterface(with:FanControlIPC.self);c.exportedObject=endpoint
        queue.async{self.connections+=1;self.lastClient=ProcessInfo.processInfo.systemUptime}
        c.invalidationHandler={[weak self] in self?.queue.async{[weak self] in
            guard let self else{return};self.connections=max(0,self.connections-1);self.lastClient=ProcessInfo.processInfo.systemUptime
            if self.owner==id {try? self.engine.reset();self.owner=nil;self.ownerUID=nil}
        }}
        c.resume();return true
    }
    func reset(){queue.sync{try? engine.reset();owner=nil;ownerUID=nil}}
}
private final class Endpoint:NSObject,FanControlIPC {
    let controller:Controller,id:UUID,uid:uid_t
    init(controller:Controller,id:UUID,uid:uid_t){self.controller=controller;self.id=id;self.uid=uid}
    func heartbeat(reply:@escaping(Data)->Void){controller.queue.async{
        if self.controller.owner==self.id,Controller.isConsoleUser(self.uid){self.controller.engine.heartbeat()}
        reply(self.controller.response())
    }}
    func setMode(_ raw:String,reply:@escaping(Data)->Void){controller.queue.async{
        guard Controller.isConsoleUser(self.uid),let mode=FanControlMode(rawValue:raw),self.controller.owner==nil || self.controller.owner==self.id else{reply(self.controller.response(error:HardwareError.conflict.localizedDescription));return}
        do{
            try self.controller.engine.setMode(mode)
            self.controller.owner=mode == .system ? nil:self.id
            self.controller.ownerUID=mode == .system ? nil:self.uid
            reply(self.controller.response())
        }catch{reply(self.controller.response(error:error.localizedDescription))}
    }}
    func setManual(_ data:Data,reply:@escaping(Data)->Void){controller.queue.async{
        guard Controller.isConsoleUser(self.uid),self.controller.owner==nil || self.controller.owner==self.id,
              data.count<=2048,let targets=try? JSONDecoder().decode([FanTarget].self,from:data),
              (1...6).contains(targets.count) else{reply(self.controller.response(error:HardwareError.invalidTarget.localizedDescription));return}
        do{
            try self.controller.engine.setManual(targets)
            self.controller.owner=self.id;self.controller.ownerUID=self.uid
            reply(self.controller.response())
        }catch{reply(self.controller.response(error:error.localizedDescription))}
    }}
    func releaseControl(reply:@escaping(Data)->Void){controller.queue.async{
        guard self.controller.owner==nil || self.controller.owner==self.id else{reply(self.controller.response(error:HardwareError.conflict.localizedDescription));return}
        do{try self.controller.engine.reset();self.controller.owner=nil;self.controller.ownerUID=nil;reply(self.controller.response())}
        catch{reply(self.controller.response(error:error.localizedDescription))}
    }}
}

// No ad-hoc/untrusted helper accepts privileged requests, even in a development build.
guard geteuid()==0,let team=FanService.team() else{exit(1)}
umask(0o077)
let recovered:Set<Int>
do{recovered=try recover()}catch{exit(1)}
private let controller=Controller(recovering:recovered)
let listener=NSXPCListener(machServiceName:FanService.label)
listener.setConnectionCodeSigningRequirement(FanService.requirement(identifier:"com.kustasoft.yerac",team:team))
listener.delegate=controller;listener.resume()
var port:IONotificationPortRef?,notifier:io_object_t=0
var powerConnection:io_connect_t=0
powerConnection=IORegisterForSystemPower(Unmanaged.passUnretained(controller).toOpaque(),&port,{context,service,message,arg in
    guard let context else{return}
    let controller=Unmanaged<Controller>.fromOpaque(context).takeUnretainedValue()
    if message==yac_power_will_sleep() || message==yac_power_can_sleep(){controller.reset();IOAllowPowerChange(powerConnection,Int(bitPattern:arg))}
    if message==yac_power_did_wake(){controller.reset()}
},&notifier)
if let port,let source=IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue(){CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)}
var signals:[DispatchSourceSignal]=[]
for number in [SIGTERM,SIGINT] {
    signal(number,SIG_IGN);let source=DispatchSource.makeSignalSource(signal:number,queue:.main)
    source.setEventHandler{controller.reset();exit(controller.engine.state.resetPending ? 1:0)};source.resume();signals.append(source)
}
withExtendedLifetime((listener,controller,signals,powerConnection)){CFRunLoopRun()}
