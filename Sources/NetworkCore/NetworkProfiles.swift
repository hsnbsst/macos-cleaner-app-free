import Foundation

public struct NetworkProfile:Codable,Identifiable,Equatable,Sendable {
    public var id:UUID
    public var name:String
    public var rules:[NetworkRule]
    public var networks:[String]   // Wi-Fi names that auto-select it
    public init(id:UUID=UUID(),name:String,rules:[NetworkRule]=[],networks:[String]=[]){self.id=id;self.name=name;self.rules=rules;self.networks=networks}
}
public struct NetworkProfileSet:Codable,Equatable,Sendable {
    public private(set) var profiles:[NetworkProfile]
    public private(set) var active:UUID
    public var automatic:Bool=false
    public static let maxProfiles=10
    public init(defaultName:String,rules:[NetworkRule]){
        let profile=NetworkProfile(name:defaultName.trimmingCharacters(in:.whitespacesAndNewlines),rules:rules)
        profiles=[profile];active=profile.id
    }
    static func cleanName(_ name:String)throws->String {
        let value=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...40).contains(value.count) else{throw NetworkFailure.invalid}
        return value
    }
    private func isTaken(_ name:String,except id:UUID?=nil)->Bool {
        profiles.contains{$0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame}
    }
    /// Copies only permanent rules of `copying`, with fresh rule ids.
    public mutating func add(name:String,copying:UUID?=nil)throws->NetworkProfile {
        guard profiles.count<Self.maxProfiles else{throw NetworkFailure.invalid}
        let value=try Self.cleanName(name)
        guard !isTaken(value) else{throw NetworkFailure.invalid}
        var rules:[NetworkRule]=[]
        if let copying {
            guard let source=profiles.first(where:{$0.id==copying}) else{throw NetworkFailure.invalid}
            rules=source.rules.filter{$0.expires==nil}.map{rule -> NetworkRule in var copy=rule;copy.id=UUID();return copy}
        }
        let profile=NetworkProfile(name:value,rules:rules)
        profiles.append(profile)
        return profile
    }
    public mutating func rename(_ id:UUID,to name:String)throws {
        guard let index=profiles.firstIndex(where:{$0.id==id}) else{throw NetworkFailure.invalid}
        let value=try Self.cleanName(name)
        guard !isTaken(value,except:id) else{throw NetworkFailure.invalid}
        profiles[index].name=value
    }
    /// The last profile and the active profile can never be removed.
    public mutating func remove(_ id:UUID)throws {
        guard profiles.count>1,id != active,let index=profiles.firstIndex(where:{$0.id==id}) else{throw NetworkFailure.invalid}
        profiles.remove(at:index)
    }
    /// A Wi-Fi name belongs to one profile only: it is taken away from every other profile.
    public mutating func setNetworks(_ id:UUID,_ names:[String])throws {
        guard let index=profiles.firstIndex(where:{$0.id==id}) else{throw NetworkFailure.invalid}
        var cleaned:[String]=[]
        for name in names {
            let value=name.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !value.isEmpty,value.count<=32 else{throw NetworkFailure.invalid}
            if !cleaned.contains(value) {cleaned.append(value)}
        }
        guard cleaned.count<=20 else{throw NetworkFailure.invalid}
        for other in profiles.indices where other != index {profiles[other].networks.removeAll{cleaned.contains($0)}}
        profiles[index].networks=cleaned
    }
    public mutating func storeActiveRules(_ rules:[NetworkRule]) {
        guard let index=profiles.firstIndex(where:{$0.id==active}) else{return}
        profiles[index].rules=rules.filter{$0.expires==nil}
    }
    public mutating func activate(_ id:UUID)throws->[NetworkRule] {
        guard let index=profiles.firstIndex(where:{$0.id==id}) else{throw NetworkFailure.invalid}
        active=id
        return profiles[index].rules
    }
    public func profile(forNetwork name:String?)->UUID? {
        guard let name else{return nil}
        return profiles.first{$0.networks.contains(name)}?.id
    }
    public var activeProfile:NetworkProfile {profiles.first{$0.id==active} ?? profiles[0]}
}
