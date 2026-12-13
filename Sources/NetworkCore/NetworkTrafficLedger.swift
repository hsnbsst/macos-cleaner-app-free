import Foundation

public struct NetworkDailyTraffic:Codable,Equatable,Sendable {
    public var inbound:UInt64=0,outbound:UInt64=0
    public init(inbound:UInt64=0,outbound:UInt64=0){self.inbound=inbound;self.outbound=outbound}
}
public struct NetworkTrafficLedger:Codable,Equatable,Sendable {
    public private(set) var days:[String:[String:NetworkDailyTraffic]]=[:]   // appID -> "yyyy-MM-dd" -> totals
    public private(set) var names:[String:String]=[:]                          // appID -> latest app name
    public private(set) var counted:[UUID:NetworkDailyTraffic]=[:]             // bytes already counted per event id
    public init(){}
    public static func dayKey(_ date:Date,calendar:Calendar = .current)->String {
        let parts=calendar.dateComponents([.year,.month,.day],from:date)
        return pad(parts.year ?? 0,4)+"-"+pad(parts.month ?? 0,2)+"-"+pad(parts.day ?? 0,2)
    }
    private static func pad(_ value:Int,_ width:Int)->String {
        let digits=String(value);return String(repeating:"0",count:max(0,width-digits.count))+digits
    }
    private static func sum(_ a:NetworkDailyTraffic,_ b:NetworkDailyTraffic)->NetworkDailyTraffic {
        NetworkDailyTraffic(inbound:NetworkAppSummary.add(a.inbound,b.inbound),outbound:NetworkAppSummary.add(a.outbound,b.outbound))
    }
    @discardableResult public mutating func record(_ events:[NetworkEvent],now:Date=Date(),calendar:Calendar = .current)->Bool {
        let key=Self.dayKey(now,calendar:calendar)
        var changed=false
        for event in events {
            let current=NetworkDailyTraffic(inbound:event.inbound,outbound:event.outbound)
            let before=counted[event.id] ?? NetworkDailyTraffic()
            let delta=NetworkDailyTraffic(inbound:event.inbound>before.inbound ? event.inbound-before.inbound:0,outbound:event.outbound>before.outbound ? event.outbound-before.outbound:0)
            if delta.inbound>0 || delta.outbound>0 {
                days[event.app.id,default:[:]][key]=Self.sum(days[event.app.id]?[key] ?? NetworkDailyTraffic(),delta);changed=true
            }
            if counted[event.id] != current {counted[event.id]=current;changed=true}
            if names[event.app.id] != event.app.name {names[event.app.id]=event.app.name;changed=true}
        }
        let ids=Set(events.map(\.id))
        let countedBefore=counted.count
        counted=counted.filter{ids.contains($0.key)}
        if counted.count != countedBefore {changed=true}
        prune(now:now,calendar:calendar)
        return changed
    }
    public mutating func prune(now:Date=Date(),calendar:Calendar = .current) {
        let cutoffDate=calendar.date(byAdding:.day,value:-400,to:now) ?? now.addingTimeInterval(-400*86400)
        let cutoff=Self.dayKey(cutoffDate,calendar:calendar)
        var kept:[String:[String:NetworkDailyTraffic]]=[:]
        for (app,byDay) in days {
            let recent=byDay.filter{$0.key>=cutoff}
            if !recent.isEmpty {kept[app]=recent}
        }
        days=kept
        names=names.filter{kept[$0.key] != nil}
    }
    public func weekly(appID:String?,weeks:Int=12,now:Date=Date(),calendar:Calendar = .current)->[(start:Date,traffic:NetworkDailyTraffic)] {
        guard weeks>0 else{return []}
        let today=calendar.startOfDay(for:now)
        var buckets:[(start:Date,traffic:NetworkDailyTraffic)]=[]
        for i in 0..<weeks {
            let back=7*(weeks-1-i)
            var sum=NetworkDailyTraffic()
            for offset in 0..<7 {
                let day=calendar.date(byAdding:.day,value:-(back+offset),to:today) ?? today
                sum=Self.sum(sum,dayTraffic(appID:appID,key:Self.dayKey(day,calendar:calendar)))
            }
            let start=calendar.date(byAdding:.day,value:-(back+6),to:today) ?? today
            buckets.append((start:start,traffic:sum))
        }
        return buckets
    }
    public func total(appID:String?)->NetworkDailyTraffic {
        let apps=appID.map{[$0]} ?? Array(days.keys)
        var sum=NetworkDailyTraffic()
        for app in apps {for traffic in (days[app] ?? [:]).values {sum=Self.sum(sum,traffic)}}
        return sum
    }
    private func dayTraffic(appID:String?,key:String)->NetworkDailyTraffic {
        let apps=appID.map{[$0]} ?? Array(days.keys)
        var sum=NetworkDailyTraffic()
        for app in apps {if let traffic=days[app]?[key] {sum=Self.sum(sum,traffic)}}
        return sum
    }
}
