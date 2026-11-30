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
    @Published var scanning = false
    @Published var cleaning = false
    @Published var progress = ""
    @Published var hasScanned = false
    @Published var protectedCount = 0
    @Published var page = 0
    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
            items.removeAll(); selected.removeAll(); notices.removeAll(); hasScanned = false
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
        if let data = try? Data(contentsOf: historyURL), let records = try? JSONDecoder().decode([CleanupRecord].self, from: data) { history = records }
        refreshLoginStatus()
    }
    var busy: Bool { scanning || cleaning }
    var warning: Bool { disk.needsWarning(percent: warningPercent, minimumGB: minimumGB) }
    var visible: [Candidate] { items.filter { showAdvanced || !$0.review } }
    var chosen: [Candidate] { visible.filter { selected.contains($0.id) } }
    var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
    var availableBytes: Int64 { visible.reduce(0) { $0 + $1.bytes } }
    var policy: SafetyPolicy { SafetyPolicy(projectRoots: roots.map { URL(fileURLWithPath: $0) }) }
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
    func toggle(_ item: Candidate) { if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) } }
    func selectRecommended() { selected = Set(visible.filter { !$0.review }.map(\.id)) }
    func cancel() { cancellation?.cancel() }

    func scan() {
        guard !busy else { return }
        scanning = true; hasScanned = true; selected.removeAll(); lastResult = nil; progress = L("Önbellekler kontrol ediliyor…")
        let token = Cancellation(), policy = self.policy
        cancellation = token
        Task.detached(priority: .utility) { [self] in
            let output = Scanner(policy: policy, cancellation: token).scan { text in
                Task { @MainActor in self.progress = text }
            }
            await MainActor.run {
                self.items = output.items
                self.notices = output.notices + (output.cancelled ? [L("Tarama durduruldu; sonuçlar eksik olabilir.")] : [])
                self.protectedCount = output.protectedCount; self.scanning = false
                self.progress = output.cancelled ? L("Tarama durduruldu.") : L("Tarama tamamlandı.")
                self.updateDisk()
            }
        }
    }
    func cleanSelected() {
        guard !busy, !chosen.isEmpty else { return }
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
                self.history.insert(record, at: 0); self.history = Array(self.history.prefix(30))
                if let data = try? JSONEncoder().encode(self.history) { try? data.write(to: self.historyURL, options: .atomic) }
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
