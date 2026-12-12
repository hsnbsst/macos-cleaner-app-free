import Foundation
import Darwin
import CryptoKit

public enum ReviewScope: String, CaseIterable, Identifiable {
    case files, logs, applications
    public var id: String { rawValue }
    public var title: String {
        switch self { case .files: return L("Dosyalar"); case .logs: return L("Günlükler"); case .applications: return L("Uygulamalar") }
    }
}
public enum ReviewKind: String {
    case installer, large, old, log, application
    public var title: String {
        switch self {
        case .installer: return L("Kurulum dosyası · 14+ gün")
        case .large: return L("Büyük dosya · 100+ MB")
        case .old: return L("Son değişiklik · 180+ gün")
        case .log: return L("Eski günlük · 30+ gün")
        case .application: return L("Uygulama paketi")
        }
    }
}
fileprivate struct ReviewStamp: Equatable {
    let device: Int32, inode: UInt64, mode: UInt16, size: Int64
    let msec: Int, mnsec: Int, csec: Int, cnsec: Int
    init?(_ url: URL) {
        var s = stat(); guard lstat(url.path, &s) == 0 else { return nil }
        device = s.st_dev; inode = s.st_ino; mode = s.st_mode; size = s.st_size
        msec = s.st_mtimespec.tv_sec; mnsec = s.st_mtimespec.tv_nsec
        csec = s.st_ctimespec.tv_sec; cnsec = s.st_ctimespec.tv_nsec
    }
    var modified: Date { Date(timeIntervalSince1970: Double(msec) + Double(mnsec) / 1e9) }
    var regular: Bool { mode & UInt16(S_IFMT) == S_IFREG }
    var directory: Bool { mode & UInt16(S_IFMT) == S_IFDIR }
    var symlink: Bool { mode & UInt16(S_IFMT) == S_IFLNK }
}
public struct ReviewItem: Identifiable {
    public var id: String { url.path }
    public let url: URL, title: String, kind: ReviewKind, bytes: Int64, modified: Date
    public let blockedReason: String?
    fileprivate let root: URL, rootStamp: FileStamp, stamp: ReviewStamp, digest: String?
}
public struct ReviewScan {
    public var items: [ReviewItem] = []
    public var notices: [String] = []
    public init() {}
}
public struct ReviewResult {
    public var moved: [String] = []
    public var errors: [String] = []
    public init() {}
}
public enum ReviewError: LocalizedError {
    case unsafe, changed, busy, limit
    public var errorDescription: String? {
        switch self {
        case .unsafe: return L("Öğe inceleme kapsamında değil veya korunan bir yol içeriyor.")
        case .changed: return L("Öğe taramadan sonra değişti. Yeniden tara.")
        case .busy: return L("Öğe kullanımda veya durumu doğrulanamadı; kapatıp yeniden tara.")
        case .limit: return L("İnceleme sınırına ulaşıldı; daha dar bir klasör seç.")
        }
    }
}

