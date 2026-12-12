import SwiftUI
import AppKit
import YerAcCore

struct AnalysisView:View {
    @ObservedObject var model:AppModel
    @ObservedObject var controller:AnalysisController
    @State private var mode=0
    @State private var confirm=false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12){
                Picker(L("Analiz"),selection:$mode){Text(L("Disk haritası")).tag(0);Text(L("Yinelenenler")).tag(1)}.pickerStyle(.segmented).disabled(controller.busy)
                HStack{
                    Button(L("Klasör seç…")){controller.choose(excluded:model.excludedURLs)}.disabled(model.busy)
                    Spacer()
                    if controller.busy {ProgressView().controlSize(.small);Button(L("Durdur")){controller.cancel()}}
                    else{Button(L("Tara")){controller.scan(excluded:model.excludedURLs,duplicates:mode==1)}.disabled(model.busy || controller.root==nil)}
                }
                if let root=controller.root{Text(root.path.replacingOccurrences(of:NSHomeDirectory(),with:"~")).font(.caption).textSelection(.enabled)}
                Text(L("Bulut dosyaları indirilmez. Sistem, gizli dosyalar ve paket içerikleri atlanır. Büyük klasörlerde daha dar bir kapsam seç.")).font(.caption2).foregroundStyle(.secondary)
                if !controller.message.isEmpty{Text(controller.message).font(.caption).foregroundStyle(.orange)}
                if mode==0,let snapshot=controller.snapshot {
                    Text(L("Taranan alan: %@",byteText(snapshot.bytes))).font(.headline)
                    DiskTreemap(items:Array(snapshot.items.prefix(16)),open:{item in if item.directory{controller.open(URL(fileURLWithPath:item.path),excluded:model.excludedURLs)}}).frame(height:155)
                    Text(L("Boyutlar diskte ayrılan blok tahminidir; APFS paylaşımları gerçek kazanımı değiştirebilir. Harita en büyük 16 öğeyi gösterir.")).font(.caption2).foregroundStyle(.secondary)
                    ForEach(Array(snapshot.items.prefix(100))){item in
                        HStack{Image(systemName:item.directory ? "folder":"doc").foregroundStyle(.mint);Text(item.name).lineLimit(1);Spacer();Text(byteText(item.bytes)).monospacedDigit()}.font(.caption)
                            .contextMenu{Button(L("Finder’da göster")){NSWorkspace.shared.selectFile(item.path,inFileViewerRootedAtPath:"")}}
                    }
                    if let previous=controller.previous,previous.complete,snapshot.complete {
                        Divider();Text(L("Önceki taramadan bu yana")).font(.headline)
                        Text(previous.date,style:.date).font(.caption2).foregroundStyle(.secondary)
                        ForEach(snapshot.growth(since:previous).prefix(20),id:\.0.id){item,delta in
                            HStack{Text(item.name).lineLimit(1);Spacer();Text((delta>=0 ? "+":"−")+byteText(abs(delta))).foregroundStyle(delta>0 ? .orange:.mint)}.font(.caption)
                        }
                    }
                }
                if mode==1,let scan=controller.duplicates {
                    Text(L("%ld yinelenen grup",scan.groups.count)).font(.headline)
                    Text(L("Taşınacak kopyaları kendin seç. Her grupta en az bir kopya korunur. Kaynak kodlar, anahtarlar, veritabanları ve proje dosyaları kapsam dışıdır. 1 KB–256 MB dosyalar, tarama başına en fazla 512 MB içerik karşılaştırılır.")).font(.caption2).foregroundStyle(.secondary)
                    ForEach(scan.groups){group in
                        VStack(alignment:.leading,spacing:7){
                            Text(L("Kopya başına %@",byteText(group.files.first?.bytes ?? 0))).font(.caption.bold())
                            ForEach(group.files){file in
                                Toggle(isOn:Binding(get:{controller.selected.contains(file.id)},set:{value in
                                    if value{controller.selected.insert(file.id)}else{controller.selected.remove(file.id)}
                                })){Text(file.url.path.replacingOccurrences(of:controller.root?.path ?? "",with:".")).font(.caption).lineLimit(2)}
                                .disabled(controller.busy || (!controller.selected.contains(file.id) && group.files.filter{!controller.selected.contains($0.id)}.count<=1))
                                .contextMenu{Button(L("Finder’da göster")){NSWorkspace.shared.selectFile(file.url.path,inFileViewerRootedAtPath:"")}}
                            }
                        }.padding(10).background(.primary.opacity(0.04),in:RoundedRectangle(cornerRadius:9))
                    }
                    Button(L("Seçilen kopyaları Çöp’e taşı…"),role:.destructive){confirm=true}.disabled(model.busy || controller.selected.isEmpty)
                }
            }.padding(18)
        }.alert(L("Seçilen kopyalar Çöp’e taşınsın mı?"),isPresented:$confirm){Button(L("Vazgeç"),role:.cancel){};Button(L("Çöp’e taşı"),role:.destructive){controller.trash(excluded:model.excludedURLs)}}message:{Text(L("Dosyalar yeniden doğrulanır; değişen veya kullanımda olan öğeler atlanır. Geri almak için Finder’daki Çöp Kutusu’nu kullan."))}
    }
}
private struct DiskTreemap:View {
    let items:[DiskMapItem],open:(DiskMapItem)->Void
    private let colors:[Color]=[.mint,.blue,.purple,.orange,.cyan,.pink]
    var body:some View{GeometryReader{g in
        let rectangles=layout(items,in:CGRect(origin:.zero,size:g.size))
        ZStack(alignment:.topLeading){ForEach(Array(items.enumerated()),id:\.element.id){i,item in
            let rect=rectangles[i]
            Button{open(item)}label:{VStack(alignment:.leading,spacing:2){Text(item.name).lineLimit(1);if rect.height>34{Text(byteText(item.bytes)).lineLimit(1)}}.font(.system(size:10,weight:.medium)).padding(5).frame(width:max(0,rect.width-2),height:max(0,rect.height-2),alignment:.topLeading).background(colors[i%colors.count].opacity(0.28),in:RoundedRectangle(cornerRadius:4)).clipped()}.buttonStyle(.plain).offset(x:rect.minX,y:rect.minY).help(item.name+" · "+byteText(item.bytes))
        }}
    }}
    private func layout(_ nodes:[DiskMapItem],in rect:CGRect)->[CGRect]{
        guard nodes.count>1 else{return nodes.isEmpty ? []:[rect]}
        let total=max(1,nodes.reduce(Int64(0)){$0+max(1,$1.bytes)}),mid=max(1,nodes.count/2)
        let first=Array(nodes.prefix(mid)),rest=Array(nodes.dropFirst(mid)),fraction=CGFloat(first.reduce(Int64(0)){$0+max(1,$1.bytes)})/CGFloat(total)
        let a:CGRect,b:CGRect
        if rect.width>=rect.height{a=CGRect(x:rect.minX,y:rect.minY,width:rect.width*fraction,height:rect.height);b=CGRect(x:a.maxX,y:rect.minY,width:rect.width-a.width,height:rect.height)}
        else{a=CGRect(x:rect.minX,y:rect.minY,width:rect.width,height:rect.height*fraction);b=CGRect(x:rect.minX,y:a.maxY,width:rect.width,height:rect.height-a.height)}
        return layout(first,in:a)+layout(rest,in:b)
    }
}
