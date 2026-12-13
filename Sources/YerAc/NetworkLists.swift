import AppKit
import SwiftUI
import NetworkCore
import YerAcCore

struct NetworkListSource:Codable,Identifiable,Equatable {var id:String;var name:String;var detail:String;var url:URL?;var builtIn:Bool;var enabled:Bool;var updated:Date?;var entries:Int;var error:String?}
enum NetworkListInterval:String,Codable,CaseIterable {case daily,weekly,manual
    var title:String{switch self{case .daily:return L("Günlük");case .weekly:return L("Haftalık");case .manual:return L("Elle")}}
    var seconds:TimeInterval?{switch self{case .daily:return 86400;case .weekly:return 604800;case .manual:return nil}}
}
private struct NetworkListsSaved:Codable {var sources:[NetworkListSource];var interval:NetworkListInterval}
private let networkListMaxBytes=12_000_000
private enum NetworkListError:LocalizedError {case insecure,tooLarge,encoding,status(Int),empty
    var errorDescription:String?{switch self{case .insecure:return L("Yalnız https bağlantıları kullanılabilir.");case .tooLarge:return L("Dosya çok büyük.");case .encoding:return L("Liste metni UTF-8 olmalı.");case .status(let code):return L("Sunucu yanıtı: HTTP %ld",code);case .empty:return L("Listede geçerli kayıt bulunamadı.")}}}