/// Personal items have a separate review workflow. This service only moves to
/// macOS Trash; it never calls removeItem, rm, or the administrator helper.
public final class ReviewManager {
    public let home: URL
    public let exclusions:Exclusions
    private let applicationRoots: [URL]
    private let runningPaths: () -> [String]
    private let fileBusy: (URL) -> Bool
    private let mover: (URL) throws -> Void
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, excluded: [URL] = [], applicationRoots: [URL]? = nil,
                runningPaths: @escaping () -> [String] = {
                    Command.run("/bin/ps", ["-axo", "comm="], timeout: 5).text.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }
                }, fileBusy: @escaping (URL) -> Bool = {
                    Command.run("/usr/sbin/lsof", ["-n", "-P", "--", $0.path], timeout: 4).status != 1
                }, mover: @escaping (URL) throws -> Void = {
                    try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
                }) {
        self.exclusions=Exclusions(excluded)
        self.home = home.standardizedFileURL
        self.applicationRoots = applicationRoots ?? [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
        self.runningPaths = runningPaths; self.fileBusy = fileBusy; self.mover = mover
    }
    private func plain(_ url: URL) -> Bool {
        url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path && ReviewStamp(url) != nil
    }
    public func acceptsFileRoot(_ root: URL) -> Bool {
        let root = root.standardizedFileURL
        guard !exclusions.contains(root), plain(root), ReviewStamp(root)?.directory == true, root.isWithin(home), !root.samePath(as: home), !cloudPath(root) else { return false }
        return !["Library", "Applications", ".Trash", ".ssh", ".aws", ".config", ".local", ".gradle", ".npm", "development", "esp"].contains { root.isWithin(home.appendingPathComponent($0)) }
    }
    private func protected(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased(), ext = url.pathExtension.lowercased()
        let extensions: Set<String> = ["pem", "key", "jks", "keystore", "p12", "pfx", "mobileprovision", "sqlite", "sqlite3", "db", "db3", "sql", "mmdb", "realm", "mdb", "accdb", "rdb", "dbf", "ibd", "json", "plist", "yaml", "yml", "toml", "ini", "conf", "config", "ipa", "apk", "aab", "xcarchive", "dsym", "dart", "swift", "c", "cpp", "h", "m", "mm", "py", "js", "ts", "tsx", "jsx", "java", "kt", "kts", "gradle", "cmake", "xcconfig", "cs", "csproj", "sln", "mjs", "cjs", "rb", "php", "rs", "go", "sh", "jar", "aar", "class", "dex", "so", "dylib", "dll", "jmod"]
        return exclusions.blocksTree(url) || cloudPath(url) || name.hasPrefix(".") || ["service-account", "adminsdk", "credential", "secret", "privatekey"].contains(where: { name.contains($0) }) || ["agents.md", "id_rsa", "id_ed25519", "id_ecdsa", "adb", "fastboot", "sdkmanager", "emulator", "makefile", "dockerfile", "podfile", "gemfile"].contains(name) || extensions.contains(ext) || [".db-wal", ".db-shm", ".db-journal", ".sqlite-wal", ".sqlite-shm", ".sqlite3-wal", ".sqlite3-shm", ".keychain-db"].contains(where: { name.hasSuffix($0) })
    }
    private func cloudPath(_ url: URL) -> Bool {
        if (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true { return true }
        return url.pathComponents.contains { component in
            let name = component.lowercased()
            return ["dropbox", "google drive", "googledrive", "icloud drive", "icloud~com~apple~clouddocs"].contains(name) || name.hasPrefix("onedrive")
        }
    }
    private func projectOrRepository(_ directory: URL) -> Bool {
        let containers = [home, home.appendingPathComponent("Downloads"), home.appendingPathComponent("Desktop"), home.appendingPathComponent("Documents")]
        if containers.contains(where: { directory.samePath(as: $0) }) {
            // A downloaded build.gradle or a home-level package.json does not
            // turn the whole personal folder into a development project.
            return [".git", ".svn", ".hg"].contains { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
        }
        return [".git", ".svn", ".hg", "pubspec.yaml", "package.json", "Package.swift", "Cargo.toml", "pyproject.toml", "CMakeLists.txt", "platformio.ini", "build.gradle", "build.gradle.kts", "settings.gradle", "gradlew", "project.godot", "ProjectSettings/ProjectVersion.txt", "bin/flutter", "bin/dart", "bin/rustc", "bin/sdkmanager", "platform-tools/adb", "adb", "fastboot"].contains { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }
    private func hasProjectAncestor(_ url: URL) -> Bool {
        var parent = url.deletingLastPathComponent()
        while parent.isWithin(home) {
            if projectOrRepository(parent) { return true }
            if parent.samePath(as: home) { break }; parent.deleteLastPathComponent()
        }
        return false
    }
    public func permitsDuplicate(_ url:URL)->Bool {
        plain(url) && url.isWithin(home) && LocalFiles.local(url) && ReviewStamp(url)?.regular == true && !protected(url) && !hasProjectAncestor(url)
    }
    private func kind(_ url: URL, stamp: ReviewStamp, scope: ReviewScope, now: Date) -> ReviewKind? {
        let age = now.timeIntervalSince(stamp.modified)
        guard stamp.regular, !protected(url) else { return nil }
        if scope == .logs { return ["log", "crash", "ips"].contains(url.pathExtension.lowercased()) && age >= 30 * 86400 ? .log : nil }
        guard !hasProjectAncestor(url) else { return nil }
        if ["dmg", "pkg"].contains(url.pathExtension.lowercased()), age >= 14 * 86400 { return .installer }
        if stamp.size >= 100_000_000 { return .large }
        return age >= 180 * 86400 ? .old : nil
    }
    public func scan(scope: ReviewScope, fileRoot: URL? = nil, recursiveFiles: Bool = false, cancellation: Cancellation = Cancellation(), now: Date = Date(), timeBudget: TimeInterval = 20) -> ReviewScan {
        if scope == .applications { return scanApplications(cancellation: cancellation) }
        var output = ReviewScan()
        let root = (scope == .logs ? home.appendingPathComponent("Library/Logs") : (fileRoot ?? home.appendingPathComponent("Downloads"))).standardizedFileURL
        guard !exclusions.contains(root), plain(root), ReviewStamp(root)?.directory == true, let rootStamp = FileStamp.read(root), scope == .logs || acceptsFileRoot(root) else {
            output.notices = [L("Klasör okunamadı veya inceleme kapsamı dışında. İzinleri kontrol et.")]; return output
        }
        let deadline = Date().addingTimeInterval(max(0, timeBudget))
        var visited = 0, stack: [(URL, Int)] = [(root, 0)]
        while let (directory, depth) = stack.popLast(), !cancellation.isCancelled {
            guard visited < 50_000, output.items.count < 2000, Date() < deadline else { output.notices.append(ReviewError.limit.localizedDescription); break }
            guard depth < 16, plain(directory), !protected(directory), !projectOrRepository(directory), ReviewStamp(directory)?.device == Int32(bitPattern: UInt32(truncatingIfNeeded: rootStamp.device)) else { continue }
            let children: [URL]
            do { children = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isPackageKey], options: [.skipsHiddenFiles]) }
            catch { output.notices.append(L("Okunamadı: %@", directory.lastPathComponent)); continue }
            for url in children {
                if visited >= 50_000 || output.items.count >= 2000 || Date() >= deadline { output.notices.append(ReviewError.limit.localizedDescription); break }
                visited += 1
                guard visited <= 50_000, !cancellation.isCancelled, plain(url), !protected(url), let stamp = ReviewStamp(url), stamp.device == Int32(bitPattern: UInt32(truncatingIfNeeded: rootStamp.device)) else { continue }
                if stamp.directory {
                    if (scope == .logs || recursiveFiles), (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true { stack.append((url, depth + 1)) }
                } else if let kind = kind(url, stamp: stamp, scope: scope, now: now) {
                    output.items.append(ReviewItem(url: url, title: url.lastPathComponent, kind: kind, bytes: stamp.size, modified: stamp.modified, blockedReason: nil, root: root, rootStamp: rootStamp, stamp: stamp, digest: nil))
                }
            }
        }
        if cancellation.isCancelled { output.notices.append(L("Tarama durduruldu; sonuçlar eksik olabilir.")) }
        output.items.sort { $0.bytes > $1.bytes }; return output
    }
    private func appInfo(_ app: URL) -> (String, String)? {
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard app.pathExtension.lowercased() == "app", plain(app), plain(info),
              let data = LocalFiles.read(info, limit: 1_000_000),
              let p = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              p["CFBundlePackageType"] as? String == "APPL", let id = p["CFBundleIdentifier"] as? String,
              !id.hasPrefix("com.apple."), !id.hasPrefix("com.kustasoft.yerac"),
              let executable = p["CFBundleExecutable"] as? String, !executable.contains("/"), !executable.isEmpty,
              ReviewStamp(app.appendingPathComponent("Contents/MacOS/" + executable))?.regular == true,
              nativeExecutable(app.appendingPathComponent("Contents/MacOS/" + executable)) else { return nil }
        return (id, p["CFBundleDisplayName"] as? String ?? p["CFBundleName"] as? String ?? app.deletingPathExtension().lastPathComponent)
    }
    private func nativeExecutable(_ url: URL) -> Bool {
        // Script launchers may exec a binary outside the bundle, making a path-
        // based running-process check unreliable. Leave those apps to Finder.
        guard plain(url), let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4), data.count == 4 else { return false }
        let hex = data.map { String(format: "%02x", $0) }.joined()
        return ["cffaedfe", "feedfacf", "cafebabe", "bebafeca", "cafebabf", "bfbafeca"].contains(hex)
    }
    private func appMeasurement(_ app: URL, cancellation: Cancellation) throws -> (Int64, String) {
        guard let root = ReviewStamp(app), root.directory else { throw ReviewError.unsafe }
        var hash = SHA256(), bytes: Int64 = 0, count = 0, failed = false, entries: [String] = []
        guard let iterator = FileManager.default.enumerator(at: app, includingPropertiesForKeys: [.isSymbolicLinkKey], errorHandler: { _, _ in failed = true; return false }) else { throw ReviewError.unsafe }
        for case let url as URL in iterator {
            guard !cancellation.isCancelled, count < 150_000, let stamp = ReviewStamp(url), stamp.device == root.device else { throw ReviewError.limit }
            count += 1
            if stamp.symlink { iterator.skipDescendants() }
            let relative = String(url.path.dropFirst(app.path.count))
            entries.append("\(relative)\0\(stamp)\n")
            if !stamp.directory { bytes += max(0, stamp.size) }
        }
        guard !failed else { throw ReviewError.unsafe }
        for entry in entries.sorted() { hash.update(data: Data(entry.utf8)) }
        return (bytes, hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
    private func running(_ app: URL, paths: [String]) -> Bool { paths.contains { URL(fileURLWithPath: $0).isWithin(app) } }
    private func scanApplications(cancellation: Cancellation) -> ReviewScan {
        var output = ReviewScan(); let paths = runningPaths()
        for root in applicationRoots where root.samePath(as: URL(fileURLWithPath: "/Applications")) || root.samePath(as: home.appendingPathComponent("Applications")) {
            guard plain(root), let rootStamp = FileStamp.read(root) else { continue }
            for app in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] {
                if cancellation.isCancelled { break }
                guard let (_, title) = appInfo(app), let stamp = ReviewStamp(app) else { continue }
                do {
                    let measurement = try appMeasurement(app, cancellation: cancellation)
                    output.items.append(ReviewItem(url: app, title: title, kind: .application, bytes: measurement.0, modified: stamp.modified,
                                                  blockedReason: running(app, paths: paths) ? L("Uygulama veya yardımcısı çalışıyor.") : nil,
                                                  root: root, rootStamp: rootStamp, stamp: stamp, digest: measurement.1))
                } catch { output.notices.append(L("%@: bazı dosyalar doğrulanamadığı için korundu.", title)) }
            }
        }
        output.items.sort { $0.bytes > $1.bytes }
        if cancellation.isCancelled { output.notices.append(L("Tarama durduruldu; sonuçlar eksik olabilir.")) }; return output
    }
    public func moveToTrash(_ items: [ReviewItem], cancellation: Cancellation = Cancellation(), now: Date = Date()) -> ReviewResult {
        var result = ReviewResult()
        for item in items {
            if cancellation.isCancelled { break }
            do {
                guard !exclusions.blocksTree(item.url), item.blockedReason == nil, plain(item.root), plain(item.url), item.url.isWithin(item.root),
                      FileStamp.read(item.root) == item.rootStamp, ReviewStamp(item.url) == item.stamp else { throw ReviewError.changed }
                if item.kind == .application {
                    guard item.url.deletingLastPathComponent().samePath(as: item.root),
                          item.root.samePath(as: URL(fileURLWithPath: "/Applications")) || item.root.samePath(as: home.appendingPathComponent("Applications")),
                          appInfo(item.url) != nil else { throw ReviewError.unsafe }
                    guard !running(item.url, paths: runningPaths()) else { throw ReviewError.busy }
                    guard try appMeasurement(item.url, cancellation: cancellation).1 == item.digest else { throw ReviewError.changed }
                    guard !running(item.url, paths: runningPaths()) else { throw ReviewError.busy }
                } else {
                    let scope: ReviewScope = item.kind == .log ? .logs : .files
                    guard (scope == .logs ? item.root.samePath(as: home.appendingPathComponent("Library/Logs")) : acceptsFileRoot(item.root)),
                          kind(item.url, stamp: item.stamp, scope: scope, now: now) == item.kind else { throw ReviewError.unsafe }
                    guard !fileBusy(item.url) else { throw ReviewError.busy }
                }
                guard !cancellation.isCancelled, ReviewStamp(item.url) == item.stamp, plain(item.url), FileStamp.read(item.root) == item.rootStamp else { throw ReviewError.changed }
                try mover(item.url)
                result.moved.append(item.title)
            } catch { result.errors.append("\(item.title): \(error.localizedDescription)") }
        }
        return result
    }
}
