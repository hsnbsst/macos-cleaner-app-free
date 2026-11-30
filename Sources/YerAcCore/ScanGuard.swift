import Foundation
import Darwin

public struct ScanResources: Codable {
    public var available: Int64?
    public var resident: UInt64?
    public var swap: UInt64?
    public init(available: Int64?, resident: UInt64?, swap: UInt64?) { self.available = available; self.resident = resident; self.swap = swap }
    public static func current(path: String = NSHomeDirectory()) -> ScanResources {
        var info = mach_task_basic_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
        }
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0
        return ScanResources(available: DiskReading.current(path: path)?.available, resident: status == KERN_SUCCESS ? info.resident_size : nil, swap: swapOK ? swap.xsu_used : nil)
    }
}
public enum ScanStop: String, Codable {
    case lowDisk, diskDecrease, memory, time, entries, cancelled
    public var message: String {
        switch self {
        case .lowDisk: return L("Koruma: boş disk alanı 5 GB’ın altında. Tarama durduruldu.")
        case .diskDecrease: return L("Koruma: tarama sırasında boş disk alanı 256 MB’tan fazla azaldı. Tarama durduruldu; başka işlemler de alan kullanıyor olabilir.")
        case .memory: return L("Koruma: uygulamanın bellek kullanımı sınırı aştı. Tarama durduruldu.")
        case .time: return L("Koruma: tarama süresi sınırına ulaşıldı. Daha dar bir klasör seç.")
        case .entries: return L("Koruma: tarama öğe sınırına ulaşıldı. Daha dar bir klasör seç.")
        case .cancelled: return L("Tarama durduruldu; sonuçlar eksik olabilir.")
        }
    }
}
public struct ScanReport: Codable {
    public var version = "1.3.1"
    public var started: Date
    public var elapsed: Double
    public var entries: Int
    public var before: ScanResources
    public var latest: ScanResources
    public var peakResident: UInt64
    public var stop: ScanStop?
}
/// Only aggregate counters are retained; no paths, filenames, or contents.
public final class ScanGuard: @unchecked Sendable {
    private let lock = NSLock()
    private let probe: () -> ScanResources
    private let clock: () -> Double
    private let started = Date()
    private let startTime: Double
    private let before: ScanResources
    private var latest: ScanResources
    private var peak: UInt64
    private var count = 0
    private var reason: ScanStop?
    private var lastProbe: Double
    private let maxEntries: Int
    private let maxSeconds: Double
    public init(path: String = NSHomeDirectory(), maxEntries: Int = 100_000, maxSeconds: Double = 45,
                probe: (() -> ScanResources)? = nil, clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.probe = probe ?? { ScanResources.current(path: path) }; self.clock = clock
        self.maxEntries = maxEntries; self.maxSeconds = maxSeconds
        let first = self.probe(); before = first; latest = first; peak = first.resident ?? 0
        startTime = clock(); lastProbe = startTime - 1
    }
    @discardableResult public func check(entry: Bool = false, force: Bool = false) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if reason != nil { return false }
        if entry { count += 1 }
        let now = clock()
        if count > maxEntries { reason = .entries; return false }
        if now - startTime > maxSeconds { reason = .time; return false }
        if force || now - lastProbe >= 0.25 {
            latest = probe(); lastProbe = now; peak = max(peak, latest.resident ?? 0)
            if let free = latest.available, free < 5_000_000_000 { reason = .lowDisk }
            if reason == nil, let first = before.available, let free = latest.available, first - free > 256_000_000 { reason = .diskDecrease }
            if reason == nil, let memory = latest.resident,
               memory > 512 * 1024 * 1024 || memory > (before.resident ?? memory) + 256 * 1024 * 1024 { reason = .memory }
        }
        return reason == nil
    }
    public func cancel() { lock.lock(); if reason == nil { reason = .cancelled }; lock.unlock() }
    public var report: ScanReport {
        lock.lock(); defer { lock.unlock() }
        return ScanReport(started: started, elapsed: max(0, clock() - startTime), entries: count, before: before, latest: latest, peakResident: peak, stop: reason)
    }
}

public enum LocalFiles {
    public static func metadata(_ url: URL) -> stat? {
        var s = stat(); return lstat(url.path, &s) == 0 ? s : nil
    }
    public static func local(_ url: URL) -> Bool {
        guard let s = metadata(url), s.st_flags & UInt32(SF_DATALESS) == 0 else { return false }
        return !url.pathComponents.contains { c in
            let name = c.lowercased()
            return ["cloudstorage", "mobile documents", "com~apple~clouddocs", "dropbox", "google drive", "googledrive"].contains(name) || name.hasPrefix("onedrive")
        }
    }
    public static func read(_ url: URL, limit: Int) -> Data? {
        guard local(url), let s = metadata(url), s.st_mode & UInt16(S_IFMT) == S_IFREG, s.st_size >= 0, s.st_size <= limit else { return nil }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }; defer { close(fd) }
        var current = stat()
        guard fstat(fd, &current) == 0, current.st_ino == s.st_ino, current.st_dev == s.st_dev,
              current.st_mode & UInt16(S_IFMT) == S_IFREG, current.st_flags & UInt32(SF_DATALESS) == 0,
              current.st_size >= 0, current.st_size <= limit else { return nil }
        var data = Data(count: limit + 1)
        let size = data.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, limit + 1) }
        guard size >= 0, size <= limit else { return nil }
        data.count = size; return data
    }
    public static func children(_ root: URL, limit: Int = 4096, cancellation: Cancellation = Cancellation()) -> [URL]? {
        guard local(root), let original = metadata(root), original.st_mode & UInt16(S_IFMT) == S_IFDIR else { return nil }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var current = stat()
        guard fstat(fd, &current) == 0, current.st_dev == original.st_dev, current.st_ino == original.st_ino,
              current.st_flags & UInt32(SF_DATALESS) == 0, let directory = fdopendir(fd) else { close(fd); return nil }
        defer { closedir(directory) }
        var result: [URL] = []
        while !cancellation.isCancelled {
            errno = 0
            guard let entry = readdir(directory) else { return errno == 0 ? result : nil }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(validatingUTF8: $0) } }
            guard let name else { return nil }
            if name == "." || name == ".." { continue }
            guard result.count < limit else { return nil }
            result.append(root.appendingPathComponent(name))
        }
        return nil
    }
}
