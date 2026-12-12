import Foundation
import Darwin

public struct CacheRule {
    public let title: String
    public let relative: String
    public let review: Bool
    public let busy: Set<String>
    public init(_ title: String, _ relative: String, review: Bool = false, busy: Set<String> = []) {
        self.title = title; self.relative = relative; self.review = review; self.busy = busy
    }
}

public struct SafetyPolicy {
    public let home: URL
    public let exclusions:Exclusions
    public let projectRoots: [URL]
    public let logRoots: [URL]
    public static let rules: [CacheRule] = [
        .init("npm indirme önbelleği", ".npm/_cacache", busy: ["npm", "npm-cli.js"]),
        .init("Unity paket önbelleği", "Library/Unity/cache", busy: ["Unity", "Unity Hub"]),
        .init("Arduino kurulum arşivleri", "Library/Arduino15/staging", busy: ["Arduino IDE", "arduino-cli", "java"]),
        .init("Android indirme artıkları", "Library/Android/sdk/.downloadIntermediates", busy: ["java", "sdkmanager"]),
        .init("Android geçici dosyalar", "Library/Android/sdk/.temp", busy: ["java", "sdkmanager"]),
        .init("Xcode derleme önbelleği", "Library/Developer/Xcode/DerivedData", busy: ["Xcode", "xcodebuild", "dart", "flutter"]),
        .init("Ek Xcode derleme önbelleği", "xcodeDerivedData", busy: ["Xcode", "xcodebuild", "dart", "flutter"]),
        .init("iOS cihaz destek dosyaları", "Library/Developer/Xcode/iOS DeviceSupport", review: true, busy: ["Xcode", "xcodebuild", "dart"]),
        .init("tvOS cihaz destek dosyaları", "Library/Developer/Xcode/tvOS DeviceSupport", review: true, busy: ["Xcode", "xcodebuild", "dart"]),
        .init("Adobe önbelleği", "Library/Caches/Adobe", busy: ["Adobe Photoshop", "Adobe Premiere Pro"]),
        .init("Antigravity önbelleği", "Library/Caches/com.google.antigravity", busy: ["Antigravity"]),
        .init("CocoaPods önbelleği", "Library/Caches/CocoaPods", busy: ["pod", "xcodebuild", "flutter"]),
        .init("TypeScript önbelleği", "Library/Caches/typescript", busy: ["tsserver"]),
        .init("Swift paket önbelleği", "Library/Caches/org.swift.swiftpm", busy: ["swift", "xcodebuild"]),
        .init("Clang modül önbelleği", "Library/Caches/clang", busy: ["clang", "clang++", "swift", "swiftc", "swift-frontend", "Xcode", "xcodebuild"]),
        .init("Ek Clang modül önbelleği", ".cache/clang", busy: ["clang", "clang++", "swift", "swiftc", "swift-frontend", "Xcode", "xcodebuild"]),
        .init("Blender önbelleği", "Library/Caches/Blender", busy: ["Blender"]),
        .init("Godot önbelleği", "Library/Caches/Godot", busy: ["Godot"])
    ]
    public static let buildRelatives = ["build", ".dart_tool/flutter_build", "android/.gradle", "android/app/build", "android/build", "ios/build", "macos/build"]
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, projectRoots: [URL]? = nil, logRoots: [URL]? = nil, excluded: [URL] = []) {
        self.exclusions=Exclusions(excluded)
        self.home = home.standardizedFileURL
        self.projectRoots = (projectRoots ?? [home.appendingPathComponent("Desktop")]).map(\.standardizedFileURL)
        self.logRoots = logRoots ?? [URL(fileURLWithPath: "/Applications/XAMPP/xamppfiles/var/mysql"), URL(fileURLWithPath: "/Applications/XAMPP/xamppfiles/logs")]
    }

    public func hasNoSymlinkAncestors(_ url: URL) -> Bool {
        url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path && FileStamp.read(url) != nil
    }
    public func cacheRule(for url: URL) -> CacheRule? {
        Self.rules.first { home.appendingPathComponent($0.relative).samePath(as: url) }
    }
    public func isGradleCache(_ url: URL) -> Bool {
        guard url.deletingLastPathComponent().samePath(as: home.appendingPathComponent(".gradle/caches")) else { return false }
        return url.lastPathComponent.range(of: #"^(\d+(?:\.\d+)+|jars-\d+|transforms-\d+|build-cache-\d+)$"#, options: .regularExpression) != nil
    }
    public func isFlutterProject(_ url: URL) -> Bool {
        let file = url.appendingPathComponent("pubspec.yaml")
        guard let data = LocalFiles.read(file, limit: 256_000), let text = String(data: data, encoding: .utf8) else { return false }
        return text.range(of: #"(?m)^\s*sdk:\s*flutter\s*$"#, options: .regularExpression) != nil
    }
    public func isNextProject(_ url: URL) -> Bool {
        guard let d = LocalFiles.read(url.appendingPathComponent("package.json"), limit: 512_000),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
        return (obj["dependencies"] as? [String: Any])?["next"] != nil || (obj["devDependencies"] as? [String: Any])?["next"] != nil
    }
    public func looksGenerated(_ path: URL, relative: String) -> Bool {
        let fm = FileManager.default
        if [".dart_tool/flutter_build", "android/.gradle"].contains(relative) { return true }
        let markers = relative == ".next"
            ? ["BUILD_ID", "build-manifest.json", "cache", "server", "dev", "trace"]
            : ["app/intermediates", "app/outputs", "app/generated", "intermediates", "generated", "outputs", "reports", "XCBuildData", "Pods.build", ".cxx", "test_cache", "native_assets", "unit_test_assets", "ios/XCBuildData", "macos/Build"]
        if markers.contains(where: { fm.fileExists(atPath: path.appendingPathComponent($0).path) }) { return true }
        return (LocalFiles.children(path) ?? []).contains {
            $0.lastPathComponent.hasSuffix(".dill") || $0.lastPathComponent.range(of: #"^[0-9a-f]{32}$"#, options: .regularExpression) != nil
        }
    }
    public func permits(_ item: Candidate) -> Bool {
        let p = URL(fileURLWithPath: item.path).standardizedFileURL
        guard !exclusions.blocksTree(p), hasNoSymlinkAncestors(p) else { return false }
        if item.category != .oldLog {
            guard (try? p.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
        }
        switch item.operation {
        case .simulator(let id, _):
            return UUID(uuidString: id) != nil && p.samePath(as: home.appendingPathComponent("Library/Developer/CoreSimulator/Devices/\(id)"))
        case .android(let name):
            return !name.contains("/") && p.samePath(as: home.appendingPathComponent(".android/avd/\(name).avd"))
        case .files: break
        }
        switch item.category {
        case .cache: return cacheRule(for: p)?.review == false || isGradleCache(p)
        case .deviceSupport: return cacheRule(for: p)?.review == true
        case .oldLog:
            return p.pathExtension == "err" && logRoots.contains(where: { $0.samePath(as: p.deletingLastPathComponent()) }) && isOldLog(p)
        case .project:
            guard let project = item.project.map({ URL(fileURLWithPath: $0).standardizedFileURL }),
                  projectRoots.contains(where: { project.isWithin($0) }), hasNoSymlinkAncestors(project) else { return false }
            let systemRoots = ["/Applications", "/System", "/Library", "/usr", "/bin", "/sbin", "/etc", "/private/var/db", "/private/var/root"]
            guard !systemRoots.contains(where: { p.isWithin(URL(fileURLWithPath: $0)) }) else { return false }
            if p.samePath(as: project.appendingPathComponent(".next")) { return isNextProject(project) && looksGenerated(p, relative: ".next") }
            return isFlutterProject(project) && Self.buildRelatives.contains { p.samePath(as: project.appendingPathComponent($0)) && looksGenerated(p, relative: $0) }
        case .simulator: return false
        }
    }
    public func isOldLog(_ url: URL, now: Date = Date()) -> Bool {
        guard hasNoSymlinkAncestors(url), let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              a[.type] as? FileAttributeType == .typeRegular,
              let changed = a[.modificationDate] as? Date else { return false }
        return now.timeIntervalSince(changed) >= 30 * 86_400 && (a[.referenceCount] as? NSNumber)?.intValue == 1
    }
    public func busyReason(for item: Candidate, state supplied: ProcessState? = nil) -> String? {
        let p = URL(fileURLWithPath: item.path), state = supplied ?? ProcessState()
        var names = cacheRule(for: p)?.busy ?? []
        if item.category == .project || isGradleCache(p) { names.formUnion(["Xcode", "xcodebuild", "flutter", "dart", "java", "gradle"]) }
        if !state.names.intersection(names).isEmpty { return L("İlgili uygulama veya derleme çalışıyor.") }
        if case .android = item.operation, state.names.contains(where: { $0.contains("qemu-system") || $0 == "emulator" }) { return L("Android emülatörü çalışıyor.") }
        if item.category == .oldLog {
            // Conservatively reject a log while any MySQL server is running: ps/lsof may
            // not reveal root-owned file handles to an ordinary application.
            if state.names.contains(where: { $0.contains("mysqld") || $0.contains("mariadbd") }) { return L("MySQL açık. Günlük temizliği için sunucuyu önce kendin durdur.") }
        }
        if item.category == .project, let project = item.project,
           state.serverDirectories.contains(where: { URL(fileURLWithPath: $0).isWithin(URL(fileURLWithPath: project)) }) { return L("Bu projede bir geliştirme sunucusu açık.") }
        return nil
    }
}

public struct ProcessState {
    public let names: Set<String>
    public let serverDirectories: [String]
    public init(names: Set<String>, serverDirectories: [String] = []) { self.names = names; self.serverDirectories = serverDirectories }
    public init() {
        let text = Command.run("/bin/ps", ["-axo", "comm="], timeout: 5).text
        names = Set(text.split(separator: "\n").map { URL(fileURLWithPath: String($0).trimmingCharacters(in: .whitespaces)).lastPathComponent })
        let output = Command.run("/usr/sbin/lsof", ["-n", "-P", "-a", "-d", "cwd", "-c", "node", "-c", "next-server", "-Fn"], timeout: 5).text
        serverDirectories = output.split(separator: "\n").filter { $0.hasPrefix("n/") }.map { String($0.dropFirst()) }
    }
}

public struct Inspection {
    public var bytes: Int64 = 0
    public var fileCount = 0
    public var protected: [URL] = []
    public var errors: [String] = []
}

public enum FileSafety {
    public static func inspect(_ root: URL, project: URL? = nil, cancellation: Cancellation = Cancellation(), resourceGuard budget: ScanGuard? = nil, maxEntries: Int = 50_000) -> Inspection {
        var result = Inspection()
        let fm = FileManager.default
        guard LocalFiles.local(root) else { result.protected = [root]; return result }
        if let project {
            let gitOptions = ["-c", "core.fsmonitor=false", "-c", "gc.auto=0", "-c", "maintenance.auto=false"]
            let repo = Command.run("/usr/bin/git", gitOptions + ["rev-parse", "--is-inside-work-tree"], cwd: project)
            if repo.status == 0 {
                guard root.isWithin(project) else { result.errors.append(L("Git yolu doğrulanamadı.")); return result }
                let relative = String(root.path.dropFirst(project.path.count + 1))
                let tracked = Command.run("/usr/bin/git", gitOptions + ["ls-files", "-z", "--", relative], cwd: project)
                guard tracked.status == 0 else { result.errors.append(L("Git dosyaları kontrol edilemedi.")); return result }
                for bytes in tracked.data.split(separator: 0) {
                    guard let name = String(data: Data(bytes), encoding: .utf8) else { result.errors.append(L("Git dosya adı doğrulanamadı.")); return result }
                    let file = project.appendingPathComponent(name)
                    guard file.isWithin(root) else { result.errors.append(L("Git kapsamı doğrulanamadı.")); return result }
                    result.protected.append(file)
                    if result.protected.count > 4096 { result.errors.append(L("Koruma: çok fazla korunan dosya var; bu klasör atlandı.")); return result }
                }
            } else {
                var parent = project, hasGit = false
                while parent.path != "/" {
                    if fm.fileExists(atPath: parent.appendingPathComponent(".git").path) { hasGit = true; break }
                    parent.deleteLastPathComponent()
                }
                if repo.status != 128 || hasGit { result.errors.append(L("Git doğrulaması çalışmadı; proje korundu.")); return result }
            }
        }
        let regular = LocalFiles.metadata(root).map { $0.st_mode & UInt16(S_IFMT) == S_IFREG } == true
        if regular {
            var s = stat(); if root.path.withCString({ lstat($0, &s) }) == 0 { result.bytes = Int64(s.st_blocks) * 512; result.fileCount = 1 }
            return result
        }
        let secretExtensions: Set<String> = ["jks", "keystore", "p12", "pfx", "pem", "key", "mobileprovision", "sqlite", "sqlite3", "db", "sql"]
        let sourceExtensions: Set<String> = ["dart", "swift", "c", "cc", "cpp", "h", "m", "mm", "py", "rb", "go", "rs", "java", "kt", "kts"]
        guard let iterator = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [], errorHandler: { url, _ in if result.errors.count < 20 { result.errors.append(L("Okunamadı: %@", url.lastPathComponent)) }; return false }) else { result.errors.append(L("Klasör okunamadı.")); return result }
        let started = ProcessInfo.processInfo.systemUptime
        var visited = 0, ended = false
        while !ended {
          autoreleasepool {
            guard !cancellation.isCancelled else { ended = true; return }
            guard visited < maxEntries, ProcessInfo.processInfo.systemUptime - started < 20,
                  budget?.check(entry: true) != false else { result.errors.append(L("Koruma: bu klasörün tarama sınırı aşıldı; klasör atlandı.")); ended = true; return }
            guard let url = iterator.nextObject() as? URL else { ended = true; return }
            visited += 1
            guard let metadata = LocalFiles.metadata(url) else { result.errors.append(L("Ölçülemedi: %@", url.lastPathComponent)); ended = true; return }
            let isDirectory = metadata.st_mode & UInt16(S_IFMT) == S_IFDIR
            if result.protected.contains(where: { url.isWithin($0) }) { if isDirectory { iterator.skipDescendants() }; return }
            if !LocalFiles.local(url) {
                result.protected.append(url); if isDirectory { iterator.skipDescendants() }
                if result.protected.count > 4096 { result.errors.append(L("Koruma: çok fazla korunan dosya var; bu klasör atlandı.")); ended = true }; return
            }
            let name = url.lastPathComponent, lowerName = url.lastPathComponent.lowercased(), ext = url.pathExtension.lowercased()
            if lowerName == ".git" {
                result.protected.append(url.deletingLastPathComponent()); if isDirectory { iterator.skipDescendants() }
                if result.protected.count > 4096 { result.errors.append(L("Koruma: çok fazla korunan dosya var; bu klasör atlandı.")); ended = true }; return
            }
            let relative = String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)).lowercased()
            let releaseFolder = project != nil && ["app/outputs", "ios/ipa", "ios/archive"].contains(relative)
            let buildDatabase = name == "build.db" && url.deletingLastPathComponent().lastPathComponent == "XCBuildData"
            let sourceFile = project != nil && root.lastPathComponent != ".next" && sourceExtensions.contains(ext)
            let databaseSidecar = [".db-wal", ".db-shm", ".db-journal", ".sqlite-wal", ".sqlite-shm", ".sqlite-journal", ".sqlite3-wal", ".sqlite3-shm", ".sqlite3-journal", ".keychain-db"].contains(where: { lowerName.hasSuffix($0) })
            let privateFolder = isDirectory && [".ssh", ".aws", ".gnupg"].contains(lowerName)
            let databaseFile = lowerName == "ibdata1" || lowerName.hasPrefix("ib_logfile") || lowerName.hasPrefix("aria_log")
            let isSecret = lowerName.hasPrefix(".env") || ["id_rsa", "id_ed25519", "agents.md"].contains(lowerName) || lowerName.contains("adminsdk") || lowerName.contains("service-account") || (secretExtensions.contains(ext) && !buildDatabase) || sourceFile || databaseSidecar || privateFolder || databaseFile
            let release = ["xcarchive", "dsym", "ipa"].contains(ext) || (ext == "aab" && !url.path.contains("/intermediates/")) || (ext == "apk" && name.contains("release"))
            if isSecret || releaseFolder || release {
                result.protected.append(url); if isDirectory { iterator.skipDescendants() }
                if result.protected.count > 4096 { result.errors.append(L("Koruma: çok fazla korunan dosya var; bu klasör atlandı.")); ended = true }
                return
            }
            if isDirectory { return }
            result.bytes += Int64(metadata.st_blocks) * 512; result.fileCount += 1
          }
        }
        return result
    }

    public static func removableParts(root: URL, protecting: [URL]) throws -> [URL] {
        if protecting.contains(where: { $0.samePath(as: root) }) { return [] }
        if !protecting.contains(where: { $0.isWithin(root) }) { return [root] }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).flatMap { child in
            try removableParts(root: child, protecting: protecting)
        }
    }
}
