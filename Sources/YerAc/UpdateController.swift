import AppKit
import Combine
import Sparkle
import SwiftUI
import YerAcCore

@MainActor final class UpdateController: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var automaticChecks = false
    @Published private(set) var automaticInstall = false
    @Published private(set) var sessionActive = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var error: String?
    var canProceed: () -> Bool = { false }
    var beforeManualCheck: (() -> Void)?
    private var deferredInstall: (() -> Void)?
    private var started = false
    private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    func start() {
        guard !started else { return }
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticChecks)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticInstall)
        updater.publisher(for: \.sessionInProgress).assign(to: &$sessionActive)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        do { try updater.start(); started = true }
        catch { self.error = error.localizedDescription }
    }
    func check() {
        guard started, canCheck, canProceed() else { return }
        error = nil; beforeManualCheck?()
        controller.checkForUpdates(nil)
    }
    func setAutomaticChecks(_ enabled: Bool) { controller.updater.automaticallyChecksForUpdates = enabled }
    func setAutomaticInstall(_ enabled: Bool) { controller.updater.automaticallyDownloadsUpdates = enabled }
    func resumeIfSafe() {
        guard canProceed(), let install = deferredInstall else { return }
        deferredInstall = nil; install()
    }
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard canProceed() else {
            throw NSError(domain: "com.kustasoft.yerac.update", code: 1, userInfo: [NSLocalizedDescriptionKey: L("Tarama veya temizlik sürerken güncelleme bekletilir.")])
        }
    }
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock install: @escaping () -> Void) -> Bool {
        guard !canProceed() else { return false }
        deferredInstall = install; return true
    }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        // Sparkle uses this code for the successful "already up to date" outcome.
        self.error = (error as NSError).code == 1001 ? nil : error.localizedDescription
        deferredInstall = nil
    }
}

struct UpdateCheckButton: View {
    @ObservedObject var updater: UpdateController
    var blocked: Bool
    var body: some View {
        Button { updater.check() } label: { Label(L("Güncellemeleri kontrol et…"), systemImage: "arrow.down.circle") }
            .disabled(blocked || !updater.canCheck)
    }
}
struct UpdateSettingsView: View {
    @ObservedObject var updater: UpdateController
    var blocked: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UpdateCheckButton(updater: updater, blocked: blocked)
            Toggle(L("Güncellemeleri otomatik kontrol et"), isOn: Binding(get: { updater.automaticChecks }, set: { updater.setAutomaticChecks($0) }))
                .disabled(blocked)
            Toggle(L("Güncellemeleri otomatik indir ve kur"), isOn: Binding(get: { updater.automaticInstall }, set: { updater.setAutomaticInstall($0) }))
                .disabled(blocked || !updater.automaticChecks)
            Text(L("Otomatik seçenekler başlangıçta kapalıdır. Kontrol açıksa günde bir GitHub’a bağlanır. Kurulum seçeneği açıksa indirilen güncelleme uygun olduğunda veya uygulamadan çıkarken kurulabilir. Dosyaların gönderilmez."))
                .font(.caption).foregroundStyle(.secondary)
            if let date = updater.lastCheck {
                HStack { Text(L("Son kontrol:")); Text(date, style: .date); Text(date, style: .time) }.font(.caption).foregroundStyle(.secondary)
            }
            if let error = updater.error { Text(L("Güncelleme tamamlanamadı: %@", error)).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
        }
    }
}
