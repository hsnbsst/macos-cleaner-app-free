import Foundation

/// Domain and IPv4 blocklist parsed from hosts files, plain lists, adblock-style `||domain^` lines, and CIDR ranges.
public struct NetworkBlocklist:Codable,Equatable,Sendable {
    public var name:String
    public private(set) var domains:Set<String>=[]
    /// Masked network address -> prefix lengths present for that network.
    public private(set) var cidrs:[UInt32:Set<UInt8>]=[:]
    /// Every prefix length in `cidrs`; only lengths 8...32 are ever stored.
    public private(set) var prefixes:Set<UInt8>=[]
    enum Entry {case domain(String),cidr(UInt32,UInt8)}
    static let reserved:Set<String>=["localhost","localhost.localdomain","local","broadcasthost","ip6-localhost","0.0.0.0"]
    public init(name:String){self.name=name}
    public var count:Int {domains.count+cidrs.values.reduce(0){$0+$1.count}}
    /// Lines are parsed one entry each; parsing stops once `maxEntries` unique entries exist.
    /// `#` and `;` start a comment anywhere on a line, which is safe because neither can appear in a domain or IPv4 literal.
    public static func parse(_ text:String,name:String,maxEntries:Int=300_000)->NetworkBlocklist {
        var list=NetworkBlocklist(name:name),total=0
        for line in text.split(whereSeparator:{$0.isNewline}) {
            guard total<maxEntries else{break}
            switch entry(line) {
            case .domain(let domain)?: if list.domains.insert(domain).inserted {total+=1}
            case .cidr(let network,let prefix)?: if list.insertCIDR(network,prefix) {total+=1}
            case nil: continue
            }
        }
        return list
    }
    public func matches(host:String?)->Bool {
        guard var value=host?.lowercased().trimmingCharacters(in:.whitespacesAndNewlines),!value.isEmpty else{return false}
        if value.hasSuffix(".") {value.removeLast()}
        if let address=Self.ipv4(value) {return prefixes.contains{cidrs[address & Self.mask($0)]?.contains($0) ?? false}}
        guard !domains.isEmpty else{return false}
        // Walk parent domains: a.b.c.d checks a.b.c.d, b.c.d, c.d and stops before the bare TLD `d`, which never has a dot.
        var rest=Substring(value)
        while true {
            if domains.contains(String(rest)) {return true}
            guard let dot=rest.firstIndex(of:".") else{return false}
            rest=rest[rest.index(after:dot)...]
        }
    }
    public mutating func merge(_ other:NetworkBlocklist) {
        domains.formUnion(other.domains)
        for (network,lengths) in other.cidrs {cidrs[network,default:[]].formUnion(lengths)}
        prefixes.formUnion(other.prefixes)
    }
    @discardableResult mutating func insertCIDR(_ network:UInt32,_ prefix:UInt8)->Bool {
        let inserted=cidrs[network,default:[]].insert(prefix).inserted
        prefixes.insert(prefix)
        return inserted
    }
    static func entry(_ line:Substring)->Entry? {
        var body=line
        if let cut=body.firstIndex(where:{$0=="#" || $0==";"}) {body=body[..<cut]}
        let tokens=body.split(whereSeparator:{$0==" " || $0=="\t"}).map(String.init)
        guard let first=tokens.first else{return nil}
        // Hosts format: the first field is an IP address (sinkhole or otherwise), so the hostname is the second field.
        var value=(tokens.count>1 && (first.contains(":") || ipv4(first) != nil) ? tokens[1]:first).lowercased()
        if value.hasPrefix("||") {value.removeFirst(2)}
        if let caret=value.firstIndex(of:"^") {value=String(value[..<caret])}
        if value.hasSuffix(".") {value.removeLast()}
        guard !value.isEmpty,!reserved.contains(value) else{return nil}
        if let slash=value.firstIndex(of:"/") {
            guard let network=ipv4(String(value[..<slash])),let prefix=UInt8(String(value[value.index(after:slash)...])),(8...32).contains(prefix) else{return nil}
            return .cidr(network & mask(prefix),prefix)
        }
        if let address=ipv4(value) {return .cidr(address,32)}
        return isDomain(value) ? .domain(value):nil
    }
    static func isDomain(_ value:String)->Bool {
        value.count<=253 && value.contains(".") && value.range(of:"^[a-z0-9.-]+$",options:.regularExpression) != nil &&
        !value.split(separator:".",omittingEmptySubsequences:false).contains(where:{$0.isEmpty})
    }
    static func ipv4(_ text:String)->UInt32? {
        let parts=text.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==4 else{return nil}
        var value:UInt32=0
        for part in parts {
            guard !part.isEmpty,part.count<=3,part.allSatisfy({$0.isASCII && $0.isNumber}),let byte=UInt8(part) else{return nil}
            value=value<<8|UInt32(byte)
        }
        return value
    }
    static func mask(_ prefix:UInt8)->UInt32 {prefix==0 ? 0:UInt32.max << (32-UInt32(prefix))}
}
