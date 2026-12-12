import AppKit
import SwiftUI
import Combine
import Carbon
import YerAcCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var status: NSStatusItem!
    private let popover = NSPopover()
    private let metricsView=StatusMetricsView(frame:NSRect(x:0,y:0,width:156,height:22))
    private var timer: Timer?
    private var subscriptions = Set<AnyCancellable>()
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let identifier = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            other.activate(options: []); NSApp.terminate(nil); return
        }
        model.updates.canProceed = { [weak model] in model?.canUpdate ?? false }
        model.updates.beforeManualCheck = { [weak self] in self?.popover.performClose(nil) }
        model.updates.$sessionActive.assign(to: &model.$updateBusy)
        model.updates.start()
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.target = self; status.button?.action = #selector(toggle)
        popover.behavior = .transient; popover.animates = true
        popover.contentSize = NSSize(width: 470, height: 640)
        popover.contentViewController = NSHostingController(rootView: RootView(model: model))
        model.$scanning.combineLatest(model.$cleaning).sink { [weak self] scanning, cleaning in
            // Keep progress visible when a command or macOS authorization dialog
            // temporarily changes focus. The menu icon can still close the panel.
            self?.popover.behavior = scanning || cleaning ? .applicationDefined : .transient
        }.store(in: &subscriptions)
        model.statusChanged = { [weak self] in self?.refreshStatus() }
        refreshStatus()
        model.updateMenuHardware()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.model.updateDisk()
                self?.model.updates.resumeIfSafe()
                self?.model.fans.pulse()
                if self?.popover.isShown == true, self?.model.page == 4 { self?.model.updateSystem() }
                else {self?.model.updateMenuHardware()}
            }
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem || event?.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)?.booleanValue == true
        if !launchedAtLogin {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                if self?.popover.isShown == false { self?.toggle() }
            }
        }
    }
    private func refreshStatus() {
        guard let button = status?.button else { return }
        let warning = model.warning
        if model.compactMenuMetrics {
            if status.length != 156{status.length=156}
            if button.image != nil{button.image=nil}
            if !button.title.isEmpty{button.title=""}
            if metricsView.superview == nil {button.addSubview(metricsView)}
            metricsView.frame=NSRect(x:0,y:0,width:156,height:button.bounds.height)
            metricsView.autoresizingMask=[.height,.width]
            metricsView.update(disk:model.disk,hardware:model.menuHardware,warning:warning)
        }else{
            metricsView.removeFromSuperview();status.length=NSStatusItem.variableLength
            let image=NSImage(systemSymbolName:warning ? "exclamationmark.triangle.fill":"externaldrive",accessibilityDescription:"Yer Aç")
            image?.isTemplate = !warning;button.image=image;button.imagePosition = .imageLeading
            button.attributedTitle=NSAttributedString(string:L(" %@ boş",byteText(model.disk.available)),attributes:[
                .font:NSFont.monospacedDigitSystemFont(ofSize:10,weight:.medium),.foregroundColor:warning ? NSColor.systemRed:NSColor.labelColor])
        }
        button.contentTintColor=warning ? .systemRed:.labelColor
        let details=StatusMetricsView.details(model.menuHardware)
        button.toolTip=L("Yer Aç · %@ · %@ boş",L("%%%ld dolu",Int(model.disk.usedFraction*100)),byteText(model.disk.available))+"\n"+details
        button.setAccessibilityLabel(L("Yer Aç, %@ boş disk alanı%@",byteText(model.disk.available),warning ? L(", disk dolmak üzere"):"" )+", "+details)
    }

    @objc func toggle() {
        guard let button = status.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else { model.refreshLoginStatus(); NSApp.activate(ignoringOtherApps: true); popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY); popover.contentViewController?.view.window?.makeKey() }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard !model.scanning && !model.cleaning else{return .terminateCancel}
        if model.fans.active {
            model.fans.release{_ in sender.reply(toApplicationShouldTerminate:true)}
            return .terminateLater
        }
        return .terminateNow
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { if !popover.isShown { toggle() }; return false }
}

if CommandLine.arguments.contains("--hardware-status") {
    let value=HardwareMonitor().sample()
    let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    if let data=try? encoder.encode(value){print(String(decoding:data,as:UTF8.self))}
} else if CommandLine.arguments.contains("--system-status") {
    let monitor = SystemMonitor()
    _ = monitor.sample(includeProcesses: false)
    Thread.sleep(forTimeInterval: 0.2)
    if let data = try? JSONEncoder().encode(monitor.sample(includeProcesses: false)) { print(String(data: data, encoding: .utf8)!) }
} else if CommandLine.arguments.contains("--disk-status") {
    if let reading = DiskReading.current(), let data = try? JSONEncoder().encode(reading) { print(String(data: data, encoding: .utf8)!) }
} else if CommandLine.arguments.contains("--scan-summary") {
    let started = Date()
    let output = Scanner(policy: SafetyPolicy()).scan()
    let summary: [String: Any] = ["items": output.items.count, "safeBytes": output.items.filter { !$0.review }.reduce(Int64(0)) { $0 + $1.bytes }, "reviewBytes": output.items.filter(\.review).reduce(Int64(0)) { $0 + $1.bytes }, "protected": output.protectedCount, "notices": output.notices, "cancelled": output.cancelled, "flutterProjects": output.flutterProjects, "nextProjects": output.nextProjects, "directories": output.directoriesVisited, "seconds": Date().timeIntervalSince(started)]
    if let data = try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys]) { print(String(data: data, encoding: .utf8)!) }
} else {
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
