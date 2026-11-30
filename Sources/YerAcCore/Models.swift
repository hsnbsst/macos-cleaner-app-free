import Foundation
import Darwin

public enum CleanupCategory: String, Codable, CaseIterable {
    case cache, project, deviceSupport, oldLog, simulator
    public var title: String {
        switch self {
        case .cache: return L("Önbellekler ve geçici dosyalar")
        case .project: return L("Proje derleme çıktıları")
        case .deviceSupport: return L("Xcode cihaz destek dosyaları")
        case .oldLog: return L("Eski hata günlükleri")
        case .simulator: return L("Emülatör ve simülatör verileri")
        }
    }
    public var symbol: String {
        switch self {
        case .cache: return "sparkles"
        case .project: return "hammer"
        case .deviceSupport: return "iphone.and.arrow.forward"
        case .oldLog: return "doc.text"
        case .simulator: return "iphone.gen3.radiowaves.left.and.right"
        }
    }
}

public enum Operation: Codable, Equatable {
    case files
    case simulator(id: String, unavailable: Bool)
    case android(name: String)
}

public struct FileStamp: Codable, Equatable {
    public let device: UInt64
    public let inode: UInt64
    public static func read(_ url: URL) -> FileStamp? {
        var value = stat()
        guard url.path.withCString({ lstat($0, &value) }) == 0,
              value.st_mode & mode_t(S_IFMT) != mode_t(S_IFLNK) else { return nil }
        return FileStamp(device: UInt64(bitPattern: Int64(value.st_dev)), inode: value.st_ino)
    }
}

public struct Candidate: Identifiable, Codable {
    public let id: String
    public let title: String
    public let detail: String
    public let path: String
    public let category: CleanupCategory
    public let bytes: Int64
    public let fileCount: Int
    public let protectedCount: Int
    public let review: Bool
    public let operation: Operation
    public let project: String?
    public let stamp: FileStamp?

    public init(title: String, detail: String, path: String, category: CleanupCategory, bytes: Int64,
                fileCount: Int = 0, protectedCount: Int = 0, review: Bool = false,
                operation: Operation = .files, project: String? = nil, stamp: FileStamp? = nil) {
        self.id = path
        self.title = title; self.detail = detail; self.path = path; self.category = category
        self.bytes = bytes; self.fileCount = fileCount; self.protectedCount = protectedCount
        self.review = review; self.operation = operation; self.project = project; self.stamp = stamp
    }
}

public struct DiskReading: Codable, Equatable {
    public var total: Int64
    public var available: Int64
    public var usedFraction: Double { total > 0 ? Double(total - available) / Double(total) : 0 }
    public var freePercent: Double { total > 0 ? Double(available) / Double(total) * 100 : 100 }
    public func needsWarning(percent: Double, minimumGB: Double) -> Bool {
        total > 0 && (freePercent <= percent || Double(available) <= minimumGB * 1_000_000_000)
    }
    public static func current(path: String = NSHomeDirectory()) -> DiskReading? {
        var s = statfs()
        guard path.withCString({ statfs($0, &s) }) == 0 else { return nil }
        return DiskReading(total: Int64(s.f_blocks) * Int64(s.f_bsize), available: Int64(s.f_bavail) * Int64(s.f_bsize))
    }
    public init(total: Int64, available: Int64) { self.total = total; self.available = available }
}

public struct ScanOutput {
    public var items: [Candidate] = []
    public var notices: [String] = []
    public var protectedCount = 0
    public var flutterProjects = 0
    public var nextProjects = 0
    public var directoriesVisited = 0
    public var cancelled = false
    public var report: ScanReport?
    public init() {}
}

public struct CleanupRecord: Codable, Identifiable {
    public var id = UUID()
    public var date = Date()
    public var requestedBytes: Int64 = 0
    public var freedBytes: Int64 = 0
    public var removed: [String] = []
    public var skipped: [String] = []
    public var errors: [String] = []
    public var movedToTrash: Bool? = nil
    public init() {}
}

public final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    public init() {}
    public func cancel() { lock.lock(); value = true; lock.unlock() }
    public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

public func byteText(_ bytes: Int64, language: AppLanguage = .current) -> String {
    guard bytes > 0 else { return L10n.text("0 bayt", language: language) }
    let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    var amount = Double(bytes), index = 0
    while amount >= 1000 && index < units.count - 1 { amount /= 1000; index += 1 }
    let formatter = NumberFormatter()
    formatter.locale = language.locale; formatter.numberStyle = .decimal
    formatter.usesGroupingSeparator = false
    formatter.minimumFractionDigits = 0; formatter.maximumFractionDigits = index == 0 ? 0 : 2
    return "\(formatter.string(from: NSNumber(value: amount)) ?? String(amount)) \(units[index])"
}

extension URL {
    public func samePath(as other: URL) -> Bool { standardizedFileURL.path == other.standardizedFileURL.path }
    public func isWithin(_ root: URL) -> Bool {
        let p = standardizedFileURL.path, r = root.standardizedFileURL.path
        return p == r || p.hasPrefix(r + "/")
    }
}

public struct CommandResult {
    public let status: Int32
    public let data: Data
    public var text: String { String(data: data, encoding: .utf8) ?? "" }
}

public enum Command {
    public static func run(_ executable: String, _ arguments: [String], cwd: URL? = nil, timeout: Double = 15, maxOutputBytes: Int = 4_000_000) -> CommandResult {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: executable); p.arguments = arguments
        p.currentDirectoryURL = cwd; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment; environment["GIT_OPTIONAL_LOCKS"] = "0"
        p.environment = environment
        do { try p.run() } catch { return CommandResult(status: -1, data: Data()) }
        let watchdog = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        var data = Data(), readStatus: Int32?
        do {
            while let chunk = try pipe.fileHandleForReading.read(upToCount: 65_536), !chunk.isEmpty {
                if data.count + chunk.count > maxOutputBytes { readStatus = -2; break }
                data.append(chunk)
            }
        } catch { readStatus = -3 }
        if readStatus != nil, p.isRunning { p.terminate() }
        try? pipe.fileHandleForReading.close()
        p.waitUntilExit(); watchdog.cancel()
        return CommandResult(status: readStatus ?? p.terminationStatus, data: data)
    }
}
