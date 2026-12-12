import Foundation
import Darwin

public final class Scanner {
    public let policy: SafetyPolicy
    public let cancellation: Cancellation
    private let includeDevices: Bool
    private let suppliedProcesses: ProcessState?
    private let suppliedGuard: ScanGuard?
    public init(policy: SafetyPolicy, cancellation: Cancellation = Cancellation(), includeDevices: Bool = true, processState: ProcessState? = nil, resourceGuard: ScanGuard? = nil) {
        self.policy = policy; self.cancellation = cancellation; self.includeDevices = includeDevices; self.suppliedProcesses = processState; self.suppliedGuard = resourceGuard
    }

    public func scan(progress: (String) -> Void = { _ in }) -> ScanOutput {
        var output = ScanOutput()
        let fm = FileManager.default, budget = suppliedGuard ?? ScanGuard(path: policy.home.path)
        func finish() -> ScanOutput {
            if cancellation.isCancelled { budget.cancel() }
            budget.check(force: true)
            if let reason = budget.report.stop { output.notices.append(reason.message) }
            output.report = budget.report
            output.notices = Array(Set(output.notices)).sorted()
            output.cancelled = cancellation.isCancelled || budget.report.stop != nil
            return output
        }
        guard budget.check(force: true), !cancellation.isCancelled else { return finish() }
        let processes = suppliedProcesses ?? ProcessState()
        func add(_ path: URL, title: String, category: CleanupCategory, detail: String, review: Bool = false, project: URL? = nil) {
            guard !cancellation.isCancelled, budget.check(), LocalFiles.local(path), fm.fileExists(atPath: path.path), policy.hasNoSymlinkAncestors(path) else { return }
            let provisional = Candidate(title: title, detail: detail, path: path.path, category: category, bytes: 0, review: review, project: project?.path, stamp: FileStamp.read(path))
            guard policy.permits(provisional) else { return }
            if let busy = policy.busyReason(for: provisional, state: processes) { output.notices.append("\(title): \(busy)"); return }
            progress(title)
            let inspection = FileSafety.inspect(path, project: project, cancellation: cancellation, resourceGuard: budget)
            guard !cancellation.isCancelled else { return }
            output.protectedCount += inspection.protected.count
            guard inspection.errors.isEmpty else { output.notices.append(L("%@: bazı dosyalar doğrulanamadığı için korundu.", title)); return }
            guard inspection.fileCount > 0 || inspection.bytes > 0 else { return }
            output.items.append(Candidate(title: title, detail: detail, path: path.path, category: category, bytes: inspection.bytes, fileCount: inspection.fileCount, protectedCount: inspection.protected.count, review: review, project: project?.path, stamp: provisional.stamp))
        }
        for rule in SafetyPolicy.rules {
            if cancellation.isCancelled || !budget.check() { break }
            autoreleasepool { add(policy.home.appendingPathComponent(rule.relative), title: L(rule.title), category: rule.review ? .deviceSupport : .cache,
                detail: rule.review ? L("İlk cihaz bağlantısında yeniden hazırlanır. Yayın arşivleri korunur.") : L("Yeniden oluşturulabilen dosyalar. İlk kullanım daha uzun sürebilir."), review: rule.review) }
        }
        let gradle = policy.home.appendingPathComponent(".gradle/caches")
        for path in LocalFiles.children(gradle, cancellation: cancellation) ?? [] where policy.isGradleCache(path) {
            add(path, title: "Gradle \(path.lastPathComponent)", category: .cache, detail: L("Derleme önbelleği. İndirilen bağımlılıklar ve Gradle dağıtımları korunur."))
        }

        var visited = Set<String>(), directories = 0
        let skip: Set<String> = ["node_modules", "pods", "vendor", "venv", "build", "library", "temp", "deriveddata", "applications", "dist", "obj", "bin", "assets", "public", "uploads", "images", "fonts", "media", "resources", "screenshots", "coverage", "builds", "frameworks", "carthage"]
        for root in policy.projectRoots {
            if cancellation.isCancelled || !budget.check() { break }
            guard LocalFiles.local(root), (try? root.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) != true, policy.hasNoSymlinkAncestors(root) else { output.notices.append(L("%@ bulunamadı, erişilemiyor veya bağlantı içeriyor.", root.lastPathComponent)); continue }
            var stack: [(URL, Int)] = [(root, 0)]
            while let (directory, depth) = stack.popLast(), !cancellation.isCancelled, budget.check() {
              autoreleasepool {
                guard directories < 25_000, budget.check(entry: true) else { output.notices.append(L("Klasör sınırına ulaşıldı; daha dar bir proje klasörü seçebilirsin.")); stack.removeAll(); return }
                guard !policy.exclusions.contains(directory), LocalFiles.local(directory), visited.insert(directory.path).inserted else { return }
                directories += 1
                if directories.isMultiple(of: 250) { progress(L("Proje araması · %ld klasör", directories)) }
                if fm.fileExists(atPath: directory.appendingPathComponent("bin/flutter").path) && fm.fileExists(atPath: directory.appendingPathComponent("packages/flutter/pubspec.yaml").path) { return }
                guard let listed = LocalFiles.children(directory, cancellation: cancellation) else {
                    output.notices.append(L("%@ okunamadı veya klasör sınırını aştı; daha dar bir klasör seç.", directory.lastPathComponent)); return
                }
                let children = listed.filter { !$0.lastPathComponent.hasPrefix(".") }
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
                guard depth < 12 else { return }
                for child in children {
                    if skip.contains(child.lastPathComponent.lowercased()) { continue }
                    if flutter && ["android", "ios", "macos", "windows", "linux", "web", "lib", "test", "integration_test"].contains(child.lastPathComponent.lowercased()) { continue }
                    if budget.check(), LocalFiles.local(child), LocalFiles.metadata(child).map({ $0.st_mode & UInt16(S_IFMT) == S_IFDIR }) == true { stack.append((child, depth + 1)) }
                }
              }
            }
        }
        for root in policy.logRoots {
            for path in LocalFiles.children(root, cancellation: cancellation) ?? [] where path.pathExtension == "err" && policy.isOldLog(path) {
                add(path, title: L("Eski MySQL hata günlüğü"), category: .oldLog, detail: L("En az 30 gündür değişmemiş .err dosyası. MySQL kapalı olmalı; yönetici izni gerekebilir."), review: true)
            }
        }
        if includeDevices && !cancellation.isCancelled && budget.check() { addSimulators(to: &output, processes: processes, budget: budget) }
        output.items.sort { $0.bytes > $1.bytes }
        output.notices = Array(Set(output.notices)).sorted()
        output.cancelled = cancellation.isCancelled
        output.directoriesVisited = directories
        return finish()
    }

