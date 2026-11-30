import Foundation

public final class Scanner {
    public let policy: SafetyPolicy
    public let cancellation: Cancellation
    private let includeDevices: Bool
    private let suppliedProcesses: ProcessState?
    public init(policy: SafetyPolicy, cancellation: Cancellation = Cancellation(), includeDevices: Bool = true, processState: ProcessState? = nil) {
        self.policy = policy; self.cancellation = cancellation; self.includeDevices = includeDevices; self.suppliedProcesses = processState
    }

    public func scan(progress: (String) -> Void = { _ in }) -> ScanOutput {
        var output = ScanOutput()
        let fm = FileManager.default, processes = suppliedProcesses ?? ProcessState()
        func add(_ path: URL, title: String, category: CleanupCategory, detail: String, review: Bool = false, project: URL? = nil) {
            guard !cancellation.isCancelled, fm.fileExists(atPath: path.path), policy.hasNoSymlinkAncestors(path) else { return }
            let provisional = Candidate(title: title, detail: detail, path: path.path, category: category, bytes: 0, review: review, project: project?.path, stamp: FileStamp.read(path))
            guard policy.permits(provisional) else { return }
            if let busy = policy.busyReason(for: provisional, state: processes) { output.notices.append("\(title): \(busy)"); return }
            progress(title)
            let inspection = FileSafety.inspect(path, project: project, cancellation: cancellation)
            guard !cancellation.isCancelled else { return }
            output.protectedCount += inspection.protected.count
            guard inspection.errors.isEmpty else { output.notices.append(L("%@: bazı dosyalar doğrulanamadığı için korundu.", title)); return }
            guard inspection.fileCount > 0 || inspection.bytes > 0 else { return }
            output.items.append(Candidate(title: title, detail: detail, path: path.path, category: category, bytes: inspection.bytes, fileCount: inspection.fileCount, protectedCount: inspection.protected.count, review: review, project: project?.path, stamp: provisional.stamp))
        }
        for rule in SafetyPolicy.rules {
            add(policy.home.appendingPathComponent(rule.relative), title: L(rule.title), category: rule.review ? .deviceSupport : .cache,
                detail: rule.review ? L("İlk cihaz bağlantısında yeniden hazırlanır. Yayın arşivleri korunur.") : L("Yeniden oluşturulabilen dosyalar. İlk kullanım daha uzun sürebilir."), review: rule.review)
        }
        let gradle = policy.home.appendingPathComponent(".gradle/caches")
        for path in (try? fm.contentsOfDirectory(at: gradle, includingPropertiesForKeys: nil)) ?? [] where policy.isGradleCache(path) {
            add(path, title: "Gradle \(path.lastPathComponent)", category: .cache, detail: L("Derleme önbelleği. İndirilen bağımlılıklar ve Gradle dağıtımları korunur."))
        }

        var visited = Set<String>(), directories = 0
        let skip: Set<String> = ["node_modules", "pods", "vendor", "venv", "build", "library", "temp", "deriveddata", "applications", "dist", "obj", "bin", "assets", "public", "uploads", "images", "fonts", "media", "resources", "screenshots", "coverage", "builds", "frameworks", "carthage"]
        for root in policy.projectRoots {
            guard policy.hasNoSymlinkAncestors(root) else { output.notices.append(L("%@ bulunamadı, erişilemiyor veya bağlantı içeriyor.", root.lastPathComponent)); continue }
            var stack: [(URL, Int)] = [(root, 0)]
            while let (directory, depth) = stack.popLast(), !cancellation.isCancelled {
                guard directories < 100_000 else { output.notices.append(L("Klasör sınırına ulaşıldı; daha dar bir proje klasörü seçebilirsin.")); break }
                guard visited.insert(directory.path).inserted else { continue }
                directories += 1
                if directories.isMultiple(of: 250) { progress(L("Proje araması · %ld klasör", directories)) }
                if fm.fileExists(atPath: directory.appendingPathComponent("bin/flutter").path) && fm.fileExists(atPath: directory.appendingPathComponent("packages/flutter/pubspec.yaml").path) { continue }
                let children: [URL]
                do { children = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) }
                catch { output.notices.append(L("%@ okunamadı. Klasör ekle ile erişim verebilirsin.", directory.lastPathComponent)); continue }
                let names = Set(children.map(\.lastPathComponent))
                let flutter = names.contains("pubspec.yaml") && policy.isFlutterProject(directory)
                if flutter {
                    output.flutterProjects += 1
                    for relative in SafetyPolicy.buildRelatives {
                        add(directory.appendingPathComponent(relative), title: "\(directory.lastPathComponent) · \(relative)", category: .project,
                            detail: L("Flutter / Android derlemesi. Kaynaklar, anahtarlar ve yayın çıktıları korunur."), project: directory)
                    }
                }
                if names.contains("package.json") && policy.isNextProject(directory) {
                    output.nextProjects += 1
                    add(directory.appendingPathComponent(".next"), title: "\(directory.lastPathComponent) · Next.js", category: .project,
                        detail: L("Sonraki çalıştırmadan önce yeniden build gerekebilir."), project: directory)
                }
                guard depth < 12 else { continue }
                for child in children {
                    if skip.contains(child.lastPathComponent.lowercased()) { continue }
                    if flutter && ["android", "ios", "macos", "windows", "linux", "web", "lib", "test", "integration_test"].contains(child.lastPathComponent.lowercased()) { continue }
                    let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    if values?.isDirectory == true && values?.isSymbolicLink != true { stack.append((child, depth + 1)) }
                }
            }
        }
        for root in policy.logRoots {
            for path in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where path.pathExtension == "err" && policy.isOldLog(path) {
                add(path, title: L("Eski MySQL hata günlüğü"), category: .oldLog, detail: L("En az 30 gündür değişmemiş .err dosyası. MySQL kapalı olmalı; yönetici izni gerekebilir."), review: true)
            }
        }
        if includeDevices && !cancellation.isCancelled { addSimulators(to: &output, processes: processes) }
        output.items.sort { $0.bytes > $1.bytes }
        output.notices = Array(Set(output.notices)).sorted()
        output.cancelled = cancellation.isCancelled
        output.directoriesVisited = directories
        return output
    }

    private func addSimulators(to output: inout ScanOutput, processes: ProcessState) {
        let list = Command.run("/usr/bin/xcrun", ["simctl", "list", "devices", "--json"], timeout: 25)
        if let json = try? JSONSerialization.jsonObject(with: list.data) as? [String: Any], let groups = json["devices"] as? [String: [[String: Any]]] {
            for device in groups.values.flatMap({ $0 }) {
                guard let id = device["udid"] as? String, UUID(uuidString: id) != nil,
                      let name = device["name"] as? String,
                      let bytes = (device["dataPathSize"] as? NSNumber)?.int64Value, bytes > 64_000_000,
                      device["state"] as? String == "Shutdown" else { continue }
                let available = device["isAvailable"] as? Bool ?? false
                let path = policy.home.appendingPathComponent("Library/Developer/CoreSimulator/Devices/\(id)")
                guard policy.hasNoSymlinkAncestors(path) else { continue }
                output.items.append(Candidate(title: name, detail: available ? L("Test uygulamaları, girişler ve kayıtlar sıfırlanır. Cihaz tanımı korunur.") : L("Runtime'ı bulunmayan eski test cihazı kaldırılır."), path: path.path, category: .simulator, bytes: bytes, review: true, operation: .simulator(id: id, unavailable: !available), stamp: FileStamp.read(path)))
            }
        }
        let root = policy.home.appendingPathComponent(".android/avd")
        guard !processes.names.contains(where: { $0.contains("qemu-system") || $0 == "emulator" }) else { return }
        for path in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where path.pathExtension == "avd" {
            let name = path.deletingPathExtension().lastPathComponent
            guard policy.hasNoSymlinkAncestors(path), FileManager.default.fileExists(atPath: path.appendingPathComponent("config.ini").path),
                  let ini = try? String(contentsOf: root.appendingPathComponent(name + ".ini"), encoding: .utf8), ini.split(separator: "\n").contains(Substring("path=\(path.path)")) else { continue }
            let measured = FileSafety.inspect(path, cancellation: cancellation)
            // AVDs contain virtual disks, not source projects. Explicit review is always required.
            guard measured.errors.isEmpty, measured.bytes > 64_000_000 else { continue }
            output.items.append(Candidate(title: "Android · \(name)", detail: L("Bu sanal cihaz, uygulamaları, girişleri ve test verileriyle kaldırılır. SDK korunur."), path: path.path, category: .simulator, bytes: measured.bytes, review: true, operation: .android(name: name), stamp: FileStamp.read(path)))
        }
    }
}
