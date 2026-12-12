import Foundation
import NetworkExtension
import Network
import Security
import CryptoKit
import NetworkCore
import FanIPC

final class FilterProvider:NEFilterDataProvider,NSXPCListenerDelegate {
    private let queue=DispatchQueue(label:"com.kustasoft.yerac.network.state")
    private var policy=NetworkPolicy(),events:[NetworkEvent]=[],flows:[UUID:NEFilterSocketFlow]=[:]
    private var listener:NSXPCListener?
    private var expiryTimer:DispatchSourceTimer?
    private var identities:[Data:(NetworkApp,Date)]=[:]
    private let lookup=FlowLookup()
    private let commands=DispatchQueue(label:"com.kustasoft.yerac.network.commands",qos:.utility)
    override func startFilter(completionHandler:@escaping(Error?)->Void){
        if let data=filterConfiguration.vendorConfiguration?["policy"] as? Data,data.count<=256_000,let loaded=try? JSONDecoder().decode(NetworkPolicy.self,from:data){
            var safe=NetworkPolicy()
            for uid in loaded.pausedUsers.keys{try? safe.replace(uid:uid,rules:loaded.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())},paused:loaded.pausedUsers[uid] ?? true)}
            queue.sync{policy=safe}
        }
        guard let team=FanService.team() else{completionHandler(NSError(domain:"YerAcNetwork",code:1));return}
        let server=NSXPCListener(machServiceName:NetworkService.machName(team))
        server.setConnectionCodeSigningRequirement(FanService.requirement(identifier:NetworkService.host,team:team))
        server.delegate=self;listener=server;server.resume()
        let timer=DispatchSource.makeTimerSource(queue:queue)
        timer.schedule(deadline:.now()+10,repeating:10)
        timer.setEventHandler{[weak self] in self?.enforceTracked()};expiryTimer=timer;timer.resume()
        apply(NEFilterSettings(rules:[],defaultAction:.filterData),completionHandler:completionHandler)
    }
    override func stopFilter(with reason:NEProviderStopReason,completionHandler:@escaping()->Void){lookup.cancelAll();listener?.invalidate();listener=nil;expiryTimer?.cancel();expiryTimer=nil;queue.sync{flows.removeAll();events.removeAll();identities.removeAll()};completionHandler()}
    func listener(_ listener:NSXPCListener,shouldAcceptNewConnection connection:NSXPCConnection)->Bool {
        guard connection.effectiveUserIdentifier>=500 else{return false}
        connection.exportedInterface=NSXPCInterface(with:NetworkControlIPC.self)
        connection.exportedObject=Client(provider:self,uid:connection.effectiveUserIdentifier)
        connection.resume();return true
    }
    private func snapshot(_ uid:UInt32)->Data {
        var p=NetworkPolicy();try? p.replace(uid:uid,rules:policy.rules.filter{$0.app.uid==uid && ($0.expires==nil || $0.expires!>Date())},paused:policy.pausedUsers[uid] ?? true)
        let own=Array(events.filter{$0.app.uid==uid && $0.date>Date().addingTimeInterval(-86400)}.suffix(500))
        return (try? JSONEncoder().encode(NetworkSnapshot(policy:p,events:own))) ?? Data()
    }
    fileprivate func request(uid:UInt32,data:Data?=nil,clear:Bool=false,reply:@escaping(Data)->Void){queue.async{[self] in
        if clear {let ids=Set(events.filter{$0.app.uid==uid}.map(\.id));events.removeAll{$0.app.uid==uid};for id in ids{flows.removeValue(forKey:id)}}
        if let data {
            guard data.count<=256_000,let change=try? JSONDecoder().decode(NetworkChange.self,from:data), (try? policy.replace(uid:uid,rules:change.rules,paused:change.paused)) != nil else{reply((try? JSONEncoder().encode(NetworkSnapshot(policy:NetworkPolicy(),events:[],error:"Invalid policy"))) ?? Data());return}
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
            if let flow=flows[event.id],policy.action(app:event.app,host:event.host,port:event.port) == .block {
                events[i].action = .block;commands.async{[weak self] in self?.update(flow,using:.drop(),for:.any)}
            }
        }
    }
    override func handleNewFlow(_ flow:NEFilterFlow)->NEFilterNewFlowVerdict {
        guard let socket=flow as? NEFilterSocketFlow,flow.direction == .outbound,
              let audit=flow.sourceAppAuditToken,audit.count==32 else{return .allow()}
        let uid=audit.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:4,as:UInt32.self)}
        guard uid>=500 else{return .allow()}
        let host=(socket.remoteEndpoint as? NWHostEndpoint)?.hostname ?? "?"
        if ["127.0.0.1","::1","localhost"].contains(host){return .allow()}
        if let cached=queue.sync(execute:{identities[audit]}),cached.1>Date(){return verdict(socket,app:cached.0)}
        let accepted=lookup.submit(work:{AppIdentity.resolve(audit:audit)}){[weak self] app in
            guard let self else{return}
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
            self.resumeFlow(socket,with:self.verdict(socket,app:resolved))
        }
        return accepted ? .pause():.allow()
    }
    private func verdict(_ socket:NEFilterSocketFlow,app:NetworkApp)->NEFilterNewFlowVerdict {
        let endpoint=socket.remoteEndpoint as? NWHostEndpoint
        let host=endpoint?.hostname ?? "?",port=endpoint.flatMap{Int($0.port)}
        let action=queue.sync{()->NetworkAction in
            let action=policy.action(app:app,host:host,port:port)
            if events.count>=2000{let removed=events.removeFirst();flows.removeValue(forKey:removed.id)}
            let event=NetworkEvent(id:socket.identifier,app:app,host:host,port:port,transport:socket.socketProtocol==6 ? "TCP":(socket.socketProtocol==17 ? "UDP":"Other"),action:action)
            events.append(event);if action == .allow{flows[event.id]=socket};return action
        }
        let verdict:NEFilterNewFlowVerdict=action == .block ? .drop():.allow()
        verdict.shouldReport=true;verdict.statisticsReportFrequency = .medium
        return verdict
    }
    override func handle(_ report:NEFilterReport){
        guard let id=report.flow?.identifier else{return}
        queue.async{[self] in
            if let i=events.firstIndex(where:{$0.id==id}){events[i].inbound=max(events[i].inbound,UInt64(clamping:report.bytesInboundCount));events[i].outbound=max(events[i].outbound,UInt64(clamping:report.bytesOutboundCount));if report.event == .flowClosed {events[i].closed=true;flows.removeValue(forKey:id)}}
        }
    }
}
private final class Client:NSObject,NetworkControlIPC {
    private weak var provider:FilterProvider?
    let uid:UInt32
    init(provider:FilterProvider,uid:UInt32){self.provider=provider;self.uid=uid}
    func snapshot(reply:@escaping(Data)->Void){provider?.request(uid:uid,reply:reply)}
    func configure(_ data:Data,reply:@escaping(Data)->Void){provider?.request(uid:uid,data:data,reply:reply)}
    func clearHistory(reply:@escaping(Data)->Void){provider?.request(uid:uid,clear:true,reply:reply)}
}
NEProvider.startSystemExtensionMode()
CFRunLoopRun()