    private func addSimulators(to output: inout ScanOutput, processes: ProcessState, budget: ScanGuard) {
        // Read existing records only. Never start xcrun/CoreSimulator during a scan.
        let devices = policy.home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        for path in LocalFiles.children(devices, limit: 512, cancellation: cancellation) ?? [] {
          autoreleasepool {
            guard !cancellation.isCancelled, budget.check(entry: true) else { return }
            guard UUID(uuidString: path.lastPathComponent) != nil, policy.hasNoSymlinkAncestors(path),
                  let data = LocalFiles.read(path.appendingPathComponent("device.plist"), limit: 64_000),
                  let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  d["state"] as? Int == 1, let name = d["name"] as? String else { return }
            let measured = FileSafety.inspect(path, cancellation: cancellation, resourceGuard: budget)
            guard measured.errors.isEmpty, measured.bytes > 64_000_000 else { return }
            output.items.append(Candidate(title: name, detail: L("Yerel simülatör kaydı. Durumu temizleme öncesinde doğrulanır; test verileri sıfırlanır."), path: path.path, category: .simulator, bytes: measured.bytes, review: true, operation: .simulator(id: path.lastPathComponent, unavailable: false), stamp: FileStamp.read(path)))
          }
        }
        let root = policy.home.appendingPathComponent(".android/avd")
        guard !processes.names.contains(where: { $0.contains("qemu-system") || $0 == "emulator" }) else { return }
        for path in LocalFiles.children(root, limit: 512, cancellation: cancellation) ?? [] where path.pathExtension == "avd" {
            guard !cancellation.isCancelled, budget.check(entry: true) else { break }
            let name = path.deletingPathExtension().lastPathComponent
            guard policy.hasNoSymlinkAncestors(path), FileManager.default.fileExists(atPath: path.appendingPathComponent("config.ini").path),
                  let data = LocalFiles.read(root.appendingPathComponent(name + ".ini"), limit: 64_000), let ini = String(data: data, encoding: .utf8), ini.split(separator: "\n").contains(Substring("path=\(path.path)")) else { continue }
            let measured = FileSafety.inspect(path, cancellation: cancellation, resourceGuard: budget)
            // AVDs contain virtual disks, not source projects. Explicit review is always required.
            guard measured.errors.isEmpty, measured.bytes > 64_000_000 else { continue }
            output.items.append(Candidate(title: "Android · \(name)", detail: L("Bu sanal cihaz, uygulamaları, girişleri ve test verileriyle kaldırılır. SDK korunur."), path: path.path, category: .simulator, bytes: measured.bytes, review: true, operation: .android(name: name), stamp: FileStamp.read(path)))
        }
    }
}
