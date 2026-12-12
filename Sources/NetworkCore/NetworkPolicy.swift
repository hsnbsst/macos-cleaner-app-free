import Foundation

public enum NetworkService {
    public static let identifier="com.kustasoft.yerac.network-filter"
    public static let host="com.kustasoft.yerac"
    public static func machName(_ team:String)->String {team+"."+identifier}
}
public struct NetworkApp:Codable,Identifiable,Equatable,Sendable {
    public let id:String,name:String,path:String,uid:UInt32,controllable:Bool
    public init(id:String,name:String,path:String,uid:UInt32,controllable:Bool){self.id=id;self.name=name;self.path=path;self.uid=uid;self.controllable=controllable}
}
public enum NetworkAction:String,Codable,Sendable {case allow,block}
public struct NetworkRule:Codable,Identifiable,Equatable,Sendable {
    public var id:UUID=UUID()
    public let app:NetworkApp,action:NetworkAction,host:String?,port:Int?,expires:Date?,created:Date
    public init(app:NetworkApp,action:NetworkAction,host:String?=nil,port:Int?=nil,expires:Date?=nil,created:Date=Date()){
        self.app=app;self.action=action;self.host=host?.lowercased();self.port=port;self.expires=expires;self.created=created
    }
    public func valid(for uid:UInt32,now:Date=Date())->Bool {
        app.uid==uid && app.controllable && app.id.range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil && app.path.utf8.count<=4096 && app.name.utf8.count<=256 &&
        (host==nil || (host!.utf8.count>0 && host!.utf8.count<=253 && host!.range(of:"^[a-z0-9.:_-]+$",options:.regularExpression) != nil)) &&
        (port==nil || (1...65535).contains(port!)) && (expires==nil || (expires!>now && expires!<=now.addingTimeInterval(86400))) && created<=now.addingTimeInterval(60)
    }
}
public struct NetworkPolicy:Codable,Equatable,Sendable {
    public var rules:[NetworkRule]=[]
    public var pausedUsers:[UInt32:Bool]=[:]
    public init(){}
    public func action(app:NetworkApp,host:String?,port:Int?,now:Date=Date())->NetworkAction {
        guard app.controllable,pausedUsers[app.uid]==false else{return .allow}
        let candidates=rules.filter{$0.app.id==app.id && $0.app.uid==app.uid && ($0.expires==nil || $0.expires!>now) && ($0.host==nil || $0.host==host?.lowercased()) && ($0.port==nil || $0.port==port)}
        // Scoped rules win; within a scope the most recently edited rule wins.
        let winner=candidates.sorted { a,b in
            let x=(a.host==nil ? 0:2)+(a.port==nil ? 0:1),y=(b.host==nil ? 0:2)+(b.port==nil ? 0:1)
            return x==y ? a.created>b.created:x>y
        }.first
        // A temporary app-wide allowance intentionally overrides permanent blocks.
        if candidates.contains(where:{$0.action == .allow && $0.expires != nil}){return .allow}
        return winner?.action ?? .allow
    }
    public mutating func replace(uid:UInt32,rules:[NetworkRule],paused:Bool,now:Date=Date())throws {
        guard rules.count<=500,rules.allSatisfy({$0.valid(for:uid,now:now)}),Set(rules.map(\.id)).count==rules.count else{throw NetworkFailure.invalid}
        let remaining=self.rules.filter{$0.app.uid != uid && !($0.expires.map{$0<=now} ?? false)}
        guard remaining.count+rules.count<=1000 else{throw NetworkFailure.invalid}
        self.rules=remaining+rules;pausedUsers[uid]=paused
    }
}
public struct NetworkEvent:Codable,Identifiable,Sendable {
    public let id:UUID,app:NetworkApp,host:String,port:Int?,transport:String,date:Date
    public var action:NetworkAction,inbound:UInt64=0,outbound:UInt64=0,closed:Bool=false
    public init(id:UUID=UUID(),app:NetworkApp,host:String,port:Int?,transport:String,action:NetworkAction,date:Date=Date()){
        self.id=id;self.app=app;self.host=String(host.prefix(253));self.port=port;self.transport=transport;self.action=action;self.date=date
    }
}
public struct NetworkSnapshot:Codable,Sendable {
    public let policy:NetworkPolicy,events:[NetworkEvent],error:String?
    public init(policy:NetworkPolicy,events:[NetworkEvent],error:String?=nil){self.policy=policy;self.events=events;self.error=error}
}
public struct NetworkChange:Codable {public let rules:[NetworkRule],paused:Bool;public init(rules:[NetworkRule],paused:Bool){self.rules=rules;self.paused=paused}}
public enum NetworkFailure:Error {case invalid}
@objc public protocol NetworkControlIPC {
    func snapshot(reply:@escaping(Data)->Void)
    func configure(_ data:Data,reply:@escaping(Data)->Void)
    func clearHistory(reply:@escaping(Data)->Void)
}
