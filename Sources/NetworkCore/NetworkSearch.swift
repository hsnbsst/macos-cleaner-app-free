import Foundation

public struct NetworkSearch:Equatable,Sendable {
    public var apps:[String]=[],hosts:[String]=[],ports:[Int]=[],status:NetworkAction?=nil,terms:[String]=[]
    public var direction:NetworkDirection?=nil,countries:[String]=[]
    static let prefixes:Set<String>=["uyg","app","alan","host","port","durum","status","yön","yon","dir","ülke","ulke","country"]
    public init(_ query:String){
        for token in query.split(whereSeparator:{$0.isWhitespace || $0.isNewline}).map(String.init) {
            guard let colon=token.firstIndex(of:":") else{terms.append(token);continue}
            let prefix=token[..<colon].lowercased(),value=String(token[token.index(after:colon)...])
            guard Self.prefixes.contains(prefix) else{terms.append(token);continue}
            guard !value.isEmpty else{continue}
            switch prefix {
            case "uyg","app": apps.append(value)
            case "alan","host": hosts.append(value)
            case "port":
                if let port=Int(value),(1...65535).contains(port) {ports.append(port)} else {terms.append(token)}
            case "yön","yon","dir":
                switch value.lowercased() {
                case "gelen","inbound","in": direction = .inbound
                case "giden","outbound","out": direction = .outbound
                default: terms.append(token)
                }
            case "ülke","ulke","country":
                let code=value.uppercased()
                if code.range(of:"^[A-Z]{2}$",options:.regularExpression) != nil {countries.append(code)} else {terms.append(token)}
            default:
                switch value.lowercased() {
                case "engellendi","engelli","blocked","block": status = .block
                case "izinli","izin","allowed","allow": status = .allow
                default: terms.append(token)
                }
            }
        }
    }
    public var isEmpty:Bool {apps.isEmpty && hosts.isEmpty && ports.isEmpty && status == nil && direction == nil && countries.isEmpty && terms.isEmpty}
    public func matches(_ event:NetworkEvent)->Bool {matches(event,country:{_ in nil})}
    /// Country codes come from the caller's IP lookup; with a country filter, events without a known country never match.
    public func matches(_ event:NetworkEvent,country:(NetworkEvent)->String?)->Bool {
        let fields=[event.app.name,event.app.path,event.host,event.transport]
        let appOK=apps.allSatisfy{event.app.name.localizedCaseInsensitiveContains($0)}
        let hostOK=hosts.allSatisfy{event.host.localizedCaseInsensitiveContains($0)}
        let portOK=ports.isEmpty || (event.port.map{ports.contains($0)} ?? false)
        let statusOK=status==nil || status==event.action
        let termOK=terms.allSatisfy{term in fields.contains{$0.localizedCaseInsensitiveContains(term)}}
        let directionOK=direction==nil || direction==event.direction
        let countryOK=countries.isEmpty || (country(event).map{countries.contains($0.uppercased())} ?? false)
        return appOK && hostOK && portOK && statusOK && termOK && directionOK && countryOK
    }
    public func matches(_ rule:NetworkRule)->Bool {
        let fields=[rule.app.name,rule.app.path,rule.host ?? ""]
        let appOK=apps.allSatisfy{rule.app.name.localizedCaseInsensitiveContains($0)}
        let hostOK=hosts.allSatisfy{h in rule.host.map{$0.localizedCaseInsensitiveContains(h)} ?? false}
        let portOK=ports.isEmpty || (rule.port.map{ports.contains($0)} ?? false)
        let statusOK=status==nil || status==rule.action
        let termOK=terms.allSatisfy{term in fields.contains{$0.localizedCaseInsensitiveContains(term)}}
        let directionOK=direction==nil || direction==rule.direction
        // Rules carry no country, so any country filter excludes them.
        return appOK && hostOK && portOK && statusOK && termOK && directionOK && countries.isEmpty
    }
}
