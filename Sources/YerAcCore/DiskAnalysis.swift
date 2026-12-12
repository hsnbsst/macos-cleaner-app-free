import Foundation
import Darwin
import CryptoKit

public struct DiskMapItem:Codable,Identifiable,Equatable,Sendable {
    public var id:String {path}
    public let path:String,name:String,bytes:Int64,directory:Bool
}
public struct DiskSnapshot:Codable,Identifiable,Sendable {
    public var id:UUID=UUID()
    public let root:String,device:UInt64,inode:UInt64,policy:String,date:Date,bytes:Int64,items:[DiskMapItem],complete:Bool
    public let entries:Int,skipped:Int
    public init(root:String,stamp:FileStamp,policy:String,bytes:Int64,items:[DiskMapItem],complete:Bool,entries:Int,skipped:Int,date:Date=Date()){
        self.root=root;device=stamp.device;inode=stamp.inode;self.policy=policy;self.bytes=bytes;self.items=items;self.complete=complete;self.entries=entries;self.skipped=skipped;self.date=date
    }
    public func growth(since prior:DiskSnapshot)->[(DiskMapItem,Int64)] {
        guard complete,prior.complete,root==prior.root,device==prior.device,inode==prior.inode,policy==prior.policy else{return []}
        let old=Dictionary(uniqueKeysWithValues:prior.items.map{($0.path,$0.bytes)})
        let current=Set(items.map(\.path))
        let removed=prior.items.filter{!current.contains($0.path)}.map{($0,-$0.bytes)}
        return (items.map{($0,$0.bytes-(old[$0.path] ?? 0))}+removed).filter{$0.1 != 0}.sorted{$0.1>$1.1}
    }
}
struct AnalysisStamp:Equatable {
    let device:Int32,inode:UInt64,size:Int64,blocks:Int64,mode:UInt16,links:UInt16
    let mtime:Int,mnano:Int,ctime:Int,cnano:Int
    init?(_ url:URL){var s=stat();guard lstat(url.path,&s)==0 else{return nil};self.init(s)}
    init(_ s:stat){device=s.st_dev;inode=s.st_ino;size=s.st_size;blocks=s.st_blocks;mode=s.st_mode;links=s.st_nlink;mtime=s.st_mtimespec.tv_sec;mnano=s.st_mtimespec.tv_nsec;ctime=s.st_ctimespec.tv_sec;cnano=s.st_ctimespec.tv_nsec}
    var directory:Bool{mode & UInt16(S_IFMT)==S_IFDIR}
    var regular:Bool{mode & UInt16(S_IFMT)==S_IFREG}
    var identity:String{"\(device):\(inode)"}
}
public final class DiskAnalyzer {
    private let policy:ReviewManager
    public init(home:URL=FileManager.default.homeDirectoryForCurrentUser,excluded:[URL]=[]){policy=ReviewManager(home:home,excluded:excluded)}
    public func scan(_ root:URL,cancellation:Cancellation=Cancellation(),seconds:Double=20,maxEntries:Int=50_000)throws->DiskSnapshot {
        guard policy.acceptsFileRoot(root),LocalFiles.local(root),let stamp=FileStamp.read(root),let rootStat=AnalysisStamp(root) else{throw ReviewError.unsafe}
        let guardrail=ScanGuard(path:root.path,maxEntries:maxEntries,maxSeconds:seconds)
        var totals:[String:Int64]=[:],nodes:[String:DiskMapItem]=[:],seen=Set<String>(),entries=0,skipped=0,complete=true
        var stack:[(URL,String,Int)]=[]
        guard let children=LocalFiles.children(root,cancellation:cancellation) else{throw ReviewError.limit}
        for child in children{stack.append((child,child.path,0))}
        while let (url,top,depth)=stack.popLast(){
            if cancellation.isCancelled || !guardrail.check(entry:true){complete=false;break}
            autoreleasepool {
                entries+=1
                guard depth<64,!url.lastPathComponent.hasPrefix("."),!policy.exclusions.contains(url),LocalFiles.local(url),
                      let s=AnalysisStamp(url),s.device==rootStat.device,s.directory || s.regular,
                      url.standardizedFileURL.path==url.resolvingSymlinksInPath().standardizedFileURL.path else{skipped+=1;return}
                if nodes[top]==nil{nodes[top]=DiskMapItem(path:top,name:URL(fileURLWithPath:top).lastPathComponent,bytes:0,directory:s.directory)}
                guard seen.insert(s.identity).inserted else{return}
                totals[top,default:0]+=max(0,s.blocks*512)
                if s.directory {
                    if (try? url.resourceValues(forKeys:[.isPackageKey]).isPackage)==true{skipped+=1;complete=false;return}
                    guard let nested=LocalFiles.children(url,cancellation:cancellation) else{skipped+=1;complete=false;return}
                    for child in nested{stack.append((child,top,depth+1))}
                }
            }
        }
        guard FileStamp.read(root)==stamp else{throw ReviewError.changed}
        let items=nodes.values.map{DiskMapItem(path:$0.path,name:$0.name,bytes:totals[$0.path] ?? 0,directory:$0.directory)}.sorted{$0.bytes>$1.bytes}
        return DiskSnapshot(root:root.path,stamp:stamp,policy:policy.exclusions.fingerprint,bytes:items.reduce(0){$0+$1.bytes},items:items,complete:complete,entries:entries,skipped:skipped)
    }
}
public struct DuplicateFile:Identifiable {
    public var id:String{url.path}
    public let url:URL,bytes:Int64
    let stamp:AnalysisStamp
}
public struct DuplicateGroup:Identifiable {
    public let id:String,files:[DuplicateFile]
    public var reclaimable:Int64{Int64(max(0,files.count-1))*(files.first?.bytes ?? 0)}
}
public struct DuplicateScan {
    public var groups:[DuplicateGroup]=[],notices:[String]=[]
    public var hashedBytes:Int64=0
    let root:URL,stamp:FileStamp
}
public final class DuplicateFinder {
    private let policy:ReviewManager
    private let mover:(URL)throws->Void
    private let busy:(URL)->Bool
    public init(home:URL=FileManager.default.homeDirectoryForCurrentUser,excluded:[URL]=[],mover:@escaping(URL)throws->Void={try FileManager.default.trashItem(at:$0,resultingItemURL:nil)},busy:@escaping(URL)->Bool={Command.run("/usr/sbin/lsof",["-n","-P","--",$0.path],timeout:3).status != 1}){
        policy=ReviewManager(home:home,excluded:excluded);self.mover=mover;self.busy=busy
    }
    private func digest(_ file:DuplicateFile,cancellation:Cancellation,guardrail:ScanGuard)throws->String {
        guard policy.permitsDuplicate(file.url),AnalysisStamp(file.url)==file.stamp else{throw ReviewError.changed}
        let fd=open(file.url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);guard fd>=0 else{throw ReviewError.changed};defer{close(fd)}
        var s=stat();guard fstat(fd,&s)==0,AnalysisStamp(s)==file.stamp else{throw ReviewError.changed}
        var hash=SHA256(),buffer=[UInt8](repeating:0,count:256*1024),total:Int64=0
        while true{
            guard !cancellation.isCancelled,guardrail.check() else{throw ReviewError.limit}
            let n=read(fd,&buffer,buffer.count);guard n>=0 else{throw ReviewError.changed};if n==0{break}
            total+=Int64(n);guard total<=file.bytes else{throw ReviewError.changed};hash.update(data:Data(buffer.prefix(n)))
        }
        guard total==file.bytes,fstat(fd,&s)==0,AnalysisStamp(s)==file.stamp,AnalysisStamp(file.url)==file.stamp else{throw ReviewError.changed}
        return hash.finalize().map{String(format:"%02x",$0)}.joined()
    }
    public func scan(_ root:URL,cancellation:Cancellation=Cancellation(),byteBudget:Int64=512*1024*1024,seconds:Double=25)throws->DuplicateScan {
        guard policy.acceptsFileRoot(root),let stamp=FileStamp.read(root),LocalFiles.local(root) else{throw ReviewError.unsafe}
        var result=DuplicateScan(root:root,stamp:stamp),stack=[root],bySize:[Int64:[DuplicateFile]]=[:],seen=Set<String>()
        let guardrail=ScanGuard(path:root.path,maxEntries:30_000,maxSeconds:seconds)
        while let directory=stack.popLast(){
            guard !cancellation.isCancelled,guardrail.check(entry:true) else{result.notices.append(L("Tarama sınırına ulaşıldı; sonuçlar eksik olabilir."));break}
            guard let children=LocalFiles.children(directory,cancellation:cancellation) else{continue}
            for url in children {
                if !guardrail.check(entry:true){break}
                guard !url.lastPathComponent.hasPrefix("."),!policy.exclusions.contains(url),LocalFiles.local(url),let s=AnalysisStamp(url),
                      url.path==url.resolvingSymlinksInPath().path else{continue}
                if s.directory {
                    guard (try? url.resourceValues(forKeys:[.isPackageKey]).isPackage) != true,policy.acceptsFileRoot(url),url.pathComponents.count-root.pathComponents.count<48 else{continue}
                    stack.append(url)
                }else if s.regular,s.links==1,s.size>=1024,s.size<=256*1024*1024,policy.permitsDuplicate(url),seen.insert(s.identity).inserted {
                    bySize[s.size,default:[]].append(DuplicateFile(url:url,bytes:s.size,stamp:s))
                }
            }
        }
        groups: for files in bySize.values.filter({$0.count>1}).sorted(by:{$0[0].bytes<$1[0].bytes}) {
            guard !cancellation.isCancelled,guardrail.check() else{result.notices.append(L("Tarama sınırına ulaşıldı; sonuçlar eksik olabilir."));break}
            var hashes:[String:[DuplicateFile]]=[:]
            for file in files {
                if result.hashedBytes+file.bytes>byteBudget{result.notices.append(L("İçerik karşılaştırma sınırına ulaşıldı; daha dar bir klasör seç."));break groups}
                result.hashedBytes+=file.bytes
                if let hash=try? digest(file,cancellation:cancellation,guardrail:guardrail){hashes[hash,default:[]].append(file)}
            }
            result.groups += hashes.filter{$0.value.count>1}.map{DuplicateGroup(id:$0.key,files:$0.value.sorted{$0.url.path<$1.url.path})}
        }
        result.groups=Array(result.groups.sorted{$0.reclaimable>$1.reclaimable}.prefix(1000));return result
    }
    public func moveSelected(_ scan:DuplicateScan,selected:Set<String>,cancellation:Cancellation=Cancellation())->ReviewResult {
        var result=ReviewResult();let guardrail=ScanGuard(path:scan.root.path,maxEntries:30_000,maxSeconds:30)
        guard FileStamp.read(scan.root)==scan.stamp,policy.acceptsFileRoot(scan.root) else{result.errors=[ReviewError.changed.localizedDescription];return result}
        for group in scan.groups {
            let chosen=group.files.filter{selected.contains($0.id)};if chosen.isEmpty{continue}
            do{
                guard chosen.count<group.files.count,let keeper=group.files.first(where:{!selected.contains($0.id)}),
                      try digest(keeper,cancellation:cancellation,guardrail:guardrail)==group.id else{throw ReviewError.unsafe}
                for file in chosen {
                    guard !busy(file.url),!policy.exclusions.blocksTree(file.url),FileStamp.read(scan.root)==scan.stamp,
                          try digest(file,cancellation:cancellation,guardrail:guardrail)==group.id,
                          try digest(keeper,cancellation:cancellation,guardrail:guardrail)==group.id,
                          AnalysisStamp(file.url)==file.stamp,AnalysisStamp(keeper.url)==keeper.stamp else{throw ReviewError.changed}
                    try mover(file.url);result.moved.append(file.url.lastPathComponent)
                }
            }catch{result.errors.append(error.localizedDescription)}
        }
        return result
    }
}
