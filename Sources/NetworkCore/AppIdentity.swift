import Foundation
import Security
import CryptoKit

public enum AppIdentity {
    private static let offline=SecCSFlags.noNetworkAccess.union(SecCSFlags(rawValue:kSecCSDoNotValidateResources))
    private static let ownTeam:String? = {
        var code:SecCode?,staticCode:SecStaticCode?,info:CFDictionary?
        guard SecCodeCopySelf([],&code)==errSecSuccess,let code,SecCodeCopyStaticCode(code,[],&staticCode)==errSecSuccess,let staticCode,
              SecCodeCopySigningInformation(staticCode,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==errSecSuccess else{return nil}
        return (info as? [String:Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }()
    /// Audit tokens are supplied by the kernel, never supplied by the host UI.
    public static func resolve(audit:Data)->NetworkApp? {
        guard audit.count==32 else{return nil}
        let uid=audit.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:4,as:UInt32.self)}
        var guest:SecCode?,code:SecStaticCode?,info:CFDictionary?
        guard SecCodeCopyGuestWithAttributes(nil,[kSecGuestAttributeAudit as String:audit] as CFDictionary,[],&guest)==errSecSuccess,let guest,
              SecCodeCheckValidity(guest,.noNetworkAccess,nil)==errSecSuccess,SecCodeCopyStaticCode(guest,[],&code)==errSecSuccess,let code,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==errSecSuccess,
              let values=info as? [String:Any],let executable=values[kSecCodeInfoMainExecutable as String] as? URL else{return nil}
        let team=values[kSecCodeInfoTeamIdentifier as String] as? String
        var path=executable.standardizedFileURL
        // Group signed browser helpers under the outer application, only when both signatures share a team.
        if let team {
            for index in path.pathComponents.indices where path.pathComponents[index].hasSuffix(".app") {
                let candidate=URL(fileURLWithPath:NSString.path(withComponents:Array(path.pathComponents.prefix(index+1))))
                if let identity=staticIdentity(candidate,uid:uid),identity.team==team {path=candidate;break}
            }
        }
        guard let value=staticIdentity(path,uid:uid) else{return nil}
        return value.app
    }
    private static func staticIdentity(_ path:URL,uid:UInt32)->(app:NetworkApp,team:String?)? {
        var code:SecStaticCode?,info:CFDictionary?,req:SecRequirement?,text:CFString?
        guard SecStaticCodeCreateWithPath(path as CFURL,[],&code)==errSecSuccess,let code,
              SecStaticCodeCheckValidity(code,offline,nil)==errSecSuccess,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==errSecSuccess,
              SecCodeCopyDesignatedRequirement(code,[],&req)==errSecSuccess,let req,
              SecRequirementCopyString(req,[],&text)==errSecSuccess,let text,let values=info as? [String:Any] else{return nil}
        let identifier=values[kSecCodeInfoIdentifier as String] as? String ?? "",team=values[kSecCodeInfoTeamIdentifier as String] as? String
        var apple:SecRequirement?
        SecRequirementCreateWithString("anchor apple" as CFString,[],&apple)
        let isApple=apple.map{SecStaticCodeCheckValidity(code,offline,$0)==errSecSuccess} ?? false
        let protected=isApple || (ownTeam != nil && team==ownTeam && [NetworkService.host,NetworkService.identifier].contains(identifier)) || uid<500 || path.path.hasPrefix("/System/") || path.path.hasPrefix("/usr/")
        let digest=SHA256.hash(data:Data("\(uid)\n\(path.path)\n\(text)".utf8)).map{String(format:"%02x",$0)}.joined()
        let name=path.deletingPathExtension().lastPathComponent
        return (NetworkApp(id:digest,name:String(name.prefix(128)),path:path.path,uid:uid,controllable:!protected),team)
    }
}
