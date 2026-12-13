import SwiftUI
import AppKit
import ServiceManagement
import YerAcCore

@MainActor final class AppModel: ObservableObject {
    @Published var disk = DiskReading.current() ?? DiskReading(total: 0, available: 0)
    @Published var items: [Candidate] = []
    @Published var selected = Set<String>()
    @Published var notices: [String] = []
    @Published var history: [CleanupRecord] = []
    let fans = FanController()
    let updates = UpdateController()
    let analysis=AnalysisController()
    let network=NetworkController()
    let lists=NetworkListsController()
    let geo=NetworkGeoController()
    lazy var profiles=NetworkProfilesController(network:network)
    let reminders=ReminderController()
    @Published var excludedPaths=UserDefaults.standard.stringArray(forKey:"excludedPaths") ?? [] {
        didSet{UserDefaults.standard.set(Array(excludedPaths.prefix(128)),forKey:"excludedPaths");items=[];selected=[];hasScanned=false;clearReview();trashSnapshot=nil;trashSelected=[];analysis.invalidate()}
    }
    var excludedURLs:[URL]{excludedPaths.map{URL(fileURLWithPath:$0)}}
    func chooseExclusion(){
        guard !busy,excludedPaths.count<128 else{return}
        let panel=NSOpenPanel();panel.canChooseFiles=false;panel.canChooseDirectories=true
        if panel.runModal() == .OK,let url=panel.url,!excludedPaths.contains(url.path){excludedPaths.append(url.standardizedFileURL.path)}
    }
    @Published var updateBusy = false
    @Published var scanning = false
    @Published var cleaning = false
    @Published var progress = ""
    @Published var hasScanned = false
    @Published var protectedCount = 0
    @Published var scanReport: ScanReport?
    private var cleanupScanInFlight = false
    private var cleanupGeneration: UUID?
    private var cleanupGuard: ScanGuard?
    private var cleanupWatchdog: Task<Void, Never>?
    @Published var page = 0 { didSet { if page == 4 { fans.refresh();updateSystem() } } }
    @Published var system = SystemReading()
    @Published var menuHardware=HardwareReading()
    @Published var menuShowDisk=UserDefaults.standard.object(forKey:"menuShowDisk") as? Bool ?? true {didSet{UserDefaults.standard.set(menuShowDisk,forKey:"menuShowDisk");statusChanged?()}}
    @Published var menuShowCPU=UserDefaults.standard.object(forKey:"menuShowCPU") as? Bool ?? (UserDefaults.standard.object(forKey:"compactMenuMetrics") as? Bool ?? true) {didSet{UserDefaults.standard.set(menuShowCPU,forKey:"menuShowCPU");statusChanged?()}}
    @Published var menuShowFan=UserDefaults.standard.object(forKey:"menuShowFan") as? Bool ?? (UserDefaults.standard.object(forKey:"compactMenuMetrics") as? Bool ?? true) {didSet{UserDefaults.standard.set(menuShowFan,forKey:"menuShowFan");statusChanged?()}}
    @Published var menuNetworkRates=UserDefaults.standard.object(forKey:"menuNetworkRates") as? Bool ?? true {didSet{UserDefaults.standard.set(menuNetworkRates,forKey:"menuNetworkRates");statusChanged?()}}
    var menuIndicators:MenuIndicators{MenuIndicators(disk:menuShowDisk,cpu:menuShowCPU,fan:menuShowFan,network:menuNetworkRates)}
    private let menuMonitor=HardwareMonitor(gpuNames:[])
    private var samplingMenu=false
    @Published var cpuHistory: [Double] = []
    @Published var downloadHistory: [Double] = []
    @Published var uploadHistory: [Double] = []
    @Published var trashSnapshot: TrashSnapshot?
    @Published var trashSelected = Set<String>()
    @Published var trashError: String?
    @Published var trashResult: CleanupRecord?
    @Published var reviewScope = ReviewScope.files { didSet { clearReview() } }
    @Published var reviewRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    @Published var reviewRecursive = false { didSet { clearReview() } }
    private var reviewFolderChosen = false
    private var reviewScanInFlight = false
    private var reviewScanning = false
    private var reviewGeneration: UUID?
    @Published var reviewScan: ReviewScan?
    @Published var reviewSelected = Set<String>()
    @Published var reviewResult: ReviewResult?
    private let monitor = SystemMonitor()
    private let monitorQueue = DispatchQueue(label: "com.kustasoft.yerac.monitor", qos: .utility)
    private var samplingSystem = false
    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
            items.removeAll(); selected.removeAll(); notices.removeAll(); hasScanned = false
            trashError = nil; trashResult = nil
            clearReview()
            statusChanged?()
        }
    }
    @Published private(set) var loginStatus: SMAppService.Status = .notRegistered
    @Published var loginError: String?
    @Published var showAdvanced: Bool { didSet { UserDefaults.standard.set(showAdvanced, forKey: "advanced"); if !showAdvanced { selected.subtract(items.filter(\.review).map(\.id)) } } }
    @Published var administrator: Bool { didSet { UserDefaults.standard.set(administrator, forKey: "administrator") } }
    @Published var warningPercent: Double { didSet { UserDefaults.standard.set(warningPercent, forKey: "warningPercent"); statusChanged?() } }
    @Published var minimumGB: Double { didSet { UserDefaults.standard.set(minimumGB, forKey: "minimumGB"); statusChanged?() } }
    @Published var roots: [String] {
        didSet {
            UserDefaults.standard.set(roots, forKey: "roots")
            items.removeAll(); selected.removeAll(); hasScanned = false
        }
    }
    @Published var lastResult: CleanupRecord?
    var statusChanged: (() -> Void)?
    private var cancellation: Cancellation?
    private let historyURL: URL
    private let reportURL: URL

    init() {
        let defaults = UserDefaults.standard
        // Preserve preferences from the first local build when moving to the
        // stable KustaSoft bundle identifier used by public releases.
        if !defaults.bool(forKey: "migratedLocalPreferences") {
            if let previous = UserDefaults(suiteName: "com.local.yerac") {
                for key in ["advanced", "administrator", "warningPercent", "minimumGB", "roots", "appLanguage"] where defaults.object(forKey: key) == nil {
                    if let value = previous.object(forKey: key) { defaults.set(value, forKey: key) }
                }
            }
            defaults.set(true, forKey: "migratedLocalPreferences")
        }
        language = AppLanguage(rawValue: defaults.string(forKey: "appLanguage") ?? "system") ?? .system
        showAdvanced = defaults.bool(forKey: "advanced")
        administrator = defaults.bool(forKey: "administrator")
        warningPercent = defaults.object(forKey: "warningPercent") as? Double ?? 15
        minimumGB = defaults.object(forKey: "minimumGB") as? Double ?? 20
        roots = defaults.stringArray(forKey: "roots") ?? [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path]
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("YerAc")
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        historyURL = support.appendingPathComponent("history.json")
        reportURL = support.appendingPathComponent("scan-diagnostics.json")
        if let data = LocalFiles.read(reportURL, limit: 64_000) {
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
            scanReport = try? decoder.decode(ScanReport.self, from: data)
        }
        if let data = try? Data(contentsOf: historyURL), let records = try? JSONDecoder().decode([CleanupRecord].self, from: data) { history = records }
        refreshLoginStatus()
    }
    var busy: Bool { scanning || cleaning || updateBusy || analysis.busy }
    var canUpdate: Bool { !analysis.busy && !network.working && !fans.working && !scanning && !cleaning && !cleanupScanInFlight && !reviewScanInFlight }
    var warning: Bool { disk.needsWarning(percent: warningPercent, minimumGB: minimumGB) }
    var visible: [Candidate] { items.filter { showAdvanced || !$0.review } }
    var chosen: [Candidate] { visible.filter { selected.contains($0.id) } }
    var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
    var availableBytes: Int64 { visible.reduce(0) { $0 + $1.bytes } }
    var policy: SafetyPolicy { SafetyPolicy(projectRoots: roots.map { URL(fileURLWithPath: $0) }, excluded:excludedURLs) }
    var canConfigureLogin: Bool {
        let app = Bundle.main.bundleURL.standardizedFileURL
        return app.isWithin(URL(fileURLWithPath: "/Applications")) || app.isWithin(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"))
    }
    var loginEnabled: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }
    var loginNeedsApproval: Bool { loginStatus == .requiresApproval }
    var loginDescription: String {
        guard canConfigureLogin else { return L("Önce uygulamayı Uygulamalar klasörüne taşı.") }
        switch loginStatus {
        case .enabled: return L("Otomatik açılış etkin.")
        case .notRegistered: return L("Otomatik açılış kapalı.")
        case .requiresApproval: return L("macOS onayı gerekiyor. Giriş Öğeleri ayarından izin verebilirsin.")
        case .notFound: return L("Uygulama hizmeti bulunamadı. Uygulamayı Uygulamalar klasöründen yeniden aç.")
        @unknown default: return L("Bu macOS sürümünde durum belirlenemedi.")
        }
    }
    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }
    func setLoginEnabled(_ enabled: Bool) {
        guard canConfigureLogin else { loginError = L("Önce uygulamayı Uygulamalar klasörüne taşı."); return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = L("Otomatik açılış ayarı güncellenemedi: %@", error.localizedDescription) }
        refreshLoginStatus()
    }
    func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    func updateDisk() { if let value = DiskReading.current() { disk = value }; statusChanged?() }
    func updateMenuHardware() {
        guard (menuShowCPU || menuShowFan),!samplingMenu,!busy else{return}
        samplingMenu=true;let monitor=menuMonitor
        monitorQueue.async{[weak self] in
            let reading=monitor.sample(summaryOnly:true)
            Task{@MainActor [weak self] in
                guard let self else{return};self.menuHardware=reading;self.samplingMenu=false;self.statusChanged?()
            }
        }
    }
    func updateSystem() {
        guard !samplingSystem else { return }; samplingSystem = true
        let monitor = self.monitor
        monitorQueue.async { [weak self] in
            let reading = monitor.sample()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.system = reading; self.samplingSystem = false
                if let hardware=reading.hardware{self.menuHardware=hardware;self.statusChanged?()}
                if let cpu = reading.cpu { self.cpuHistory = Array((self.cpuHistory + [cpu.used]).suffix(40)) }
                if let network = reading.network {
                    self.downloadHistory = Array((self.downloadHistory + [network.download]).suffix(40))
                    self.uploadHistory = Array((self.uploadHistory + [network.upload]).suffix(40))
                }
            }
        }
    }
    var trashChosen: [TrashItem] { trashSnapshot?.items.filter { trashSelected.contains($0.id) } ?? [] }
    var reviewChosen: [ReviewItem] { reviewScan?.items.filter { reviewSelected.contains($0.id) && $0.blockedReason == nil } ?? [] }
    func clearReview() { reviewScan = nil; reviewSelected.removeAll(); reviewResult = nil }
    func chooseReviewRoot() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        panel.prompt = L("İncelenecek klasörü seç")
        panel.directoryURL = reviewRoot
        panel.message = L("İnceleme için klasörü macOS penceresinden seç. Hiçbir dosya otomatik taşınmaz.")
        if panel.runModal() == .OK, let root = panel.url {
            clearReview()
            if ReviewManager(excluded:excludedURLs).acceptsFileRoot(root) { reviewRoot = root; reviewFolderChosen = true }
            else { var output = ReviewScan(); output.notices = [L("Kendi kullanıcı klasöründe bir belge veya indirme klasörü seç. Sistem, Library ve araç kurulumları incelenmez.")]; reviewScan = output }
        }
    }
    func scanReview() {
        guard !busy, !cleanupScanInFlight else { return }
        guard !reviewScanInFlight else {
            var output = ReviewScan(); output.notices = [L("Önceki macOS erişim isteği hâlâ bekliyor. İzin penceresini yanıtla veya uygulamayı yeniden aç.")]; reviewScan = output; return
        }
        if reviewScope == .files && !reviewFolderChosen { chooseReviewRoot(); guard reviewFolderChosen else { return } }
        clearReview(); scanning = true; reviewScanning = true; reviewScanInFlight = true
        let manager=ReviewManager(excluded:excludedURLs)
        let token = Cancellation(), scope = reviewScope, root = reviewRoot, recursive = reviewRecursive, generation = UUID(); cancellation = token; reviewGeneration = generation
        Task.detached(priority: .utility) { [self] in
            let scoped = root.startAccessingSecurityScopedResource()
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let output = manager.scan(scope: scope, fileRoot: root, recursiveFiles: recursive, cancellation: token)
            await MainActor.run {
                self.reviewScanInFlight = false
                guard self.reviewGeneration == generation else { return }
                self.reviewScan = output; self.scanning = false; self.reviewScanning = false; self.reviewGeneration = nil
            }
        }
    }
    func moveReviewedToTrash() {
        guard !busy, !cleanupScanInFlight, !reviewScanInFlight, !reviewChosen.isEmpty else { return }
        let manager=ReviewManager(excluded:excludedURLs)
        let items = reviewChosen, token = Cancellation(); cancellation = token; cleaning = true
        Task.detached(priority: .utility) { [self] in
            let result = manager.moveToTrash(items, cancellation: token)
            await MainActor.run {
                self.cleaning = false; self.reviewResult = result; self.reviewSelected.removeAll(); self.reviewScan = nil
                var record = CleanupRecord(); record.movedToTrash = true; record.removed = result.moved; record.errors = result.errors
                self.saveHistory(record); self.updateDisk()
            }
        }
    }
    var trashBytes: Int64 { trashChosen.reduce(0) { $0 + $1.bytes } }
    func scanTrash() {
        guard !busy, !cleanupScanInFlight, !reviewScanInFlight else { return }
        let manager=TrashManager(excluded:excludedURLs)
        scanning = true; trashSelected.removeAll(); trashSnapshot = nil; trashError = nil; trashResult = nil
        let token = Cancellation(); cancellation = token
        Task.detached(priority: .utility) { [self] in
            do {
                let snapshot = try manager.scan(cancellation: token)
                await MainActor.run { self.trashSnapshot = snapshot; self.scanning = false }
            } catch { await MainActor.run { self.trashError = error.localizedDescription; self.scanning = false } }
        }
    }
    func cleanTrash() {
        guard !busy, !cleanupScanInFlight, !reviewScanInFlight, let snapshot = trashSnapshot, !trashChosen.isEmpty else { return }
        let manager=TrashManager(excluded:excludedURLs)
        let selected = trashSelected, token = Cancellation(); cancellation = token; cleaning = true
        Task.detached(priority: .utility) { [self] in
            let record = manager.clean(snapshot, selected: selected, cancellation: token)
            await MainActor.run {
                self.cleaning = false; self.trashResult = record; self.trashSnapshot = nil; self.trashSelected.removeAll()
                self.saveHistory(record); self.updateDisk()
            }
        }
    }
    private func saveHistory(_ record: CleanupRecord) {
        history.insert(record, at: 0); history = Array(history.prefix(30))
        if let data = try? JSONEncoder().encode(history) { try? data.write(to: historyURL, options: .atomic) }
    }
    func toggle(_ item: Candidate) { if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) } }
    func selectRecommended() { selected = Set(visible.filter { !$0.review }.map(\.id)) }
    func cancel() {
        cancellation?.cancel()
        if let budget = cleanupGuard {
            budget.cancel()
            stopCleanupScan(budget)
        }
        if reviewScanning {
            // A synchronous macOS permission/directory request cannot be aborted
            // by a cancellation token. Release the read-only UI immediately and
            // discard the worker's eventual result; never start duplicate workers.
            reviewScanning = false; scanning = false; reviewGeneration = nil
            var output = ReviewScan(); output.notices = [L("Tarama durduruldu. Bekleyen macOS erişim isteği varsa yanıtla veya uygulamayı yeniden aç.")]; reviewScan = output
        }
    }

    func scan() {
        guard !busy else { return }
        guard !cleanupScanInFlight, !reviewScanInFlight else {
            notices = [L("Önceki macOS erişim isteği hâlâ bekliyor. İzin penceresini yanıtla veya uygulamayı yeniden aç.")]; return
        }
        scanning = true; hasScanned = true; selected.removeAll(); lastResult = nil; progress = L("Önbellekler kontrol ediliyor…")
        items.removeAll(); notices.removeAll(); protectedCount = 0
        let token = Cancellation(), policy = self.policy, generation = UUID(), budget = ScanGuard(path: policy.home.path)
        cancellation = token; cleanupGuard = budget; cleanupGeneration = generation; cleanupScanInFlight = true
        saveScanReport(budget.report)
        cleanupWatchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self, self.cleanupGeneration == generation else { return }
                if !budget.check(force: true) { token.cancel(); self.stopCleanupScan(budget); return }
            }
        }
        Task.detached(priority: .utility) { [self] in
            let output = Scanner(policy: policy, cancellation: token, resourceGuard: budget).scan { text in
                Task { @MainActor in if self.cleanupGeneration == generation { self.progress = text } }
            }
            await MainActor.run {
                self.cleanupScanInFlight = false
                guard self.cleanupGeneration == generation else { return }
                self.cleanupWatchdog?.cancel(); self.cleanupWatchdog = nil
                self.cleanupGuard = nil; self.cleanupGeneration = nil
                self.items = output.cancelled ? [] : output.items
                self.notices = output.notices
                if let report = output.report { self.saveScanReport(report) }
                self.protectedCount = output.protectedCount; self.scanning = false
                self.progress = output.cancelled ? L("Tarama durduruldu.") : L("Tarama tamamlandı.")
                self.updateDisk()
            }
        }
    }
    private func stopCleanupScan(_ budget: ScanGuard) {
        cleanupWatchdog?.cancel(); cleanupWatchdog = nil
        cleanupGuard = nil; cleanupGeneration = nil; scanning = false
        items.removeAll(); selected.removeAll()
        let report = budget.report
        notices = [(report.stop ?? .cancelled).message]
        progress = L("Tarama durduruldu.")
        saveScanReport(report); updateDisk()
    }
    private func saveScanReport(_ report: ScanReport) {
        scanReport = report
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .secondsSince1970
        if let data = try? encoder.encode(report) { try? data.write(to: reportURL, options: .atomic) }
    }
    func copyScanReport() {
        guard let report = scanReport else { return }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(report), let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
    }
    func cleanSelected() {
        guard !busy, !cleanupScanInFlight, !reviewScanInFlight, !chosen.isEmpty else { return }
        let selectedItems = chosen, policy = self.policy, allowAdmin = administrator, token = Cancellation()
        cancellation = token; cleaning = true; progress = L("Seçilen öğeler yeniden doğrulanıyor…")
        Task.detached(priority: .utility) { [self] in
            let record = Cleaner(policy: policy).clean(selectedItems, administrator: allowAdmin, cancellation: token) { text in
                Task { @MainActor in self.progress = text }
            }
            await MainActor.run {
                self.cleaning = false; self.lastResult = record; self.selected.removeAll()
                // A fresh scan is required after any deletion. Never reuse stale file identities.
                self.items.removeAll(); self.hasScanned = false
                self.saveHistory(record)
                self.updateDisk()
            }
        }
    }
    func chooseRoot() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        panel.prompt = L("Proje klasörünü ekle"); panel.message = L("Yalnızca tanınan Flutter ve Next.js derleme klasörleri taranır.")
        if panel.runModal() == .OK {
            for url in panel.urls where !roots.contains(url.path) { roots.append(url.path) }
        }
    }
}
