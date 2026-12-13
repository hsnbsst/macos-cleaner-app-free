import Foundation
import os
import NetworkExtension
import Network
import Security
import CryptoKit
import NetworkCore
import FanIPC

// One mach service check-in per process: the listener is created once and never invalidated, and each new provider instance takes over as the target.
final class FilterIPC:NSObject,NSXPCListenerDelegate {
    static let shared=FilterIPC()
    private let lock=NSLock()
    private var listener:NSXPCListener?
    private weak var provider:FilterProvider?
    private let accepted=NSHashTable<NSXPCConnection>.weakObjects()
    func attach(_ provider:FilterProvider,team:String) { lock.lock(); self.provider=provider; let needs=listener==nil; lock.unlock()
        guard needs else{return}
        let server=NSXPCListener(machServiceName:NetworkService.machName(team))
        server.setConnectionCodeSigningRequirement(FanService.requirement(identifier:NetworkService.host,team:team))
        server.delegate=self; lock.lock(); listener=server; lock.unlock(); server.resume()
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+2){ self.verify(name:NetworkService.machName(team)) } }
    func detach(_ provider:FilterProvider) { lock.lock(); var old:[NSXPCConnection]=[]; if self.provider===provider{self.provider=nil;old=accepted.allObjects;accepted.removeAllObjects()}; lock.unlock(); old.forEach{$0.invalidate()} }
    func listener(_ listener:NSXPCListener,shouldAcceptNewConnection connection:NSXPCConnection)->Bool { lock.lock(); let p=provider; lock.unlock(); guard let p,p.accept(connection) else{return false}; lock.lock(); accepted.add(connection); lock.unlock(); return true }
    // NSXPCListener gives no callback when launchd refuses the check-in (the previous extension version still holds the name). Exit so macOS relaunches a fresh process; the crash-loop guard limits restarts.
    private func verify(name:String) {
        typealias LookUp=@convention(c)(mach_port_t,UnsafePointer<CChar>,UnsafeMutablePointer<mach_port_t>)->kern_return_t
        let handle=UnsafeMutableRawPointer(bitPattern:-2) // RTLD_DEFAULT
        guard let fn=dlsym(handle,"bootstrap_look_up"),let bp=dlsym(handle,"bootstrap_port") else{return}
        let lookUp=unsafeBitCast(fn,to:LookUp.self)
        let bootstrap=bp.assumingMemoryBound(to:mach_port_t.self).pointee
        var port:mach_port_t=0
        let kr=name.withCString{lookUp(bootstrap,$0,&port)}
        if kr==KERN_SUCCESS{ if port != 0 {mach_port_deallocate(mach_task_self_,port)}; Self.clearFailures(); return }
        os_log("Yer Aç filter: mach service check-in failed (%{public}d)", log:.default, type:.error, kr)
        if Self.recordFailure() {exit(0)}
    }
    private static var failureFile:URL{FileManager.default.temporaryDirectory.appendingPathComponent("yerac-ipc-restarts.json")}
    static func recordFailure()->Bool { let now=Date().timeIntervalSince1970; let recent=((try? Data(contentsOf:failureFile)).flatMap{try? JSONDecoder().decode([Double].self,from:$0)} ?? []).filter{now-$0<=600}; guard recent.count<3 else{return false}; if let data=try? JSONEncoder().encode(recent+[now]){try? data.write(to:failureFile,options:.atomic)}; return true }
    static func clearFailures() { try? FileManager.default.removeItem(at:failureFile) }
}

