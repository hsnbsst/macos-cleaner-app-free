import Foundation

public enum NetworkService {
    public static let identifier="com.kustasoft.yerac.network-filter"
    public static let host="com.kustasoft.yerac"
    public static let protocolVersion=2
    public static func machName(_ team:String)->String {team+"."+identifier}
}
public struct NetworkApp:Codable,Identifiable,Equatable,Sendable {
    public let id:String,name:String,path:String,uid:UInt32,controllable:Bool
    public init(id:String,name:String,path:String,uid:UInt32,controllable:Bool){self.id=id;self.name=name;self.path=path;self.uid=uid;self.controllable=controllable}
}
public enum NetworkAction:String,Codable,Sendable {case allow,block}
public enum NetworkDirection:String,Codable,Sendable {case outbound,inbound}
public struct NetworkRule:Codable,Identifiable,Equatable,Sendable {
    public var id:UUID=UUID()
    public let app:NetworkApp,action:NetworkAction,host:String?,port:Int?,expires:Date?,created:Date
    public var direction:NetworkDirection = .outbound
    public init(app:NetworkApp,action:NetworkAction,host:String?=nil,port:Int?=nil,expires:Date?=nil,created:Date=Date(),direction:NetworkDirection = .outbound){
        self.app=app;self.action=action;self.host=host?.lowercased();self.port=port;self.expires=expires;self.created=created;self.direction=direction
    }
    enum CodingKeys:String,CodingKey {case id,app,action,host,port,expires,created,direction}
    /// Version 1.7-1.9 rules have no direction key and are outbound.
    public init(from decoder:Decoder)throws {
        let container=try decoder.container(keyedBy:CodingKeys.self)
        id=try container.decodeIfPresent(UUID.self,forKey:.id) ?? UUID()
        app=try container.decode(NetworkApp.self,forKey:.app)
        action=try container.decode(NetworkAction.self,forKey:.action)
        host=try container.decodeIfPresent(String.self,forKey:.host)
        port=try container.decodeIfPresent(Int.self,forKey:.port)
        expires=try container.decodeIfPresent(Date.self,forKey:.expires)
        created=try container.decode(Date.self,forKey:.created)
        direction=try container.decodeIfPresent(NetworkDirection.self,forKey:.direction) ?? .outbound
    }
    public func valid(for uid:UInt32,now:Date=Date())->Bool {
        app.uid==uid && app.controllable && app.id.range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil && app.path.utf8.count<=4096 && app.name.utf8.count<=256 &&
        (host==nil || (host!.utf8.count>0 && host!.utf8.count<=253 && host!.range(of:"^[a-z0-9.:_-]+$",options:.regularExpression) != nil)) &&
        (port==nil || (1...65535).contains(port!)) && (expires==nil || (expires!>now && expires!<=now.addingTimeInterval(86400))) && created<=now.addingTimeInterval(60)
    }
}
public enum NetworkDecisionReason:Equatable,Sendable {case protected,paused,noRule,rule(NetworkRule),temporaryAllow(NetworkRule),blocklist(String)}
public struct NetworkPolicy:Codable,Equatable,Sendable {
    public var rules:[NetworkRule]=[]
    public var pausedUsers:[UInt32:Bool]=[:]
    public var askUsers:[UInt32:Bool]=[:]
    enum CodingKeys:String,CodingKey {case rules,pausedUsers,askUsers}
    public init(){}
    /// Version 1.7/1.8 data has no askUsers key.
    public init(from decoder:Decoder)throws {
        let container=try decoder.container(keyedBy:CodingKeys.self)
        rules=try container.decode([NetworkRule].self,forKey:.rules)
        pausedUsers=try container.decode([UInt32:Bool].self,forKey:.pausedUsers)
        askUsers=try container.decodeIfPresent([UInt32:Bool].self,forKey:.askUsers) ?? [:]
    }
    public func action(app:NetworkApp,host:String?,port:Int?,direction:NetworkDirection = .outbound,ip:String?=nil,blocklist:NetworkBlocklist?=nil,now:Date=Date())->NetworkAction {
        explain(app:app,host:host,port:port,direction:direction,ip:ip,blocklist:blocklist,now:now).action
    }
    /// Lists (blocklists) only ever apply to outbound flows.
    public func explain(app:NetworkApp,host:String?,port:Int?,direction:NetworkDirection = .outbound,ip:String?=nil,blocklist:NetworkBlocklist?=nil,now:Date=Date())->(action:NetworkAction,reason:NetworkDecisionReason) {
        guard app.controllable else{return (.allow,.protected)}
        guard pausedUsers[app.uid]==false else{return (.allow,.paused)}
        let candidates=rules.filter{$0.app.id==app.id && $0.app.uid==app.uid && $0.direction==direction && ($0.expires==nil || $0.expires!>now) && ($0.host==nil || $0.host==host?.lowercased() || (ip != nil && $0.host==ip!.lowercased())) && ($0.port==nil || $0.port==port)}
        // A temporary app-wide allowance intentionally overrides permanent blocks.
        if let temporary=candidates.filter({$0.action == .allow && $0.expires != nil}).max(by:{$0.created<$1.created}){return (.allow,.temporaryAllow(temporary))}
        // Scoped rules win; within a scope the most recently edited rule wins.
        let winner=candidates.sorted { a,b in
            let x=(a.host==nil ? 0:2)+(a.port==nil ? 0:1),y=(b.host==nil ? 0:2)+(b.port==nil ? 0:1)
            return x==y ? a.created>b.created:x>y
        }.first
        // Any user rule, allow or block, beats a list. Lists only apply when no rule matched.
        guard let winner else{
            if direction == .outbound,let blocklist,blocklist.matches(host:host) || blocklist.matches(host:ip) {return (.block,.blocklist(blocklist.name))}
            return (.allow,.noRule)
        }
        return (winner.action,.rule(winner))
    }
    public mutating func replace(uid:UInt32,rules:[NetworkRule],paused:Bool,now:Date=Date())throws {
        guard rules.count<=500,rules.allSatisfy({$0.valid(for:uid,now:now)}),Set(rules.map(\.id)).count==rules.count else{throw NetworkFailure.invalid}
        let remaining=self.rules.filter{$0.app.uid != uid && !($0.expires.map{$0<=now} ?? false)}
        guard remaining.count+rules.count<=1000 else{throw NetworkFailure.invalid}
        self.rules=remaining+rules;pausedUsers[uid]=paused
    }
    public mutating func replace(uid:UInt32,rules:[NetworkRule],paused:Bool,ask:Bool,now:Date=Date())throws {
        try replace(uid:uid,rules:rules,paused:paused,now:now)
        askUsers[uid]=ask
    }
}
public struct NetworkEvent:Codable,Identifiable,Sendable {
    public let id:UUID,app:NetworkApp,host:String,port:Int?,transport:String,date:Date
    public var action:NetworkAction,inbound:UInt64=0,outbound:UInt64=0,closed:Bool=false
    public var ip:String?=nil
    public var direction:NetworkDirection = .outbound
    public init(id:UUID=UUID(),app:NetworkApp,host:String,port:Int?,transport:String,action:NetworkAction,date:Date=Date(),ip:String?=nil,direction:NetworkDirection = .outbound){
        self.id=id;self.app=app;self.host=String(host.prefix(253));self.port=port;self.transport=transport;self.action=action;self.date=date;self.ip=ip;self.direction=direction
    }
    enum CodingKeys:String,CodingKey {case id,app,host,port,transport,date,action,inbound,outbound,closed,ip,direction}
    /// Version 1.7-1.9 events have no ip, direction, inbound, outbound or closed keys.
    public init(from decoder:Decoder)throws {
        let container=try decoder.container(keyedBy:CodingKeys.self)
        id=try container.decode(UUID.self,forKey:.id)
        app=try container.decode(NetworkApp.self,forKey:.app)
        host=try container.decode(String.self,forKey:.host)
        port=try container.decodeIfPresent(Int.self,forKey:.port)
        transport=try container.decode(String.self,forKey:.transport)
        date=try container.decode(Date.self,forKey:.date)
        action=try container.decode(NetworkAction.self,forKey:.action)
        inbound=try container.decodeIfPresent(UInt64.self,forKey:.inbound) ?? 0
        outbound=try container.decodeIfPresent(UInt64.self,forKey:.outbound) ?? 0
        closed=try container.decodeIfPresent(Bool.self,forKey:.closed) ?? false
        ip=try container.decodeIfPresent(String.self,forKey:.ip)
        direction=try container.decodeIfPresent(NetworkDirection.self,forKey:.direction) ?? .outbound
    }
    public func encode(to encoder:Encoder)throws {
        var container=encoder.container(keyedBy:CodingKeys.self)
        try container.encode(id,forKey:.id);try container.encode(app,forKey:.app);try container.encode(host,forKey:.host)
        try container.encodeIfPresent(port,forKey:.port);try container.encode(transport,forKey:.transport);try container.encode(date,forKey:.date)
        try container.encode(action,forKey:.action);try container.encode(inbound,forKey:.inbound);try container.encode(outbound,forKey:.outbound)
        try container.encode(closed,forKey:.closed);try container.encodeIfPresent(ip,forKey:.ip);try container.encode(direction,forKey:.direction)
    }
}
public struct NetworkSnapshot:Codable,Sendable {
    public let policy:NetworkPolicy,events:[NetworkEvent],error:String?
    public var version:Int?=nil
    public init(policy:NetworkPolicy,events:[NetworkEvent],error:String?=nil,version:Int?=nil){self.policy=policy;self.events=events;self.error=error;self.version=version}
}
public struct NetworkChange:Codable {public let rules:[NetworkRule],paused:Bool,ask:Bool?;public init(rules:[NetworkRule],paused:Bool,ask:Bool?=nil){self.rules=rules;self.paused=paused;self.ask=ask}}
public enum NetworkFailure:Error {case invalid}
@objc public protocol NetworkControlIPC {
    func snapshot(reply:@escaping(Data)->Void)
    func configure(_ data:Data,reply:@escaping(Data)->Void)
    func clearHistory(reply:@escaping(Data)->Void)
    func registerPrompts(reply:@escaping(Data)->Void)
    func answer(_ data:Data,reply:@escaping(Data)->Void)
    func setBlocklist(_ data:Data,reply:@escaping(Data)->Void)
}
@objc public protocol NetworkPromptIPC {func prompt(_ data:Data)}
