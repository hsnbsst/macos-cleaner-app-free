import Foundation
import SwiftUI
import NetworkCore
import YerAcCore

private enum NetworkGeoError:LocalizedError {case insecure,status(Int),tooLarge,encoding
    var errorDescription:String?{switch self{case .insecure:return L("Yalnız https bağlantıları kullanılabilir.");case .status(let code):return L("Sunucu yanıtı: HTTP %ld",code);case .tooLarge:return L("Dosya çok büyük.");case .encoding:return L("Konum verisi okunamadı.")}}}
private let networkGeoCalendar:Calendar={var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"UTC") ?? .current;return calendar}()
private func networkGeoURL(_ date:Date)->URL {
    let parts=networkGeoCalendar.dateComponents([.year,.month],from:date)
    return URL(string:String(format:"https://download.db-ip.com/free/dbip-country-lite-%04ld-%02ld.csv.gz",parts.year ?? 0,parts.month ?? 0))!
}
private func networkGeoStore(_ database:NetworkGeoDatabase,at url:URL) throws {
    let encoder=PropertyListEncoder();encoder.outputFormat = .binary
    let data=try encoder.encode(database)
    try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    try data.write(to:url,options:.atomic)
    try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
}

/// Connection counts for one country code ("?" when the IP has no known country).
struct NetworkCountrySummary:Identifiable {
    var id:String{code}
    let code:String
    var connections=0,blocked=0,inbound:UInt64=0,outbound:UInt64=0
    var appIDs:Set<String>=[]
    static func aggregate(_ events:[NetworkEvent],country:(NetworkEvent)->String?)->[NetworkCountrySummary] {
        var groups:[String:NetworkCountrySummary]=[:]
        for event in events {
            let code=country(event) ?? "?"
            var group=groups[code] ?? NetworkCountrySummary(code:code)
            group.connections+=1;if event.action == .block{group.blocked+=1}
            group.appIDs.insert(event.app.id)
            group.inbound=NetworkAppSummary.add(group.inbound,event.inbound);group.outbound=NetworkAppSummary.add(group.outbound,event.outbound)
            groups[code]=group
        }
        return groups.values.sorted{a,b in a.connections==b.connections ? a.code<b.code:a.connections>b.connections}
    }
}

/// Offline IP-to-country table from the DB-IP lite dataset (CC BY 4.0). Downloads happen only on request or when auto-update is on.
@MainActor final class NetworkGeoController:ObservableObject {
    @Published private(set) var database:NetworkGeoDatabase?
    @Published var busy=false
    @Published var notice:String?
    @Published var autoUpdate:Bool{didSet{UserDefaults.standard.set(autoUpdate,forKey:"networkGeoAutoUpdate");updateIfStale()}}
    private var fileURL:URL{FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Yer Aç",isDirectory:true).appendingPathComponent("geo",isDirectory:true).appendingPathComponent("country.plist")}
    init(){
        autoUpdate=UserDefaults.standard.object(forKey:"networkGeoAutoUpdate") as? Bool ?? false
        let url=fileURL
        Task{
            let loaded=await Task.detached(priority:.utility){ () -> NetworkGeoDatabase? in
                guard let size=(try? FileManager.default.attributesOfItem(atPath:url.path))?[.size] as? Int,size<=60_000_000,let data=try? Data(contentsOf:url) else{return nil}
                return try? PropertyListDecoder().decode(NetworkGeoDatabase.self,from:data)
            }.value
            if let loaded{database=loaded}
            updateIfStale()
        }
        _=Timer.scheduledTimer(withTimeInterval:6*3600,repeats:true){[weak self] _ in Task{@MainActor in self?.updateIfStale()}}
    }
    /// Downloads the current month's dataset (or last month's when this month is not published yet).
    func download() async {
        guard !busy else{return}
        busy=true;notice=nil;defer{busy=false}
        do{
            let archive=try await fetchArchive()
            let built=Date()
            let loaded=try await Task.detached(priority:.utility){ () throws -> NetworkGeoDatabase in
                let raw=try NetworkGeoDatabase.gunzip(archive)
                guard let text=String(data:raw,encoding:.utf8) else{throw NetworkGeoError.encoding}
                return NetworkGeoDatabase.parseCSV(text,built:built)
            }.value
            guard loaded.count>=1000 else{notice=L("Konum verisi okunamadı.");return}
            let url=fileURL
            try await Task.detached(priority:.utility){ try networkGeoStore(loaded,at:url) }.value
            database=loaded
        }catch{notice=L("İndirilemedi: %@",error.localizedDescription)}
    }
    private func fetchArchive() async throws->Data {
        let months=[Date(),networkGeoCalendar.date(byAdding:.month,value:-1,to:Date()) ?? Date()]
        for (index,month) in months.enumerated() {
            var request=URLRequest(url:networkGeoURL(month));request.timeoutInterval=60
            let (data,response)=try await URLSession.shared.data(for:request)
            guard response.url?.scheme?.lowercased()=="https" else{throw NetworkGeoError.insecure}
            let code=(response as? HTTPURLResponse)?.statusCode ?? 0
            if code==404 && index==0 {continue}
            guard code==200 else{throw NetworkGeoError.status(code)}
            guard data.count<=40_000_000 else{throw NetworkGeoError.tooLarge}
            return data
        }
        throw NetworkGeoError.status(404)
    }
    func delete(){
        try? FileManager.default.removeItem(at:fileURL)
        database=nil;notice=nil
    }
    func country(_ event:NetworkEvent)->String? {database?.country(for:event.ip ?? event.host)}
    func countryName(_ code:String)->String {AppLanguage.current.locale.localizedString(forRegionCode:code) ?? code}
    private func updateIfStale(){
        guard autoUpdate,!busy else{return}
        if let built=database?.built,Date().timeIntervalSince(built)<35*86400 {return}
        Task{await download()}
    }
}
