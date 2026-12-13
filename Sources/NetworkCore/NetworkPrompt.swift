import Foundation

public enum NetworkPromptDuration:String,Codable,Sendable {case once,tenMinutes,forever}
public enum NetworkPromptScope:String,Codable,Sendable {case app,host}
public struct NetworkPrompt:Codable,Identifiable,Equatable,Sendable {
    public let id:UUID,app:NetworkApp,host:String,port:Int?,created:Date,deadline:Date
    public init(id:UUID,app:NetworkApp,host:String,port:Int?,created:Date,deadline:Date){self.id=id;self.app=app;self.host=host;self.port=port;self.created=created;self.deadline=deadline}
}
public struct NetworkPromptDecision:Codable,Equatable,Sendable {
    public let promptID:UUID,action:NetworkAction,duration:NetworkPromptDuration,scope:NetworkPromptScope
    public init(promptID:UUID,action:NetworkAction,duration:NetworkPromptDuration,scope:NetworkPromptScope){self.promptID=promptID;self.action=action;self.duration=duration;self.scope=scope}
}
/// Pending ask-mode prompts. Flows that arrive for the same app and host share one prompt.
/// Callers allow any flow returned by `expire` or `cancelAll`, and any overflow.
public struct NetworkPromptQueue:Sendable {
    public static let timeout:TimeInterval=20, onceMemory:TimeInterval=60, maxFlows=32
    private struct Entry:Sendable {var prompt:NetworkPrompt,key:String,flows:[UUID]}
    private var entries:[UUID:Entry]=[:]
    private var remembered:[String:(action:NetworkAction,at:Date)]=[:]
    public init(){}
    public enum Admission:Equatable {case prompt(NetworkPrompt),attached(UUID),decided(NetworkAction),overflow}
    public mutating func admit(flow:UUID,app:NetworkApp,host:String,port:Int?,now:Date=Date())->Admission {
        let host=host.lowercased(),key=app.id+"|"+host
        if let memo=remembered[key],now.timeIntervalSince(memo.at)<Self.onceMemory {return .decided(memo.action)}
        guard flowCount<Self.maxFlows else{return .overflow}
        if let index=entries.first(where:{$0.value.key==key})?.key {entries[index]?.flows.append(flow);return .attached(index)}
        let prompt=NetworkPrompt(id:UUID(),app:app,host:host,port:port,created:now,deadline:now.addingTimeInterval(Self.timeout))
        entries[prompt.id]=Entry(prompt:prompt,key:key,flows:[flow])
        return .prompt(prompt)
    }
    public mutating func resolve(_ decision:NetworkPromptDecision,now:Date=Date())->(flows:[UUID],prompt:NetworkPrompt)? {
        guard let entry=entries.removeValue(forKey:decision.promptID) else{return nil}
        if decision.duration == .once {remembered[entry.key]=(decision.action,now)}
        return (entry.flows,entry.prompt)
    }
    public mutating func expire(now:Date=Date())->[UUID] {
        let due=entries.values.filter{$0.prompt.deadline<=now}.sorted{$0.prompt.created<$1.prompt.created}
        for entry in due {entries.removeValue(forKey:entry.prompt.id)}
        remembered=remembered.filter{now.timeIntervalSince($0.value.at)<Self.onceMemory}
        return due.flatMap(\.flows)
    }
    public mutating func cancelAll()->[UUID] {
        let flows=entries.values.flatMap(\.flows)
        entries.removeAll()
        return flows
    }
    public var pending:[NetworkPrompt] {entries.values.map(\.prompt).sorted{$0.created<$1.created}}
    private var flowCount:Int {entries.values.reduce(0){$0+$1.flows.count}}
}
