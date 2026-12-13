import Foundation

public enum NetworkDomain {
    static let twoPartSuffixes:Set<String>=["co.uk","org.uk","ac.uk","gov.uk","me.uk","com.tr","net.tr","org.tr","gov.tr","edu.tr","gen.tr","bel.tr","k12.tr","av.tr","com.au","net.au","org.au","edu.au","co.jp","ne.jp","or.jp","ac.jp","co.nz","com.br","com.cn","co.in","co.kr","com.mx","co.za","com.sg","com.hk","com.tw","com.ar"]
    public static func registrable(_ host:String)->String {
        var value=host.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasSuffix(".") {value.removeLast()}
        if value.isEmpty || value == "?" || value.contains(":") {return value}
        let labels=value.split(separator:".",omittingEmptySubsequences:false).map(String.init)
        if labels.count==4 && labels.allSatisfy({!$0.isEmpty && $0.allSatisfy{("0"..."9").contains($0)}}) {return value}
        if labels.count<=2 {return value}
        let last2=labels.suffix(2).joined(separator:".")
        return twoPartSuffixes.contains(last2) ? labels.suffix(3).joined(separator:".") : last2
    }
}
public struct NetworkDomainSummary:Identifiable,Sendable {
    public var id:String{domain}
    public let domain:String
    public var hosts:[String]=[]
    public var appIDs:Set<String>=[]
    public var connections:Int=0,blocked:Int=0
    public var inbound:UInt64=0,outbound:UInt64=0
    public var latest:Date=Date.distantPast
    public init(domain:String){self.domain=domain}
    public static func aggregate(_ events:[NetworkEvent])->[NetworkDomainSummary]{
        var groups:[String:NetworkDomainSummary]=[:]
        for event in events {
            let domain=NetworkDomain.registrable(event.host)
            var group=groups[domain] ?? NetworkDomainSummary(domain:domain)
            let host=event.host.lowercased()
            if group.hosts.count<50 && !group.hosts.contains(host) {group.hosts.append(host)}
            group.appIDs.insert(event.app.id)
            group.connections+=1;if event.action == .block{group.blocked+=1}
            group.inbound=NetworkAppSummary.add(group.inbound,event.inbound);group.outbound=NetworkAppSummary.add(group.outbound,event.outbound)
            group.latest=max(group.latest,event.date)
            groups[domain]=group
        }
        return groups.values.sorted{a,b in a.latest==b.latest ? a.domain<b.domain:a.latest>b.latest}
    }
}
