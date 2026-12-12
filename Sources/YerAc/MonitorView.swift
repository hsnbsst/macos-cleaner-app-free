import SwiftUI
import AppKit
import YerAcCore

private let monitorMint = Color(red: 0.19, green: 0.66, blue: 0.48)

struct MonitorView: View {
    @ObservedObject var model: AppModel
    @State private var hardware=false
    private var reading: SystemReading { model.system }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text(L("Mac’ine bir bakış")).font(.headline); Spacer(); Text(L("3 saniyede bir")).font(.caption2).foregroundStyle(.secondary) }
                Picker(L("İzleme görünümü"),selection:$hardware){
                    Text(L("Genel")).tag(false)
                    Text(L("Fanlar ve sıcaklıklar")).tag(true)
                }.pickerStyle(.segmented)
                if hardware { HardwareView(model:model,controller:model.fans) }
                else {
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
                    tile(L("CPU"), symbol: "cpu", value: reading.cpu.map { percent($0.used) } ?? "—", detail: L("Kullanım")) {
                        Sparkline(values: model.cpuHistory, color: monitorMint, maximum: 1).frame(height: 32)
                    }
                    tile(L("Bellek"), symbol: "memorychip", value: reading.memory.map { byteText($0.available) } ?? "—", detail: L("Kullanılabilir · %@", byteText(reading.memory?.total ?? 0))) {
                        ProgressView(value: reading.memory.map { Double($0.used) / Double(max(1, $0.total)) } ?? 0).tint(pressureColor).padding(.vertical, 10)
                    }
                    tile(L("Pil"), symbol: reading.battery?.charging == true ? "battery.100percent.bolt" : "battery.75percent", value: reading.battery.map { L("%%%ld", $0.percent) } ?? "—", detail: batteryStatus) {
                        Text(reading.battery?.minutes.map { L("Tahmini %ld dk", $0) } ?? L("Süre bilgisi yok")).font(.caption2).foregroundStyle(.secondary).frame(height: 32)
                    }
                    tile(L("Ağ trafiği"), symbol: "network", value: rate(reading.network?.download), detail: L("İndirme")) {
                        HStack { Image(systemName: "arrow.up"); Text(rate(reading.network?.upload)); Spacer() }.font(.caption2).foregroundStyle(.secondary).frame(height: 32)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Label(L("Bellek ayrıntıları"), systemImage: "memorychip").font(.caption.weight(.semibold))
                    detailRow(L("Bellek baskısı"), pressureTitle, color: pressureColor)
                    detailRow(L("Kullanılan"), reading.memory.map { byteText($0.used) } ?? "—")
                    detailRow(L("Kablolu bellek"), reading.memory.map { byteText($0.wired) } ?? "—")
                    detailRow(L("Sıkıştırılmış"), reading.memory.map { byteText($0.compressed) } ?? "—")
                    detailRow(L("Takas alanı"), reading.memory?.swap.map { byteText($0) } ?? "—")
                    Text(L("macOS belleği gerektiğinde yönetir. Bu görünüm RAM’i zorla boşaltmaz.")).font(.caption2).foregroundStyle(.secondary)
                }.panel()
                VStack(alignment: .leading, spacing: 10) {
                    Label(L("Ağ etkinliği"), systemImage: "waveform.path").font(.caption.weight(.semibold))
                    Sparkline(values: model.downloadHistory, color: monitorMint).frame(height: 45)
                    Sparkline(values: model.uploadHistory, color: .blue).frame(height: 32)
                    Text(L("Yerel arayüz sayaçları (%@). İnternet hız testi değildir; VPN sanal arayüzleri çift sayılmaz.", reading.network?.interfaces.joined(separator: ", ").nonEmpty ?? "—")).font(.caption2).foregroundStyle(.secondary)
                }.panel()
                VStack(alignment: .leading, spacing: 10) {
                    detailRow(L("Pil durumu"), batteryHealth)
                    detailRow(L("Pil sıcaklığı"), reading.battery?.temperatureCelsius.map { "\($0) °C" } ?? L("Bilgi yok"))
                    detailRow(L("Çalışma süresi"), uptime)
                    detailRow(L("Isı durumu"), thermalTitle, color: reading.thermal >= 2 ? .orange : monitorMint)
                    Text(L("Isı durumu macOS tarafından bildirilir; sıcaklık veya donanım sağlık yüzdesi değildir.")).font(.caption2).foregroundStyle(.secondary)
                }.panel()
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text(L("En çok bellek kullananlar")).font(.caption.weight(.semibold)); Spacer(); Text(L("RSS")).font(.caption2).foregroundStyle(.secondary) }
                    ForEach(reading.processes) { process in
                        HStack(spacing: 8) {
                            Image(nsImage: NSRunningApplication(processIdentifier: process.id)?.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!).resizable().frame(width: 20, height: 20)
                            Text(NSRunningApplication(processIdentifier: process.id)?.localizedName ?? process.name).font(.caption).lineLimit(1)
                            Spacer(); Text(byteText(process.memory)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    Text(L("RSS süreç başına yerleşik bellektir; paylaşılan sayfalar nedeniyle toplam bellekle birebir toplanmaz.")).font(.caption2).foregroundStyle(.secondary)
                    Button(L("Etkinlik Monitörü’nü aç")) { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }.buttonStyle(.bordered)
                }.panel()
                }
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
    }
    private func tile<Content: View>(_ title: String, symbol: String, value: String, detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 23, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
    private func detailRow(_ title: String, _ value: String, color: Color = .secondary) -> some View {
        HStack { Text(title); Spacer(); Text(value).monospacedDigit().foregroundStyle(color) }.font(.caption)
    }
    private var batteryStatus: String {
        guard let b = reading.battery else { return L("Dahili pil bulunamadı") }
        return b.charging ? L("Şarj oluyor") : (b.externalPower ? L("Güç adaptörüne bağlı") : L("Pille çalışıyor"))
    }
    private var pressureTitle: String {
        switch reading.memory?.pressure { case 1: return L("Normal"); case 2: return L("Yükselmiş"); case 4: return L("Kritik"); default: return L("Bilgi yok") }
    }
    private var batteryHealth: String {
        switch reading.battery?.health {
        case "Good": return L("İyi")
        case "Fair": return L("Sınırlı kapasite")
        case "Poor": return L("Servis gerekebilir")
        case "Check Battery": return L("Pili kontrol et")
        default: return reading.battery?.health ?? L("Bilgi yok")
        }
    }
    private var pressureColor: Color { reading.memory?.pressure == 4 ? .red : (reading.memory?.pressure == 2 ? .orange : monitorMint) }
    private var thermalTitle: String {
        switch reading.thermal { case 0: return L("Normal"); case 1: return L("Yükselmiş"); case 2: return L("Ciddi"); case 3: return L("Kritik"); default: return L("Bilgi yok") }
    }
    private var uptime: String { let hours = Int(reading.uptime) / 3600; return L("%ld gün %ld sa", hours / 24, hours % 24) }
    private func percent(_ value: Double) -> String { L("%%%ld", Int(value * 100)) }
    private func rate(_ value: Double?) -> String { value.map { byteText(Int64(max(0, $0))) + "/s" } ?? "—" }
}
private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
private extension View {
    func panel() -> some View { self.frame(maxWidth: .infinity, alignment: .leading).padding(13).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12)) }
}
private struct Sparkline: View {
    let values: [Double]
    let color: Color
    var maximum: Double? = nil
    var body: some View {
        GeometryReader { proxy in
            let maxValue = max(1, maximum ?? values.max() ?? 1)
            Path { path in
                for (index, value) in values.enumerated() {
                    let point = CGPoint(x: proxy.size.width * Double(index) / Double(max(1, values.count - 1)), y: proxy.size.height * (1 - min(1, max(0, value / maxValue))))
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }.accessibilityHidden(true)
    }
}
