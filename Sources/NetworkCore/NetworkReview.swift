import Foundation

public struct NetworkReviewKey:Hashable,Codable,Sendable {
    public let appID:String,host:String
    public init(appID:String,host:String){self.appID=appID;self.host=host.lowercased()}
}
public struct NetworkReviewItem:Identifiable,Sendable {
    public var id:String{app.id}
    public let app:NetworkApp
    public var hosts:[String]
    public var connections:Int
    public var latest:Date
}
public struct NetworkReviewLog:Codable,Equatable,Sendable {
    public private(set) var seen:[NetworkReviewKey:Date]=[:]
    public init(){}
    public mutating func markSeen(_ keys:[NetworkReviewKey],at:Date=Date()){for key in keys{seen[key]=at};prune(now:at)}
    public func isSeen(_ key:NetworkReviewKey)->Bool{seen[key] != nil}
    public mutating func prune(now:Date=Date()){
        seen=seen.filter{$0.value>now.addingTimeInterval(-400*86400)}
        if seen.count>5000{seen=Dictionary(uniqueKeysWithValues:seen.sorted{$0.value>$1.value}.prefix(5000).map{($0.key,$0.value)})}
    }
}
public enum NetworkReview {
    public static func covered(app:NetworkApp,host:String,rules:[NetworkRule],now:Date=Date())->Bool {
        let target=host.lowercased()
        return rules.contains{$0.app.id==app.id && $0.app.uid==app.uid && $0.direction == .outbound && ($0.expires==nil || $0.expires!>now) && ($0.host==nil || $0.host!.lowercased()==target)}
    }
    public static func pending(events:[NetworkEvent],rules:[NetworkRule],log:NetworkReviewLog,uid:UInt32,now:Date=Date())->[NetworkReviewItem] {
        var items:[String:NetworkReviewItem]=[:]
        for event in events where event.app.uid==uid && event.app.controllable && event.direction == .outbound && event.action == .allow && event.host != "?" {
            let host=event.host.lowercased()
            if log.isSeen(NetworkReviewKey(appID:event.app.id,host:host)) || covered(app:event.app,host:host,rules:rules,now:now) {continue}
            if var item=items[event.app.id] {
                item.connections+=1;item.latest=max(item.latest,event.date)
                if item.hosts.count<50 && !item.hosts.contains(host) {item.hosts.append(host)}
                items[event.app.id]=item
            } else {
                items[event.app.id]=NetworkReviewItem(app:event.app,hosts:[host],connections:1,latest:event.date)
            }
        }
        return items.values.sorted{a,b in a.latest==b.latest ? a.app.name<b.app.name:a.latest>b.latest}
    }
}
