import AppKit
import SwiftUI
import YerAcCore

@MainActor final class AnalysisController:ObservableObject {
    @Published var root:URL?
    @Published var snapshot:DiskSnapshot?
    @Published var previous:DiskSnapshot?
    @Published var duplicates:DuplicateScan?
    @Published var selected=Set<String>()
    @Published var busy=false
    @Published var message=""
    private var token:Cancellation?
    private var history:[DiskSnapshot]=[]
    init(){if let data=UserDefaults.standard.data(forKey:"diskSnapshots"),data.count<=1_000_000,let list=try? JSONDecoder().decode([DiskSnapshot].self,from:data){history=Array(list.suffix(30))}}
    func choose(excluded:[URL]){
        let panel=NSOpenPanel();panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.message=L("Disk haritası için kendi belge veya indirme klasörünü seç.")
        if panel.runModal() == .OK,let url=panel.url{open(url,excluded:excluded)}
    }
    func open(_ url:URL,excluded:[URL]){
        guard !busy else{return};guard ReviewManager(excluded:excluded).acceptsFileRoot(url) else{message=L("Sistem, Library, bulut veya hariç tutulan klasörler analiz edilmez.");return}
        root=url;snapshot=nil;previous=nil;duplicates=nil;selected.removeAll();message=""
    }
    func cancel(){token?.cancel()}
    func invalidate(){snapshot=nil;previous=nil;duplicates=nil;selected.removeAll()}
    func scan(excluded:[URL],duplicates:Bool=false){
        guard !busy,let root else{return};let token=Cancellation();self.token=token;busy=true;message="";selected.removeAll()
        let analyzer=DiskAnalyzer(excluded:excluded),finder=DuplicateFinder(excluded:excluded)
        Task.detached(priority:.utility){[self] in
            do{
                if duplicates {
                    let output=try finder.scan(root,cancellation:token)
                    await MainActor.run{self.duplicates=output;self.message=output.notices.first ?? "";self.busy=false}
                }else{
                    let output=try analyzer.scan(root,cancellation:token)
                    await MainActor.run{
                        self.previous=self.history.last{$0.root==output.root && $0.device==output.device && $0.inode==output.inode && $0.policy==output.policy}
                        self.snapshot=output
                        if output.complete && output.items.count<=256 {
                            self.history.append(output);self.history=Array(self.history.suffix(30))
                            if let data=try? JSONEncoder().encode(self.history),data.count<=1_000_000{UserDefaults.standard.set(data,forKey:"diskSnapshots")}
                        }
                        self.message=output.complete ? "":L("Kısmi tarama: süre, erişim veya paket sınırı. Büyüme geçmişine kaydedilmedi.");self.busy=false
                    }
                }
            }catch{await MainActor.run{self.message=error.localizedDescription;self.busy=false}}
        }
    }
    func trash(excluded:[URL]){
        guard !busy,let scan=duplicates,!selected.isEmpty else{return}
        busy=true;let token=Cancellation();self.token=token;let chosen=selected,finder=DuplicateFinder(excluded:excluded)
        Task.detached(priority:.utility){[self] in
            let result=finder.moveSelected(scan,selected:chosen,cancellation:token)
            await MainActor.run{self.message=L("%ld dosya Çöp Kutusu’na taşındı.",result.moved.count)+" "+result.errors.joined(separator:" ");self.duplicates=nil;self.selected.removeAll();self.busy=false}
        }
    }
}
