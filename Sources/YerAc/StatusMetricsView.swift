import AppKit
import YerAcCore

@MainActor final class StatusMetricsView:NSView {
    private var disk=DiskReading(total:0,available:0)
    private var hardware=HardwareReading()
    private var warning=false
    private var network:NetworkReading?
    private var indicators=MenuIndicators(disk:true,cpu:true,fan:true,network:false)
    override func hitTest(_ point:NSPoint)->NSView? {nil} // Preserve the status button's click/keyboard behavior.
    func update(disk:DiskReading,hardware:HardwareReading,warning:Bool,network:NetworkReading?=nil,indicators:MenuIndicators){
        self.indicators=indicators
        self.network=network
        self.disk=disk;self.hardware=hardware;self.warning=warning;needsDisplay=true
    }
    private static func fresh(_ reading:HardwareReading)->Bool {abs(reading.sampledAt.timeIntervalSinceNow)<12}
    static func details(_ reading:HardwareReading,showCPU:Bool=true,showFan:Bool=true)->String {
        guard showCPU || showFan else{return ""}
        guard fresh(reading) else{return L("Sıcaklık ve fan verileri bekleniyor.")}
        var parts:[String]=[]
        if showCPU{parts.append(L("CPU sıcaklığı: %@",reading.cpuPeak.map{String(format:"%.0f °C",$0)} ?? "N/A"))}
        if showFan{parts += reading.fans.map{fan in fan.name+": "+(fan.rpm.map{String(format:"%.0f RPM",$0)} ?? "N/A")}}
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
        var columns:[(String,String,NSColor,CGFloat,CGFloat)]=[],x:CGFloat=0
        if indicators.disk{columns.append((diskText,L("BOŞ"),warning ? .systemRed:.systemGreen,x,60));x+=60}
        if indicators.cpu{columns.append((temperature.map{String(format:"%.0f°",$0)} ?? "—","CPU °C",tempColor,x,44));x+=44}
        if indicators.fan{columns.append((fanText,"FAN RPM",rpm==nil ? .secondaryLabelColor:.systemCyan,x,52));x+=52}
        if indicators.network{
            let p=NSMutableParagraphStyle();p.alignment = .center
            let rows:[(String,NSColor,CGFloat)]=[("↓ "+networkRateText(network?.download),.systemTeal,10),("↑ "+networkRateText(network?.upload),.systemBlue,1)]
            for (value,color,y) in rows{(value as NSString).draw(in:NSRect(x:x,y:y,width:76,height:11),withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:7.5,weight:.semibold),.foregroundColor:color,.paragraphStyle:p])}
        }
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
