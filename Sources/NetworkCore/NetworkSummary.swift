import Foundation

public struct NetworkAppSummary:Identifiable,Sendable {
    public var id:String{app.id}
    public let app:NetworkApp
    public var connections:Int=0,blocked:Int=0,inbound:UInt64=0,outbound:UInt64=0
    public var latest:Date=Date.distantPast
    public init(app:NetworkApp){self.app=app}
    public static func aggregate(_ events:[NetworkEvent])->[NetworkAppSummary]{
        var groups:[String:NetworkAppSummary]=[:]
        for event in events {
            var group=groups[event.app.id] ?? NetworkAppSummary(app:event.app)
            group.connections+=1;if event.action == .block{group.blocked+=1}
            group.inbound=add(group.inbound,event.inbound);group.outbound=add(group.outbound,event.outbound);group.latest=max(group.latest,event.date)
            groups[event.app.id]=group
        }
        return groups.values.sorted{$0.latest>$1.latest}
    }
    public static func add(_ a:UInt64,_ b:UInt64)->UInt64{let sum=a.addingReportingOverflow(b);return sum.overflow ? UInt64.max:sum.partialValue}
}