private func networkListBuiltIn(_ id:String,_ name:String,_ detail:String,_ url:String)->NetworkListSource {NetworkListSource(id:id,name:name,detail:detail,url:URL(string:url),builtIn:true,enabled:false,updated:nil,entries:0,error:nil)}
private func networkListMessage(_ error:Error)->String {(error as? NetworkListError)?.errorDescription ?? L("İndirilemedi: %@",error.localizedDescription)}
private func networkListCacheURL(_ id:String)->URL {FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Yer Aç",isDirectory:true).appendingPathComponent("blocklists",isDirectory:true).appendingPathComponent(id+".txt")}
private func networkListWrite(_ text:String,id:String) throws {
    let url=networkListCacheURL(id)
    try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data(text.utf8).write(to:url,options:.atomic)
    try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
}
private func networkListRead(_ id:String)->String? {
    let url=networkListCacheURL(id)
    guard let size=(try? FileManager.default.attributesOfItem(atPath:url.path))?[.size] as? Int,size<=networkListMaxBytes,let data=try? Data(contentsOf:url) else{return nil}
    return String(data:data,encoding:.utf8)
}
private func networkListDownload(_ url:URL) async throws->String {
    guard url.scheme?.lowercased()=="https" else{throw NetworkListError.insecure}
    var request=URLRequest(url:url);request.timeoutInterval=30
    let (data,response)=try await URLSession.shared.data(for:request)
    guard response.url?.scheme?.lowercased()=="https" else{throw NetworkListError.insecure}
    let code=(response as? HTTPURLResponse)?.statusCode ?? 0
    guard code==200 else{throw NetworkListError.status(code)}
    guard data.count<=networkListMaxBytes else{throw NetworkListError.tooLarge}
    guard let text=String(data:data,encoding:.utf8) else{throw NetworkListError.encoding}
    return text
}

/// Downloaded and imported blocklists, merged into one list for the network extension.
@MainActor final class NetworkListsController:ObservableObject {
    @Published var sources:[NetworkListSource]=[]{didSet{save()}}
    @Published var interval:NetworkListInterval = .weekly{didSet{save();updateIfStale()}}
    @Published var busy=false
    @Published var merged=NetworkBlocklist(name:"")
    @Published var notice:String?
    var onChange:(()->Void)?
    private var rebuildID:UUID?
    init(){
        let saved=UserDefaults.standard.data(forKey:"networkBlocklists").flatMap{try? JSONDecoder().decode(NetworkListsSaved.self,from:$0)}
        let builtIns=[networkListBuiltIn("spamhaus-drop","Spamhaus DROP",L("Ele geçirilmiş IP blokları · Spamhaus"),"https://www.spamhaus.org/drop/drop.txt"),networkListBuiltIn("stevenblack","StevenBlack hosts",L("Reklam ve izleme alan adları · MIT lisansı"),"https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts")]
        var list=builtIns
        if let saved{
            let savedByID=Dictionary(saved.sources.map{($0.id,$0)},uniquingKeysWith:{$1})
            list=builtIns.map{builtIn in guard let state=savedByID[builtIn.id] else{return builtIn};var value=builtIn;value.enabled=state.enabled;value.updated=state.updated;value.entries=state.entries;value.error=state.error;return value}
            list+=saved.sources.filter{!$0.builtIn}
        }
        sources=list
        interval=saved?.interval ?? .weekly
        rebuild()
        updateIfStale()
        _=Timer.scheduledTimer(withTimeInterval:3600,repeats:true){[weak self] _ in Task{@MainActor in self?.updateIfStale()}}
    }
    private func save(){
        if let data=try? JSONEncoder().encode(NetworkListsSaved(sources:sources,interval:interval)){UserDefaults.standard.set(data,forKey:"networkBlocklists")}
    }
    private func mutate(_ id:String,_ change:(inout NetworkListSource)->Void){guard let index=sources.firstIndex(where:{$0.id==id}) else{return};change(&sources[index])}
    /// Downloads one source (or every enabled URL source when `id` is nil), then rebuilds the merged list.
    func update(_ id:String?=nil) async {await fetch(sources.filter{source in source.url != nil && (id == nil ? source.enabled : source.id == id)}.map(\.id))}
    private func fetch(_ ids:[String]) async {
        guard !busy,!ids.isEmpty else{return}
        busy=true;defer{busy=false}
        for id in ids {
            guard let source=sources.first(where:{$0.id==id}),let url=source.url else{continue}
            do{
                let text=try await networkListDownload(url)
                let name=source.name
                let count=try await Task.detached(priority:.utility){ () throws -> Int in
                    let count=NetworkBlocklist.parse(text,name:name).count
                    guard count>0 else{throw NetworkListError.empty}
                    try networkListWrite(text,id:id)
                    return count
                }.value
                mutate(id){$0.updated=Date();$0.entries=count;$0.error=nil}
            }catch{mutate(id){$0.error=networkListMessage(error)}}
        }
        rebuild()
    }
    /// Parses every enabled cached list off the main actor and publishes the merged result.
    func rebuild(){
        let enabled=sources.filter{$0.enabled}
        let name=String(enabled.map(\.name).joined(separator:", ").prefix(80))
        let ids=enabled.map(\.id)
        let token=UUID();rebuildID=token
        Task{
            let list=await Task.detached(priority:.utility){ () -> NetworkBlocklist in
                var out=NetworkBlocklist(name:name)
                for id in ids {if let text=networkListRead(id) {out.merge(NetworkBlocklist.parse(text,name:name))}}
                return out
            }.value
            guard rebuildID==token else{return}
            merged=list;onChange?()
        }
    }
    func setEnabled(_ id:String,_ value:Bool){
        mutate(id){$0.enabled=value}
        if value,let source=sources.first(where:{$0.id==id}),source.url != nil,!FileManager.default.fileExists(atPath:networkListCacheURL(id).path){Task{await update(id)}}
        else{rebuild()}
    }
    /// Accepts only https URLs with a host; returns false and sets `notice` when rejected.
    @discardableResult func addCustom(name:String,url:String)->Bool {
        let text=url.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let link=URL(string:text),link.scheme?.lowercased()=="https",let host=link.host,!host.isEmpty else{notice=L("Liste adresi geçersiz. https ile başlamalı.");return false}
        guard !sources.contains(where:{$0.url==link}) else{notice=L("Bu liste zaten ekli.");return false}
        let trimmed=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let id="custom-"+UUID().uuidString
        sources.append(NetworkListSource(id:id,name:trimmed.isEmpty ? host:String(trimmed.prefix(80)),detail:host,url:link,builtIn:false,enabled:true,updated:nil,entries:0,error:nil))
        notice=nil
        Task{await update(id)}
        return true
    }
    func importFile(_ url:URL){
        let id="file-"+UUID().uuidString
        Task{
            do{
                let count=try await Task.detached(priority:.utility){ () throws -> Int in
                    let size=(try url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? Int.max
                    guard size<=networkListMaxBytes else{throw NetworkListError.tooLarge}
                    let data=try Data(contentsOf:url)
                    guard let text=String(data:data,encoding:.utf8) else{throw NetworkListError.encoding}
                    let count=NetworkBlocklist.parse(text,name:url.lastPathComponent).count
                    guard count>0 else{throw NetworkListError.empty}
                    try networkListWrite(text,id:id)
                    return count
                }.value
                sources.append(NetworkListSource(id:id,name:url.lastPathComponent,detail:url.lastPathComponent,url:nil,builtIn:false,enabled:true,updated:Date(),entries:count,error:nil))
                notice=nil
                rebuild()
            }catch{notice=networkListMessage(error)}
        }
    }
    func remove(_ id:String){
        guard let source=sources.first(where:{$0.id==id}),!source.builtIn else{return}
        sources.removeAll{$0.id==id}
        try? FileManager.default.removeItem(at:networkListCacheURL(id))
        rebuild()
    }
    func updateIfStale(){
        guard let seconds=interval.seconds else{return}
        let cutoff=Date().addingTimeInterval(-seconds)
        let due=sources.filter{$0.enabled && $0.url != nil && ($0.updated ?? .distantPast)<cutoff}.map(\.id)
        guard !due.isEmpty else{return}
        Task{await fetch(due)}
    }
}

/// Sidebar section for blocklist sources, interval, and custom additions.
struct NetworkListsView:View {
    @ObservedObject var controller:NetworkListsController
    @ObservedObject var network:NetworkController
    @State private var customName=""
    @State private var customURL=""
    var body:some View{ScrollView{VStack(alignment:.leading,spacing:24){
        section(L("Engelleme listeleri"),symbol:"list.bullet.rectangle"){
            Text(L("Listeler yalnız Sessiz ve Sor modlarında uygulanır; Yalnız izle modunda uygulanmaz. Kendi izin kuralların listelerden önce gelir. Alan adı eşleşmesi yalnız macOS bağlantının adını verdiğinde çalışır; IP blokları her zaman eşleşir. Liste indirmek, listenin sunucusuna bağlanır.")).font(.callout).foregroundStyle(.secondary)
            HStack{Text(L("Etkin listelerde %ld kayıt",controller.merged.count)).font(.headline);Spacer();if controller.busy{ProgressView().controlSize(.small)};Button(L("Tümünü şimdi güncelle")){Task{await controller.update()}}.disabled(controller.busy)}
            if (network.extensionVersion ?? 0) < NetworkService.protocolVersion{Label(L("Listelerin uygulanması için ağ uzantısını güncelle: filtreyi kapatıp yeniden etkinleştir."),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(NetworkTheme.warning)}
            if let notice=controller.notice{Label(notice,systemImage:"info.circle").font(.caption).foregroundStyle(NetworkTheme.warning)}
        }
        card{ForEach(Array(controller.sources.enumerated()),id:\.element.id){index,source in
            if index>0{Divider()}
            HStack(alignment:.top,spacing:12){
                Toggle(isOn:Binding(get:{source.enabled},set:{controller.setEnabled(source.id,$0)})){VStack(alignment:.leading,spacing:4){Text(source.name).font(.headline);Text(source.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)}}.toggleStyle(.switch)
                Spacer(minLength:8)
                VStack(alignment:.trailing,spacing:4){
                    if let updated=source.updated{Text(L("%ld kayıt",source.entries)).font(.caption.monospacedDigit());Text(updated,style:.date).font(.caption2).foregroundStyle(.secondary)}
                    else{Text(L("Henüz indirilmedi")).font(.caption).foregroundStyle(.secondary)}
                    if let error=source.error{Label(error,systemImage:"exclamationmark.triangle").font(.caption2).foregroundStyle(NetworkTheme.warning).multilineTextAlignment(.trailing)}
                    HStack(spacing:8){
                        if source.url != nil{Button(L("Güncelle")){Task{await controller.update(source.id)}}.controlSize(.small).disabled(controller.busy)}
                        if !source.builtIn{Button(L("Kaldır")){controller.remove(source.id)}.controlSize(.small)}
                    }
                }
            }
        }}
        card{
            Picker(L("Güncelleme sıklığı"),selection:$controller.interval){ForEach(NetworkListInterval.allCases,id:\.self){Text($0.title).tag($0)}}.pickerStyle(.segmented)
            HStack{TextField(L("Liste adı (isteğe bağlı)"),text:$customName).frame(width:180);TextField("https://…",text:$customURL);Button(L("Liste ekle")){if controller.addCustom(name:customName,url:customURL){customName="";customURL=""}}.disabled(customURL.isEmpty)}
            HStack{Spacer();Button(L("Dosyadan içe aktar…")){importFile()}}
        }
    }.padding(32).frame(maxWidth:720,alignment:.leading).frame(maxWidth:.infinity)}}
    private func section<Content:View>(_ title:String,symbol:String,@ViewBuilder content:()->Content)->some View{VStack(alignment:.leading,spacing:16){Label(title,systemImage:symbol).font(.system(size:17,weight:.semibold));content()}.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:NetworkTheme.radius))}
    private func card<Content:View>(@ViewBuilder content:()->Content)->some View{VStack(alignment:.leading,spacing:14){content()}.padding(24).frame(maxWidth:.infinity,alignment:.leading).background(NetworkTheme.surface,in:RoundedRectangle(cornerRadius:NetworkTheme.radius))}
    private func importFile(){
        let panel=NSOpenPanel();panel.allowsMultipleSelection=false;panel.canChooseDirectories=false
        guard panel.runModal() == .OK,let url=panel.url else{return}
        controller.importFile(url)
    }
}
