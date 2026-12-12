import AppKit
import YerAcCore

@MainActor final class StatusMetricsView:NSView {
    private var disk=DiskReading(total:0,available:0)
    private var hardware=HardwareReading()
    private var warning=false
    override func hitTest(_ point:NSPoint)->NSView? {nil} // Preserve the status button's click/keyboard behavior.
    func update(disk:DiskReading,hardware:HardwareReading,warning:Bool){
        self.disk=disk;self.hardware=hardware;self.warning=warning;needsDisplay=true
    }
    private static func fresh(_ reading:HardwareReading)->Bool {abs(reading.sampledAt.timeIntervalSinceNow)<12}
    static func details(_ reading:HardwareReading)->String {
        guard fresh(reading) else{return L("Sıcaklık ve fan verileri bekleniyor.")}
        var parts=[L("CPU sıcaklığı: %@",reading.cpuPeak.map{String(format:"%.0f °C",$0)} ?? "N/A")]
        parts += reading.fans.map{fan in fan.name+": "+(fan.rpm.map{String(format:"%.0f RPM",$0)} ?? "N/A")}
        return parts.joined(separator:" · ")
    }
    override func draw(_ dirtyRect:NSRect) {
        let formatter=NumberFormatter();formatter.locale=AppLanguage.current.locale;formatter.maximumFractionDigits=0
        let gb=Double(max(0,disk.available))/1_000_000_000
        formatter.maximumFractionDigits=gb>=1000 ? 1:0
        let diskText=(formatter.string(from:NSNumber(value:gb>=1000 ? gb/1000:gb)) ?? "—")+(gb>=1000 ? " TB":" GB")
        let valid=Self.fresh(hardware)
        let temperature=valid ? hardware.cpuPeak:nil
        let rpm=valid ? hardware.fans.compactMap(\.rpm).max():nil
        let fanText=rpm.map{String(format:"%.1fk",$0/1000)} ?? "—"
        let tempColor:NSColor=temperature.map{$0>=90 ? .systemRed:($0>=80 ? .systemOrange:.systemGreen)} ?? .secondaryLabelColor
        let columns:[(String,String,NSColor,CGFloat,CGFloat)]=[
            (diskText,L("BOŞ"),warning ? .systemRed:.systemGreen,0,60),
            (temperature.map{String(format:"%.0f°",$0)} ?? "—","CPU °C",tempColor,60,44),
            (fanText,"FAN RPM",rpm==nil ? .secondaryLabelColor:.systemCyan,104,52)]
        let paragraph=NSMutableParagraphStyle();paragraph.alignment = .center
        let bottom=max(0,(bounds.height-22)/2)
        for (value,label,color,x,width) in columns {
            (value as NSString).draw(in:NSRect(x:x,y:bottom+9,width:width,height:13),withAttributes:[
                .font:NSFont.monospacedDigitSystemFont(ofSize:10,weight:.semibold),.foregroundColor:color,.paragraphStyle:paragraph])
            (label as NSString).draw(in:NSRect(x:x,y:bottom+1,width:width,height:8),withAttributes:[
                .font:NSFont.systemFont(ofSize:6.5,weight:.semibold),.foregroundColor:color.withAlphaComponent(0.85),.paragraphStyle:paragraph])
        }
    }
}
