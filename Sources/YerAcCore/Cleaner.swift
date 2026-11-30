import Foundation

public enum CleanupError: LocalizedError {
    case unsafe, changed, cancelled, protected, command
    public var errorDescription: String? {
        switch self {
        case .unsafe: return L("Dosya izin verilen kapsamda değil veya sembolik bağlantı içeriyor.")
        case .changed: return L("Dosya taramadan sonra değişmiş. Yeniden tara.")
        case .cancelled: return L("Yönetici doğrulaması veya dosya silme işlemi tamamlanamadı.")
        case .protected: return L("Dosyalar güvenli biçimde doğrulanamadı; silinmedi.")
        case .command: return L("İşlem tamamlanamadı. Dosya veya cihaz korundu.")
        }
    }
}

public final class Cleaner {
    public let policy: SafetyPolicy
    private let processState: () -> ProcessState
    public init(policy: SafetyPolicy, processState: @escaping () -> ProcessState = { ProcessState() }) { self.policy = policy; self.processState = processState }

    public func clean(_ items: [Candidate], administrator: Bool = false, cancellation: Cancellation = Cancellation(), progress: (String) -> Void = { _ in }) -> CleanupRecord {
        var record = CleanupRecord()
        record.requestedBytes = items.reduce(0) { $0 + $1.bytes }
        let before = DiskReading.current(path: policy.home.path)?.available ?? 0
        for item in items {
            if cancellation.isCancelled { record.skipped.append(L("İşlem durduruldu. Kalan öğeler korundu.")); break }
            progress(item.title)
            do {
                try validate(item)
                if let reason = policy.busyReason(for: item, state: processState()) { record.skipped.append("\(item.title): \(reason)"); continue }
                switch item.operation {
                case .files:
                    let root = URL(fileURLWithPath: item.path)
                    let inspection = FileSafety.inspect(root, project: item.project.map { URL(fileURLWithPath: $0) }, cancellation: cancellation)
                    guard inspection.errors.isEmpty, !cancellation.isCancelled else { throw CleanupError.protected }
                    let parts = try FileSafety.removableParts(root: root, protecting: inspection.protected)
                    guard !parts.isEmpty else { record.skipped.append(L("%@: bütün dosyalar koruma altında.", item.title)); continue }
                    for part in parts {
                        guard part.isWithin(root), !inspection.protected.contains(where: { $0.isWithin(part) || part.isWithin($0) }), policy.hasNoSymlinkAncestors(part) else { throw CleanupError.unsafe }
                        do { try FileManager.default.removeItem(at: part) }
                        catch {
                            guard administrator else { throw error }
                            // Recheck root policy and all protected paths immediately before elevating.
                            guard policy.permits(item), policy.busyReason(for: item) == nil else { throw CleanupError.unsafe }
                            let fresh = FileSafety.inspect(root, project: item.project.map { URL(fileURLWithPath: $0) })
                            guard fresh.errors.isEmpty, !fresh.protected.contains(where: { $0.isWithin(part) || part.isWithin($0) }) else { throw CleanupError.protected }
                            try privilegedRemove(part: part, root: root, item: item)
                        }
                    }
                case .simulator(let id, let unavailable):
                    let result = Command.run("/usr/bin/xcrun", ["simctl", "list", "devices", "--json"], timeout: 20)
                    guard result.status == 0, let obj = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any], let groups = obj["devices"] as? [String: [[String: Any]]],
                          let current = groups.values.flatMap({ $0 }).first(where: { $0["udid"] as? String == id }),
                          current["state"] as? String == "Shutdown", (current["isAvailable"] as? Bool ?? false) == !unavailable else { throw CleanupError.changed }
                    guard Command.run("/usr/bin/xcrun", ["simctl", unavailable ? "delete" : "erase", id], timeout: 180).status == 0 else { throw CleanupError.command }
                case .android(let name):
                    let avd = URL(fileURLWithPath: item.path), ini = avd.deletingLastPathComponent().appendingPathComponent(name + ".ini")
                    guard let data = LocalFiles.read(ini, limit: 64_000), let text = String(data: data, encoding: .utf8), text.split(separator: "\n").contains(Substring("path=\(avd.path)")), policy.hasNoSymlinkAncestors(ini) else { throw CleanupError.unsafe }
                    try FileManager.default.removeItem(at: avd)
                    try FileManager.default.removeItem(at: ini)
                }
                record.removed.append(item.title)
            } catch { record.errors.append("\(item.title): \(error.localizedDescription)") }
        }
        let after = DiskReading.current(path: policy.home.path)?.available ?? before
        record.freedBytes = max(0, after - before)
        return record
    }

    public func validate(_ item: Candidate) throws {
        guard policy.permits(item) else { throw CleanupError.unsafe }
        guard let stamp = item.stamp, FileStamp.read(URL(fileURLWithPath: item.path)) == stamp else { throw CleanupError.changed }
    }

    private func privilegedRemove(part: URL, root: URL, item: Candidate) throws {
        guard item.operation == .files, [.cache, .deviceSupport, .oldLog].contains(item.category),
              policy.permits(item), part.isWithin(root), policy.hasNoSymlinkAncestors(part) else { throw CleanupError.unsafe }
        // Only scanner-validated, fixed cache scopes and old .err files can reach this helper.
        // Database files, applications, runtime installations and arbitrary user paths cannot.
        let command = try guardedRemovalCommand(part: part, root: root)
        let script = "do shell script \(appleScriptQuote(command)) with administrator privileges"
        let result = Command.run("/usr/bin/osascript", ["-e", script], timeout: 300)
        guard result.status == 0 else { throw CleanupError.cancelled }
        guard !FileManager.default.fileExists(atPath: part.path) else { throw CleanupError.command }
    }
    public func guardedRemovalCommand(part: URL, root: URL) throws -> String {
        guard part.isWithin(root), policy.hasNoSymlinkAncestors(part), policy.hasNoSymlinkAncestors(root) else { throw CleanupError.unsafe }
        func identity(_ url: URL) throws -> String {
            let result = Command.run("/usr/bin/stat", ["-f", "%d:%i:%m", url.path])
            let value = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.status == 0, value.range(of: #"^-?\d+:\d+:-?\d+$"#, options: .regularExpression) != nil else { throw CleanupError.changed }
            return value
        }
        func physicalParent(_ url: URL) throws -> String {
            let result = Command.run("/bin/pwd", ["-P"], cwd: url.deletingLastPathComponent())
            guard result.status == 0 else { throw CleanupError.changed }
            return result.text.trimmingCharacters(in: .newlines)
        }
        // These guards run AFTER the macOS authorization dialog. A path replaced
        // while the dialog is open cannot redirect privileged deletion elsewhere.
        let qRoot = shellQuote(root.path), qPart = shellQuote(part.path)
        let rootID = try shellQuote(identity(root)), partID = try shellQuote(identity(part))
        let rootParent = try shellQuote(physicalParent(root)), partParent = try shellQuote(physicalParent(part))
        let guards = [
            "test ! -L \(qRoot)", "test ! -L \(qPart)",
            "test \"$(/usr/bin/stat -f '%d:%i:%m' \(qRoot))\" = \(rootID)",
            "test \"$(/usr/bin/stat -f '%d:%i:%m' \(qPart))\" = \(partID)",
            "test \"$(cd -P \(shellQuote(root.deletingLastPathComponent().path)) && /bin/pwd -P)\" = \(rootParent)",
            "test \"$(cd -P \(shellQuote(part.deletingLastPathComponent().path)) && /bin/pwd -P)\" = \(partParent)"
        ]
        return (guards + ["/bin/rm -rf -- \(qPart)"]).joined(separator: " && ")
    }
    public func shellQuote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    private func appleScriptQuote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\t", with: "\\t") + "\""
    }
}
