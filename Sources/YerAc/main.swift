import AppKit
import SwiftUI
import Combine
import Carbon
import NetworkCore
import YerAcCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var status: NSStatusItem!
    private let popover = NSPopover()
    private let metricsView=StatusMetricsView(frame:NSRect(x:0,y:0,width:156,height:22))
    private lazy var menuAppIcon:NSImage = {
        if let url=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),let icon=NSImage(contentsOf:url){icon.size=NSSize(width:18,height:18);icon.isTemplate=false;return icon}
        let icon=NSImage(systemSymbolName:"externaldrive.fill.badge.checkmark",accessibilityDescription:"Yer Aç")!;icon.isTemplate=true;return icon
    }()
    private var timer: Timer?
    private lazy var networkWindow=NetworkWindow(controller:model.network,lists:model.lists,profiles:model.profiles,geo:model.geo)
    private lazy var promptWindow=NetworkPromptWindow(controller:model.network)
    private lazy var controlPanel=NetworkControlPanelWindow(controller:model.network,profiles:model.profiles)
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
        model.network.refresh()
        model.network.blocklist={[weak model] in model?.lists.merged ?? NetworkBlocklist(name:"")}
        model.lists.onChange={[weak model] in model?.network.pushBlocklist(force:true)}
        model.network.rulesChanged={[weak model] rules in model?.profiles.store(rules)}
        model.network.openWorkspace={ [weak self] in self?.popover.performClose(nil);self?.networkWindow.show() }
        model.network.openControlPanel={ [weak self] in self?.popover.performClose(nil);self?.controlPanel.show() }
        model.network.trafficChanged={ [weak self] in self?.refreshStatus() }
        model.network.showPrompt={ [weak self] prompt in self?.promptWindow.show(prompt) }
        model.analysis.objectWillChange.sink{[weak model] _ in model?.objectWillChange.send()}.store(in:&subscriptions)
        model.network.objectWillChange.sink{[weak model] _ in model?.objectWillChange.send()}.store(in:&subscriptions)
        model.profiles.objectWillChange.sink{[weak model] _ in model?.objectWillChange.send()}.store(in:&subscriptions)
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
        if model.menuNetworkRates{model.network.sampleTraffic()}
        controlPanel.restoreIfOpen()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.model.updateDisk()
                self?.model.updates.resumeIfSafe()
                self?.model.fans.pulse()
                if let self {
                    if self.model.network.enabled || self.model.network.workspaceVisible || (self.popover.isShown && self.model.page==8){self.model.network.refresh()}
                    if self.model.network.workspaceVisible || self.model.network.panelVisible || self.model.menuNetworkRates || (self.popover.isShown && self.model.page==8){self.model.network.sampleTraffic()}
                }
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
        let warning=model.warning,indicators=model.menuIndicators
        if indicators.visible {
            let width=CGFloat(indicators.width);if status.length != width{status.length=width}
            button.image=nil;button.title="";button.imagePosition = .noImage
            if metricsView.superview==nil{button.addSubview(metricsView)}
            metricsView.frame=NSRect(x:0,y:0,width:width,height:button.bounds.height);metricsView.autoresizingMask=[.height,.width]
            metricsView.update(disk:model.disk,hardware:model.menuHardware,warning:warning,network:indicators.network ? model.network.rates:nil,indicators:indicators)
        }else{
            metricsView.removeFromSuperview();status.length=NSStatusItem.squareLength
            button.attributedTitle=NSAttributedString(string:"");button.title="";button.image=menuAppIcon;button.imagePosition = .imageOnly
        }
        button.contentTintColor = .labelColor
        var details:[String]=[]
        if indicators.disk{details.append(L("%@ boş",byteText(model.disk.available)));if warning{details.append(L("Disk dolmak üzere"))}}
        let hardware=StatusMetricsView.details(model.menuHardware,showCPU:indicators.cpu,showFan:indicators.fan);if !hardware.isEmpty{details.append(hardware)}
        if indicators.network{details.append(L("İndirme %@ · Yükleme %@",networkRateText(model.network.rates?.download),networkRateText(model.network.rates?.upload)))}
        let description=details.isEmpty ? L("Yer Aç arka planda çalışıyor. Açmak için tıkla."):"Yer Aç · "+details.joined(separator:" · ")
        button.toolTip=description;button.setAccessibilityLabel(description)

    }

    @objc func toggle() {
        guard let button = status.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else { model.refreshLoginStatus(); NSApp.activate(ignoringOtherApps: true); popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY); popover.contentViewController?.view.window?.makeKey() }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard !model.analysis.busy && !model.scanning && !model.cleaning else{return .terminateCancel}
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
