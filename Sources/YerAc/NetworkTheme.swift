import AppKit
import SwiftUI
import NetworkCore
import YerAcCore

enum NetworkTheme {
    static let accent=Color(nsColor:NSColor(name:nil){$0.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? NSColor(srgbRed:0.50,green:0.89,blue:0.74,alpha:1):NSColor(srgbRed:0.10,green:0.43,blue:0.32,alpha:1)})
    static let primary=Color(red:0.10,green:0.39,blue:0.29)
    private static func adaptive(_ light:NSColor,_ dark:NSColor)->Color{Color(nsColor:NSColor(name:nil){$0.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light})}
    static let download=adaptive(NSColor(srgbRed:0,green:0.40,blue:0.44,alpha:1),NSColor(srgbRed:0.36,green:0.80,blue:0.87,alpha:1))
    static let upload=adaptive(NSColor(srgbRed:0.10,green:0.30,blue:0.72,alpha:1),NSColor(srgbRed:0.38,green:0.65,blue:1,alpha:1))
    static let deny=adaptive(NSColor(srgbRed:0.68,green:0.10,blue:0.14,alpha:1),NSColor(srgbRed:1,green:0.57,blue:0.54,alpha:1))
    static let warning=adaptive(NSColor(srgbRed:0.48,green:0.29,blue:0,alpha:1),NSColor(srgbRed:1,green:0.76,blue:0.40,alpha:1))
    static let surface=Color(nsColor:.controlBackgroundColor)
    static let background=Color(nsColor:.windowBackgroundColor)
    static let radius:CGFloat=12,spacing:CGFloat=16
    static let titleFont=Font.system(size:22,weight:.semibold,design:.rounded)
    static let metricFont=Font.system(size:24,weight:.semibold,design:.rounded)
    static let bodyFont=Font.system(size:13)
    static let emphasisFont=Font.system(size:13,weight:.semibold)
}
struct NetworkBadge:View {
    let title:String,symbol:String,color:Color
    var body:some View{Label(title,systemImage:symbol).font(.system(size:11,weight:.semibold)).padding(.horizontal,10).padding(.vertical,6).foregroundStyle(color).background(color.opacity(0.12),in:Capsule())}
}
@MainActor enum AppIconCache {
    static let cache=NSCache<NSString,NSImage>()
    static func icon(_ path:String)->NSImage {
        if let value=cache.object(forKey:path as NSString){return value}
        let original=path.isEmpty ? NSImage(systemSymbolName:"app.dashed",accessibilityDescription:nil)!:NSWorkspace.shared.icon(forFile:path)
        let image=NSImage(size:NSSize(width:32,height:32));image.lockFocus();original.draw(in:NSRect(x:0,y:0,width:32,height:32));image.unlockFocus()
        cache.countLimit=128;cache.setObject(image,forKey:path as NSString);return image
    }
}
struct NetworkAppIcon:View {
    let app:NetworkApp
    var size:CGFloat=30
    var body:some View{Image(nsImage:AppIconCache.icon(app.path)).resizable().interpolation(.high).frame(width:size,height:size).accessibilityHidden(true)}
}
struct NetworkTrafficPlot:View {
    let points:[NetworkTrafficPoint]
    private var visible:[NetworkTrafficPoint]{guard let last=points.last else{return []};return points.filter{$0.date>=last.date.addingTimeInterval(-360)}}
    var body:some View{GeometryReader{proxy in
        let ceiling=max(1024,visible.map{max($0.download,$0.upload)}.max() ?? 1024)
        let half=proxy.size.height/2
        ZStack{
            Path{p in p.move(to:CGPoint(x:0,y:half));p.addLine(to:CGPoint(x:proxy.size.width,y:half))}.stroke(.secondary.opacity(0.18),lineWidth:1)
            plot(proxy.size,ceiling:ceiling,download:true,fill:true).fill(NetworkTheme.download.opacity(0.17))
            plot(proxy.size,ceiling:ceiling,download:false,fill:true).fill(NetworkTheme.upload.opacity(0.14))
            plot(proxy.size,ceiling:ceiling,download:true,fill:false).stroke(NetworkTheme.download,lineWidth:1.6)
            plot(proxy.size,ceiling:ceiling,download:false,fill:false).stroke(NetworkTheme.upload,lineWidth:1.6)
        }
    }.accessibilityElement(children:.ignore).accessibilityLabel(L("Son ağ hızı örnekleri. Üstte indirme, altta yükleme."))}
    private func plot(_ size:CGSize,ceiling:Double,download:Bool,fill:Bool)->Path {
        Path{p in
            guard visible.count>1,let last=visible.last,let first=visible.first else{return};let mid=size.height/2,start=last.date.addingTimeInterval(-360)
            if fill{p.move(to:CGPoint(x:size.width*CGFloat(first.date.timeIntervalSince(start)/360),y:mid))}
            for (i,point) in visible.enumerated(){let x=size.width*CGFloat(point.date.timeIntervalSince(start)/360),value=download ? point.download:point.upload
                let y=mid+(download ? -1.0:1.0)*CGFloat(min(1,max(0,value)/ceiling))*(mid-6)
                if i==0 && !fill{p.move(to:CGPoint(x:x,y:y))}else{p.addLine(to:CGPoint(x:x,y:y))}
            }
            if fill{p.addLine(to:CGPoint(x:size.width,y:mid));p.closeSubpath()}
        }
    }
}
func networkRateText(_ value:Double?)->String{guard let value,value.isFinite,value>=0 else{return "—"};return byteText(Int64(min(Double(Int64.max/2),value)))+"/s"}
