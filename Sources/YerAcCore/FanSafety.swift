import Foundation

public enum FanControlMode:String,Codable,CaseIterable {
    case system,maximum,autoMaximum
    public var title:String { switch self {case .system:return L("Sistem");case .maximum:return L("Maksimum");case .autoMaximum:return L("Otomatik Maksimum")} }
}
public struct FanControlState:Codable {
    public var mode:FanControlMode = .system
    public var forcingMaximum=false
    public var resetPending=false
    public var error:String?
    public init(){}
}
public protocol SafeFanHardware:AnyObject {
    var controlSupported:Bool { get }
    func cpuTemperature() -> Double?
    func maximum() throws
    func restore() throws
}
/// Serialized by its owner. No user RPM input: only system control or the verified hardware maximum.
public final class IntelFanHardware:SafeFanHardware {
    private let smc:SMCTransport
    private var owned=Set<Int>()
    private let persist:(Set<Int>)throws->Void
    public init(transport:SMCTransport,recovering:Set<Int>=[],persist:@escaping(Set<Int>)throws->Void={_ in}){smc=transport;owned=recovering;self.persist=persist}
    private func number(_ key:String)->Double? {smc.read(key)?.number}
    private func count()->Int? {
        guard let n=number("FNum"),n.isFinite,(1...6).contains(n),n.rounded()==n else{return nil};return Int(n)
    }
    public var controlSupported:Bool {
        #if arch(arm64)
        return false
        #else
        guard let n=count() else{return false}
        if let global=smc.read("FS! "),global.type != "ui16" {return false}
        if smc.read("FS! ")==nil && !(0..<n).allSatisfy({smc.read("F\($0)Md")?.type=="ui8 "}) {return false}
        return (0..<n).allSatisfy{ i in
            guard let min=number("F\(i)Mn"),let max=number("F\(i)Mx"),min>=0,max>min,max<=16383,
                  smc.read("F\(i)Tg")?.replacing(max) != nil else{return false}
            if let mode=smc.read("F\(i)Md") {return mode.type=="ui8 " && [0,1,3].contains(mode.number ?? -1)}
            return true
        }
        #endif
    }
    public func cpuTemperature()->Double? {
        HardwareMonitor.catalog.filter{$0.group == .cpu}.flatMap(\.keys).compactMap{HardwareMonitor.validTemperature(number($0))}.filter{$0>0}.max()
    }
    private func write(_ key:String,_ value:Double)throws {
        guard let before=smc.read(key),let replacement=before.replacing(value) else{throw HardwareError.unsupported}
        if before==replacement{return}
        try smc.write(key,value:replacement)
        guard let actual=number(key),abs(actual-value)<0.5 else{throw HardwareError.verification}
    }
    private func flags()throws->UInt16 {
        guard let v=smc.read("FS! "),v.type=="ui16",let n=v.number,(0...65535).contains(n) else{throw HardwareError.unsupported};return UInt16(n)
    }
    public func maximum()throws {
        guard controlSupported,let n=count() else{throw HardwareError.unsupported}
        let current=smc.read("FS! ")==nil ? UInt16(0):try flags()
        for i in 0..<n where !owned.contains(i) {
            guard current & (UInt16(1)<<i)==0,number("F\(i)Md") != 1 else{throw HardwareError.conflict}
        }
        do {
            for i in 0..<n {
                guard let max=number("F\(i)Mx") else{throw HardwareError.unsupported}
                owned.insert(i) // Journal before any mutation: a restarted helper can restore ownership.
                try persist(owned)
                try write("F\(i)Tg",max) // Set safe target BEFORE entering forced mode.
                if smc.read("F\(i)Md") != nil {try write("F\(i)Md",1)}
                if smc.read("FS! ") != nil {try write("FS! ",Double(try flags() | (UInt16(1)<<i)))}
            }
        } catch {
            do{try restore()}catch{throw HardwareError.reset}
            throw error
        }
    }
    public func restore()throws {
        guard !owned.isEmpty else{return}
        var failed=false
        let global=smc.read("FS! ")
        for i in owned {
            // Never clear the recovery journal when all control readbacks are unavailable.
            if smc.read("F\(i)Md")==nil && global==nil {failed=true}
            if smc.read("F\(i)Md") != nil {do{try write("F\(i)Md",0)}catch{failed=true}}
        }
        do {
            let mask=owned.reduce(UInt16(0)){$0 | UInt16(1)<<$1}
            if smc.read("FS! ") != nil {try write("FS! ",Double(try flags() & ~mask))}
            for i in owned {
                if let mode=number("F\(i)Md"),![0,3].contains(mode){failed=true}
            }
        }catch{failed=true}
        guard !failed else{throw HardwareError.reset}
        try persist([])
        owned.removeAll()
    }
}
/// 10-second lease, no saved overrides, 80/70°C hysteresis with 30 seconds of cooling.
public final class FanSafetyEngine {
    private let hardware:SafeFanHardware
    private let clock:()->Double
    private var heartbeatAt:Double=0
    private var lastTick:Double?
    private var coolSince:Double?
    public private(set) var state=FanControlState()
    public init(hardware:SafeFanHardware,clock:@escaping()->Double={ProcessInfo.processInfo.systemUptime}){self.hardware=hardware;self.clock=clock}
    public func heartbeat(){if state.mode != .system {heartbeatAt=clock()}}
    public func setMode(_ mode:FanControlMode)throws {
        guard mode != .system else{try reset();return}
        guard hardware.controlSupported else{throw HardwareError.unsupported}
        if mode == .autoMaximum,hardware.cpuTemperature()==nil{throw HardwareError.unsupported}
        state.error=nil;state.mode=mode;heartbeatAt=clock();lastTick=clock();coolSince=nil
        do {try apply()}catch{state.error=error.localizedDescription;try? reset();throw error}
    }
    private func apply()throws {
        if state.mode == .maximum {
            if !state.forcingMaximum {try hardware.maximum();state.forcingMaximum=true};return
        }
        guard state.mode == .autoMaximum else{return}
        guard let temperature=hardware.cpuTemperature(),temperature.isFinite,(0...150).contains(temperature) else {
            try hardware.restore();state.forcingMaximum=false;coolSince=nil;return
        }
        if temperature>=80 {
            coolSince=nil
            if !state.forcingMaximum {try hardware.maximum();state.forcingMaximum=true}
        }else if temperature<=70,state.forcingMaximum {
            if coolSince==nil{coolSince=clock()}
            if clock()-(coolSince ?? clock())>=30{try hardware.restore();state.forcingMaximum=false;coolSince=nil}
        }else{coolSince=nil}
    }
    public func tick() {
        let now=clock();defer{lastTick=now}
        if state.resetPending {try? reset();return}
        guard state.mode != .system else{return}
        if now-heartbeatAt>10 || lastTick.map({now-$0>8})==true {try? reset();return}
        do{try apply()}catch{state.error=error.localizedDescription;try? reset()}
    }
    public func reset()throws {
        do {
            try hardware.restore();state=FanControlState();coolSince=nil
        }catch{
            state.mode = .system;state.resetPending=true;state.error=error.localizedDescription;throw error
        }
    }
}
