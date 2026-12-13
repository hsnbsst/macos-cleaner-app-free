import Foundation

public struct NetworkRuleExport:Codable,Equatable,Sendable {
    public var format:String="com.kustasoft.yerac.network-rules"
    public var version:Int=1
    public var exported:Date
    public var rules:[NetworkRule]
    public init(exported:Date,rules:[NetworkRule]){self.exported=exported;self.rules=rules}
}
public enum NetworkRuleTransfer {
    public static func export(_ rules:[NetworkRule],now:Date=Date())throws->Data {
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys];encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(NetworkRuleExport(exported:now,rules:rules.filter{$0.expires==nil}))
    }
    public static func importRules(_ data:Data,into existing:[NetworkRule],uid:UInt32,now:Date=Date())throws->(rules:[NetworkRule],added:Int,skipped:Int) {
        guard data.count<=1_000_000 else{throw NetworkFailure.invalid}
        let decoder=JSONDecoder();decoder.dateDecodingStrategy = .iso8601
        guard let payload=try? decoder.decode(NetworkRuleExport.self,from:data),payload.format=="com.kustasoft.yerac.network-rules",payload.version==1 else{throw NetworkFailure.invalid}
        var result=existing,added=0,skipped=0
        for rule in payload.rules {
            guard rule.expires==nil else{skipped+=1;continue}
            let app=NetworkApp(id:rule.app.id,name:rule.app.name,path:rule.app.path,uid:uid,controllable:true)
            let rebuilt=NetworkRule(app:app,action:rule.action,host:rule.host,port:rule.port,expires:nil,created:now,direction:rule.direction)
            guard rebuilt.valid(for:uid,now:now),!result.contains(where:{$0.app.id==app.id && $0.host==rebuilt.host && $0.port==rebuilt.port && $0.action==rebuilt.action && $0.direction==rebuilt.direction}) else{skipped+=1;continue}
            result.append(rebuilt);added+=1
        }
        guard result.count<=500 else{throw NetworkFailure.invalid}
        return (rules:result,added:added,skipped:skipped)
    }
}
