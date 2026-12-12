import Foundation
import CSMC
import Metal

public struct SMCValue: Equatable {
    public let type: String
    public let bytes: [UInt8]
    public init(type: String, bytes: [UInt8]) { self.type=type; self.bytes=bytes }
    public var number: Double? {
        if type=="ui8 ", bytes.count==1 { return Double(bytes[0]) }
        if ["ui16","fpe2"].contains(type),bytes.count==2 {
            let n=Double(UInt16(bytes[0])<<8|UInt16(bytes[1])); return type=="fpe2" ? n/4 : n
        }
        if type=="ui32",bytes.count==4 { return Double(bytes.reduce(UInt32(0)) { ($0<<8)|UInt32($1) }) }
        if type.hasPrefix("sp"),type.count==4,bytes.count==2,let bits=Int(String(type.suffix(1)),radix:16) {
            return Double(Int16(bitPattern:UInt16(bytes[0])<<8|UInt16(bytes[1])))/pow(2,Double(bits))
        }
        if type=="flt ",bytes.count==4 {
            let bits=bytes.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << UInt32($1.offset*8) }
            let n=Double(Float(bitPattern:bits));return n.isFinite ? n:nil
        }
        return nil
    }
    public func replacing(_ number: Double) -> SMCValue? {
        guard number.isFinite,number>=0 else { return nil }
        if type=="ui8 ",bytes.count==1,number<=255 { return SMCValue(type:type,bytes:[UInt8(number)]) }
        if ["ui16","fpe2"].contains(type),bytes.count==2 {
            let n=number*(type=="fpe2" ? 4:1);guard n<=65535 else { return nil };let v=UInt16(n.rounded())
            return SMCValue(type:type,bytes:[UInt8(v>>8),UInt8(v&255)])
        }
        if type=="flt ",bytes.count==4,number<=20000 {
            let v=Float(number).bitPattern;return SMCValue(type:type,bytes:(0..<4).map{UInt8((v>>UInt32($0*8))&255)})
        }
        return nil
    }
}
public protocol SMCTransport: AnyObject {
    func read(_ key: String) -> SMCValue?
    func write(_ key: String, value: SMCValue) throws
    func temperatureKeys() -> [String]
}
public enum HardwareError: LocalizedError {
    case unsupported, conflict, verification, reset, invalidTarget, sensorLost
    case readback(String), write(String,Int32), recovery(String,String)
    public var errorDescription: String? {
        switch self {
        case .recovery(let command,let reset):return command+"\n"+L("Geri dönüş ayrıntısı: %@",reset)
        case .invalidTarget:return L("Geçersiz fan hedefi. Her fan için fabrika alt/üst sınırları içinde RPM seç.")
        case .sensorLost:return L("CPU sıcaklığı okunamadı; manuel kontrol kapatılıp sistem yönetimine dönüldü.")
        case .readback(let key):return L("%@ hedefi/modu doğrulanamadı; sistem moduna dönüş denendi.",key)
        case .write(let key,let code):return L("%@ yazma isteği reddedildi (kod %@); sistem moduna dönüş denendi.",key,String(format:"0x%08X",UInt32(bitPattern:code)))
        case .unsupported:return L("Bu Mac’te güvenli fan kontrolü desteklenmiyor.")
        case .conflict:return L("Fanlar başka bir uygulama tarafından yönetiliyor. Önce o uygulamadan sistem moduna dön.")
        case .verification:return L("Fan komutu doğrulanamadı; sistem moduna dönüş denendi.")
        case .reset:return L("Sistem moduna dönüş doğrulanamadı. Yardımcı yeniden deniyor; diğer fan araçlarını kontrol et.")
        }
    }
}
public final class SMCClient: SMCTransport {
    private var connection: UInt32=0
    private let lock=NSLock()
    public init() { connection=yac_smc_open() }
    deinit { yac_smc_close(connection) }
    public func read(_ key: String) -> SMCValue? {
        guard key.utf8.count==4 else { return nil };lock.lock();defer{lock.unlock()}
        if connection==0 {connection=yac_smc_open()}
        var v=YACSMCValue()
        guard yac_smc_read(connection,key,&v)==0, v.size>0,v.size<=32 else { return nil }
        let type=String(bytes:(0..<4).map{UInt8((v.type>>UInt32(24-$0*8))&255)},encoding:.ascii) ?? ""
        let bytes=withUnsafeBytes(of:&v.bytes){Array($0.prefix(Int(v.size)))}
        return SMCValue(type:type,bytes:bytes)
    }
    public func write(_ key: String,value: SMCValue) throws {
        guard key.utf8.count==4,value.bytes.count<=32,!value.bytes.isEmpty else { throw HardwareError.unsupported }
        lock.lock();defer{lock.unlock()};var v=YACSMCValue();v.size=UInt32(value.bytes.count)
        withUnsafeMutableBytes(of:&v.bytes){ $0.copyBytes(from:value.bytes) }
        let result=yac_smc_write(connection,key,&v)
        guard result==0 else { throw HardwareError.write(key,result) }
    }
    public func temperatureKeys() -> [String] {
        guard let count=read("#KEY")?.number,count.isFinite,count>0,count<=4096 else { return [] }
        let deadline=ProcessInfo.processInfo.systemUptime+1;var keys:[String]=[]
        lock.lock();defer{lock.unlock()}
        for i in 0..<Int(count) {
            if ProcessInfo.processInfo.systemUptime>deadline { break }
            var chars=[CChar](repeating:0,count:5)
            if yac_smc_key(connection,UInt32(i),&chars)==0 {
                let key=String(cString:chars);if key.hasPrefix("T"),key.utf8.count==4 {keys.append(key)}
            }
        }
        return Array(Set(keys)).sorted()
    }
}
public struct FanReading: Codable,Identifiable {
    public var id:Int
    public var name:String
    public var rpm:Double?
    public var minimum:Double?
    public var maximum:Double?
    public var manual:Bool?
    public var fraction:Double { guard let rpm,let maximum,maximum>0 else{return 0};return min(1,max(0,rpm/maximum)) }
}
public enum TemperatureGroup:String,Codable,CaseIterable {
    case cpu,gpu,battery,enclosure,airflow,memory,other
    public var title:String {
        switch self {
        case .cpu:return L("CPU sıcaklıkları")
        case .gpu:return L("GPU sıcaklıkları")
        case .battery:return L("Pil sıcaklıkları")
        case .enclosure:return L("Kasa sıcaklıkları")
        case .airflow:return L("Hava akışı ve soğutma")
        case .memory:return L("Bellek sıcaklıkları")
        case .other:return L("Ek sıcaklık sensörleri")
        }
    }
}
public struct TemperatureReading:Codable,Identifiable {
    public var id:String
    public var name:String
    public var group:TemperatureGroup
    public var celsius:Double?
}
public struct HardwareReading:Codable {
    public var fans:[FanReading]=[]
    public var temperatures:[TemperatureReading]=[]
    public var gpuNames:[String]=[]
    public var controlSupported=false
    public var available=false
    public var sampledAt=Date()
    public init(){}
    public var cpuPeak:Double? { temperatures.filter{$0.group == .cpu}.compactMap(\.celsius).filter{$0>0}.max() }
}
public struct TemperatureDefinition {
    public var id:String,name:String,group:TemperatureGroup,keys:[String]
    public init(_ id:String,_ name:String,_ group:TemperatureGroup,_ keys:[String]){self.id=id;self.name=name;self.group=group;self.keys=keys}
}
public final class HardwareMonitor: @unchecked Sendable {
    // All mutable discovery state is protected; sampling can move to the utility queue.
    private let sampleLock=NSLock()
    public let transport:SMCTransport
    private var extras:[String]?
    private let gpuNames:[String]
    public init(transport:SMCTransport=SMCClient(), gpuNames:[String]?=nil) {
        self.transport=transport;self.gpuNames=gpuNames ?? MTLCopyAllDevices().map(\.name)
    }
    public static var catalog:[TemperatureDefinition] {
        var result:[TemperatureDefinition]=[]
        #if arch(x86_64)
        for i in 1...8 { result.append(.init("core\(i)",L("CPU çekirdek sensörü %ld",i),.cpu,["TC\(i)C","TC\(i)c"])) }
        #endif
        result += [
            .init("peci", "CPU PECI", .cpu,["TCXC","TC0E","TCAD"]),
            .init("cpu-proximity",L("CPU yakınlığı"),.cpu,["TC0P"]),
            .init("agent",L("CPU sistem aracısı"),.cpu,["TCSA"]),
            .init("igpu",L("Dahili GPU çekirdeği"),.gpu,["TCGC"]),
            .init("dgpu",L("Harici GPU"),.gpu,["TGDD","TG0D"]),
            .init("gpu-proximity",L("GPU yakınlığı"),.gpu,["TG0P"]),
            .init("battery",L("Pil"),.battery,["TB0T","TB1T"]),
            .init("battery-management",L("Pil yönetim birimi"),.battery,["TB2T"]),
            .init("battery-proximity",L("Pil yakınlığı"),.battery,["TB0P"]),
            .init("bottom",L("Alt kasa"),.enclosure,["Ts0P"]),
            .init("case",L("Kasa"),.enclosure,["Ts1P"]),
            .init("top",L("Üst kasa"),.enclosure,["Ts2P"]),
            .init("air-left",L("Sol hava akışı"),.airflow,["TaLP"]),
            .init("air-right",L("Sağ hava akışı"),.airflow,["TaRF"]),
            .init("ambient",L("Sanal ortam"),.airflow,["TA0V"]),
            .init("fin-left",L("Sol soğutucu yakınlığı"),.airflow,["Th0H"]),
            .init("fin-right",L("Sağ soğutucu yakınlığı"),.airflow,["Th1H"]),
            .init("pch",L("Platform denetleyicisi"),.airflow,["TPCD","TP0P"]),
            .init("memory",L("Bellek yakınlığı"),.memory,["TM0P","Tm0P","Tm0p"])
        ];return result
    }
    public func sample(summaryOnly:Bool=false) -> HardwareReading {
        sampleLock.lock();defer{sampleLock.unlock()}
        var r=HardwareReading();r.gpuNames=summaryOnly ? []:gpuNames
        if let n=transport.read("FNum")?.number,n.isFinite,(0...6).contains(n),n.rounded()==n {
            r.available=true
            for id in 0..<Int(n) {
                let valid:(String)->Double?={ key in self.transport.read(key)?.number.flatMap{(0...20000).contains($0) ? $0:nil} }
                let mode=transport.read("F\(id)Md")?.number
                let global=transport.read("FS! ")?.number.flatMap{ $0.isFinite && (0...65535).contains($0) ? Int($0):nil }
                let localMode:Bool?=mode.flatMap{[0,1,3].contains($0) ? $0==1:nil}
                let manual:Bool?=global.map{($0&(1<<id) != 0) || localMode==true} ?? localMode
                r.fans.append(FanReading(id:id,name:Int(n)==2 ? (id==0 ? L("Sol fan"):L("Sağ fan")):L("Fan %ld",id+1),rpm:valid("F\(id)Ac"),minimum:valid("F\(id)Mn"),maximum:valid("F\(id)Mx"),manual:manual))
            }
        }
        let catalog=Self.catalog.filter{!summaryOnly || $0.group == .cpu}
        var known=Set(catalog.flatMap(\.keys))
        for definition in catalog {
            let temperature=definition.keys.compactMap{ Self.validTemperature(transport.read($0)?.number) }.first
            r.temperatures.append(TemperatureReading(id:definition.id,name:definition.name,group:definition.group,celsius:temperature))
        }
        if !summaryOnly,extras==nil { extras=Array(transport.temperatureKeys().filter{!known.contains($0)}.prefix(160)) }
        for key in summaryOnly ? []:(extras ?? []) {
            guard known.insert(key).inserted,let celsius=Self.validTemperature(transport.read(key)?.number) else{continue}
            #if arch(arm64)
            let group:TemperatureGroup=key.hasPrefix("Tp") || key.hasPrefix("Te") ? .cpu : (key.hasPrefix("Tg") ? .gpu:.other)
            #else
            let group:TemperatureGroup=key.hasPrefix("TC") ? .cpu : (key.hasPrefix("TG") ? .gpu:.other)
            #endif
            r.temperatures.append(.init(id:key,name:L("Sensör %@",key),group:group,celsius:celsius))
        }
        r.available = r.available || r.temperatures.contains{$0.celsius != nil}
        #if arch(x86_64)
        if !summaryOnly {r.controlSupported = IntelFanHardware(transport:transport).controlSupported}
        #endif
        return r
    }
    public static func validTemperature(_ number:Double?) -> Double? {
        guard let number,number.isFinite,number != 0,(-20...150).contains(number) else{return nil};return number
    }
}
