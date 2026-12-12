import Foundation
import Security
public enum FanService {
    public static let label = "com.kustasoft.yerac.fans"
    public static let plist = label + ".plist"
    public static let helperIdentifier = "com.kustasoft.yerac.fan-helper"
    public static func team() -> String? {
        var code: SecCode?, staticCode: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &code)==errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode)==errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue:kSecCSSigningInformation), &info)==errSecSuccess,
              let data=info as? [String:Any], let team=data[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of:"^[A-Z0-9]{10}$",options:.regularExpression) != nil else { return nil }
        return team
    }
    public static func requirement(identifier: String, team: String) -> String {
        "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    }
}
@objc public protocol FanControlIPC {
    func heartbeat(reply: @escaping (Data) -> Void)
    func setMode(_ mode: String, reply: @escaping (Data) -> Void)
    func setManual(_ data: Data, reply: @escaping (Data) -> Void)
    func releaseControl(reply: @escaping (Data) -> Void)
}