final class FilterProvider:NEFilterDataProvider {
    private let queue=DispatchQueue(label:"com.kustasoft.yerac.network.state")
    private var policy=NetworkPolicy(),events:[NetworkEvent]=[],flows:[UUID:NEFilterSocketFlow]=[:]
    private var prompts=NetworkPromptQueue()
    private var held:[UUID:(socket:NEFilterSocketFlow,app:NetworkApp,host:String,ip:String,port:Int?,transport:String,direction:NetworkDirection)]=[:]
    private var promptClients:[UInt32:NSXPCConnection]=[:]
    private var blocklists:[UInt32:NetworkBlocklist]=[:]
    private var expiryTimer:DispatchSourceTimer?
    private var promptTimer:DispatchSourceTimer?
    private var identities:[Data:(NetworkApp,Date)]=[:]
    private let lookup=FlowLookup()
    private let commands=DispatchQueue(label:"com.kustasoft.yerac.network.commands",qos:.utility)
    override func startFilter(completionHandler:@escaping(Error?)->Void){
        if let data=filterConfiguration.vendorConfiguration?["policy"] as? Data,data.count<=256_000,let loaded=try? JSONDecoder().decode(NetworkPolicy.self,from:data){
            var safe=NetworkPolicy()
            for uid in loaded.pausedUsers.keys{try? safe.replace(uid:uid,rules:loaded.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())},paused:loaded.pausedUsers[uid] ?? true,ask:loaded.askUsers[uid] ?? false)}
            queue.sync{policy=safe}
        }
        guard let team=FanService.team() else{completionHandler(NSError(domain:"YerAcNetwork",code:1));return}
        FilterIPC.shared.attach(self,team:team)
        let timer=DispatchSource.makeTimerSource(queue:queue)
        timer.schedule(deadline:.now()+10,repeating:10)
        timer.setEventHandler{[weak self] in self?.enforceTracked()};expiryTimer=timer;timer.resume()
        // Pending prompts time out on the state queue; a timed-out flow is allowed.
        let prompt=DispatchSource.makeTimerSource(queue:queue)
        prompt.schedule(deadline:.now()+1,repeating:1)
        prompt.setEventHandler{[weak self] in guard let self else{return};self.finish(self.prompts.expire(),action:.allow)};promptTimer=prompt;prompt.resume()
        apply(NEFilterSettings(rules:[],defaultAction:.filterData),completionHandler:completionHandler)
    }
    override func stopFilter(with reason:NEProviderStopReason,completionHandler:@escaping()->Void){lookup.cancelAll();FilterIPC.shared.detach(self);expiryTimer?.cancel();expiryTimer=nil;promptTimer?.cancel();promptTimer=nil;queue.sync{finish(prompts.cancelAll(),action:.allow);finish(Array(held.keys),action:.allow);prompts=NetworkPromptQueue();flows.removeAll();events.removeAll();identities.removeAll();promptClients.values.forEach{$0.invalidate()};promptClients.removeAll();blocklists.removeAll()};completionHandler()}
    func accept(_ connection:NSXPCConnection)->Bool {
        guard connection.effectiveUserIdentifier>=500 else{return false}
        let uid=connection.effectiveUserIdentifier,client=Client(provider:self,uid:uid)
        client.connection=connection
        connection.exportedInterface=NSXPCInterface(with:NetworkControlIPC.self)
        connection.remoteObjectInterface=NSXPCInterface(with:NetworkPromptIPC.self)
        connection.exportedObject=client
        connection.invalidationHandler={[weak self,weak connection] in self?.promptClientGone(uid,connection)}
        connection.interruptionHandler={[weak self,weak connection] in self?.promptClientGone(uid,connection)}
        connection.resume();return true
    }
    private func snapshot(_ uid:UInt32)->Data {
        var p=NetworkPolicy();try? p.replace(uid:uid,rules:policy.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())},paused:policy.pausedUsers[uid] ?? true,ask:policy.askUsers[uid] ?? false)
        let own=Array(events.filter{$0.app.uid==uid && $0.date>Date().addingTimeInterval(-86400)}.suffix(500))
        return (try? JSONEncoder().encode(NetworkSnapshot(policy:p,events:own,version:NetworkService.protocolVersion))) ?? Data()
    }
    private func failure(_ text:String)->Data {(try? JSONEncoder().encode(NetworkSnapshot(policy:NetworkPolicy(),events:[],error:text))) ?? Data()}
    fileprivate func request(uid:UInt32,data:Data?=nil,clear:Bool=false,register:NSXPCConnection?=nil,answer:Data?=nil,blocklist:Data?=nil,reply:@escaping(Data)->Void){
        // Large lists are decoded on the caller's XPC thread so new flows never wait for parsing on the state queue.
        var parsed:NetworkBlocklist?
        if let blocklist,blocklist.count<=20_000_000,let list=try? JSONDecoder().decode(NetworkBlocklist.self,from:blocklist),list.prefixes.allSatisfy({(8...32).contains($0)}) {parsed=list}
        queue.async{[self] in
        if clear {let ids=Set(events.filter{$0.app.uid==uid}.map(\.id));events.removeAll{$0.app.uid==uid};for id in ids{flows.removeValue(forKey:id)}}
        if let register {promptClients[uid]=register}
        if let answer {
            guard answer.count<=64_000,let decision=try? JSONDecoder().decode(NetworkPromptDecision.self,from:answer) else{reply(failure("Invalid decision"));return}
            // Only the owning user may answer a prompt; a stale or foreign id is ignored.
            if prompts.pending.contains(where:{$0.id==decision.promptID && $0.app.uid==uid}),let resolved=prompts.resolve(decision){finish(resolved.flows,action:decision.action)}
            reply(snapshot(uid));return
        }
        if let blocklist {
            guard !blocklist.isEmpty,let list=parsed else{reply(failure("Invalid blocklist"));return}
            if list.count==0 {blocklists.removeValue(forKey:uid)} else {blocklists[uid]=list}
            enforceTracked();reply(snapshot(uid));return
        }
        if let data {
            let wasAsk=policy.askUsers[uid]==true
            guard data.count<=256_000,let change=try? JSONDecoder().decode(NetworkChange.self,from:data), (try? policy.replace(uid:uid,rules:change.rules,paused:change.paused,ask:change.ask ?? (policy.askUsers[uid] ?? false))) != nil else{reply(failure("Invalid policy"));return}
            // Turning ask mode off must not leave flows waiting for a prompt that can no longer be shown.
            if wasAsk && policy.askUsers[uid] != true {finish(prompts.cancelAll(),action:.allow)}
            // Block currently tracked sockets as well as future connections. A dropped TCP socket cannot be resurrected by an allow rule.
            enforceTracked()
        }
        reply(snapshot(uid))
    }}
    // Called only on the provider state queue, including when temporary allowances expire.
    private func enforceTracked(){
        policy.rules.removeAll{$0.expires.map{$0<=Date()} ?? false}
        let expired=Set(events.filter{$0.date<Date().addingTimeInterval(-86400)}.map(\.id));events.removeAll{expired.contains($0.id)};for id in expired{flows.removeValue(forKey:id)}
        for i in events.indices where !events[i].closed && events[i].action != .block {
            let event=events[i]
            if let flow=flows[event.id],policy.action(app:event.app,host:event.host,port:event.port,direction:event.direction,ip:event.ip,blocklist:blocklists[event.app.uid]) == .block {
                events[i].action = .block;commands.async{[weak self] in self?.update(flow,using:.drop(),for:.any)}
            }
        }
    }
    override func handleNewFlow(_ flow:NEFilterFlow)->NEFilterNewFlowVerdict {
        guard let socket=flow as? NEFilterSocketFlow,flow.direction == .outbound || flow.direction == .inbound,
              let audit=flow.sourceAppAuditToken,audit.count==32 else{return .allow()}
        let uid=audit.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:4,as:UInt32.self)}
        guard uid>=500 else{return .allow()}
        let direction:NetworkDirection=flow.direction == .inbound ? .inbound:.outbound
        let ip=(socket.remoteEndpoint as? NWHostEndpoint)?.hostname ?? "?"
        if ["127.0.0.1","::1","localhost"].contains(ip){return .allow()}
        if let cached=queue.sync(execute:{identities[audit]}),cached.1>Date(){return decide(socket,app:cached.0,direction:direction) ?? .pause()}
        let accepted=lookup.submit(work:{AppIdentity.resolve(audit:audit)}){[self] app in
            let resolved:NetworkApp
            if let app {
                self.queue.sync{
                    self.identities=self.identities.filter{$0.value.1>Date()}
                    if self.identities.count>=512{self.identities.removeAll(keepingCapacity:true)}
                    self.identities[audit]=(app,Date().addingTimeInterval(15))
                }
                resolved=app
            }else{
                let pid=audit.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:20,as:Int32.self)}
                let key=SHA256.hash(data:audit).map{String(format:"%02x",$0)}.joined()
                resolved=NetworkApp(id:key,name:"PID \(pid)",path:"",uid:uid,controllable:false)
            }
            if let verdict=decide(socket,app:resolved,direction:direction){resumeFlow(socket,with:verdict)}
        }
        return accepted ? .pause():.allow()
    }
    // Returns nil when the flow is held for a prompt; `finish` then resumes it.
    private func decide(_ socket:NEFilterSocketFlow,app:NetworkApp,direction:NetworkDirection)->NEFilterNewFlowVerdict? {
        let endpoint=socket.remoteEndpoint as? NWHostEndpoint
        let ip=endpoint?.hostname ?? "?",port=endpoint.flatMap{Int($0.port)}
        let host=socket.remoteHostname.flatMap{$0.isEmpty ? nil:$0} ?? ip
        let transport=socket.socketProtocol==6 ? "TCP":(socket.socketProtocol==17 ? "UDP":"Other")
        let id=socket.identifier
        let outcome=queue.sync{()->(action:NetworkAction?,prompt:(client:NSXPCConnection,data:Data)?) in
            let explained=policy.explain(app:app,host:host,port:port,direction:direction,ip:ip,blocklist:blocklists[app.uid])
            guard explained.reason == .noRule,direction == .outbound,policy.askUsers[app.uid]==true,app.controllable,let client=promptClients[app.uid] else{
                record(id:id,app:app,host:host,port:port,transport:transport,action:explained.action,socket:socket,ip:ip,direction:direction);return (explained.action,nil)
            }
            switch prompts.admit(flow:id,app:app,host:host,port:port){
            case .decided(let action):record(id:id,app:app,host:host,port:port,transport:transport,action:action,socket:socket,ip:ip,direction:direction);return (action,nil)
            case .overflow:record(id:id,app:app,host:host,port:port,transport:transport,action:.allow,socket:socket,ip:ip,direction:direction);return (.allow,nil)
            case .attached:held[id]=(socket,app,host,ip,port,transport,direction);return (nil,nil)
            case .prompt(let prompt):
                held[id]=(socket,app,host,ip,port,transport,direction)
                return (nil,(client,(try? JSONEncoder().encode(prompt)) ?? Data()))
            }
        }
        if let prompt=outcome.prompt {
            commands.async{let proxy=prompt.client.remoteObjectProxyWithErrorHandler{_ in} as? NetworkPromptIPC;proxy?.prompt(prompt.data)}
            return nil
        }
        if let action=outcome.action {return verdictFor(action)}
        return nil
    }
    // Called only on the provider state queue. Records each held flow once and resumes it on the commands queue.
    private func finish(_ ids:[UUID],action:NetworkAction){
        for id in ids {
            guard let h=held.removeValue(forKey:id) else{continue}
            record(id:id,app:h.app,host:h.host,port:h.port,transport:h.transport,action:action,socket:h.socket,ip:h.ip,direction:h.direction)
            let socket=h.socket,result=verdictFor(action)
            commands.async{[self] in resumeFlow(socket,with:result)}
        }
    }
    // Called only on the provider state queue.
    private func record(id:UUID,app:NetworkApp,host:String,port:Int?,transport:String,action:NetworkAction,socket:NEFilterSocketFlow,ip:String?,direction:NetworkDirection){
        if events.count>=2000{let removed=events.removeFirst();flows.removeValue(forKey:removed.id)}
        events.append(NetworkEvent(id:id,app:app,host:host,port:port,transport:transport,action:action,ip:ip,direction:direction))
        if action == .allow {flows[id]=socket}
    }
    private func verdictFor(_ action:NetworkAction)->NEFilterNewFlowVerdict {
        let verdict:NEFilterNewFlowVerdict=action == .block ? .drop():.allow()
        verdict.shouldReport=true;verdict.statisticsReportFrequency = .medium
        return verdict
    }
    // Called from the XPC connection queue when a prompt client goes away. Pending prompts are allowed.
    private func promptClientGone(_ uid:UInt32,_ connection:NSXPCConnection?){queue.async{[self] in
        guard let gone=connection,promptClients[uid]===gone else{return}
        promptClients.removeValue(forKey:uid);finish(prompts.cancelAll(),action:.allow)
    }}
    override func handle(_ report:NEFilterReport){
        guard let id=report.flow?.identifier else{return}
        queue.async{[self] in
            if let i=events.firstIndex(where:{$0.id==id}){events[i].inbound=max(events[i].inbound,UInt64(clamping:report.bytesInboundCount));events[i].outbound=max(events[i].outbound,UInt64(clamping:report.bytesOutboundCount));if report.event == .flowClosed {events[i].closed=true;flows.removeValue(forKey:id)}}
        }
    }
}
private final class Client:NSObject,NetworkControlIPC {
    private weak var provider:FilterProvider?
    weak var connection:NSXPCConnection?
    let uid:UInt32
    init(provider:FilterProvider,uid:UInt32){self.provider=provider;self.uid=uid}
    func snapshot(reply:@escaping(Data)->Void){provider?.request(uid:uid,reply:reply)}
    func configure(_ data:Data,reply:@escaping(Data)->Void){provider?.request(uid:uid,data:data,reply:reply)}
    func clearHistory(reply:@escaping(Data)->Void){provider?.request(uid:uid,clear:true,reply:reply)}
    func registerPrompts(reply:@escaping(Data)->Void){if let provider {provider.request(uid:uid,register:connection,reply:reply)} else {reply(Data())}}
    func answer(_ data:Data,reply:@escaping(Data)->Void){if let provider {provider.request(uid:uid,answer:data,reply:reply)} else {reply(Data())}}
    func setBlocklist(_ data:Data,reply:@escaping(Data)->Void){if let provider {provider.request(uid:uid,blocklist:data,reply:reply)} else {reply(Data())}}
}
NEProvider.startSystemExtensionMode()
CFRunLoopRun()
