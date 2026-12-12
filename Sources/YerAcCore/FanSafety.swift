import Foundation

public enum FanControlMode:String,Codable,CaseIterable {
    case system,manual,maximum,autoMaximum
    public var title:String {
        switch self {
        case .system:return L("Sistem")
        case .manual:return L("Manuel")
        case .maximum:return L("Maksimum")
        case .autoMaximum:return L("Otomatik Maksimum")
        }
    }
}
public struct FanTarget:Codable,Equatable {
    public var id:Int
    public var rpm:Double
    public init(id:Int,rpm:Double){self.id=id;self.rpm=rpm}
}
public struct FanControlState:Codable {
    public var mode:FanControlMode = .system
    public var forcingMaximum=false
    public var resetPending=false
    public var error:String?
    // Optional fields preserve decoding of the 1.5 helper during an app upgrade.
    public var targets:[FanTarget]?
    public var thermalBoost:Bool?
    public var protocolVersion:Int?=2
    public init(){}
}
public protocol SafeFanHardware:AnyObject {
    var controlSupported:Bool {get}
    var thermallyLimited:Bool {get}
    func cpuTemperature()->Double?
    func maximum() throws
    func validateTargets(_ targets:[FanTarget]) throws
    func manual(_ targets:[FanTarget]) throws
    func restore() throws
}
public extension SafeFanHardware { var thermallyLimited:Bool {false} }

/// Its owner serializes access. All requested speeds are validated again in the root helper.
public final class IntelFanHardware:SafeFanHardware {
    private let smc:SMCTransport
    private var owned=Set<Int>()
    private let persist:(Set<Int>)throws->Void
    public init(transport:SMCTransport,recovering:Set<Int>=[],persist:@escaping(Set<Int>)throws->Void={_ in}) {
        smc=transport;owned=recovering;self.persist=persist
    }
    private func number(_ key:String)->Double? {smc.read(key)?.number}
    private func count()->Int? {
        guard let n=number("FNum"),n.isFinite,(1...6).contains(n),n.rounded()==n else{return nil}
        return Int(n)
    }
    private func limits(_ id:Int)->ClosedRange<Double>? {
        guard let low=number("F\(id)Mn"),let high=number("F\(id)Mx"),low.isFinite,high.isFinite,
              low>=0,high>low,high<=16383 else{return nil}
        // A zero factory minimum is not permission to stop a fan in manual mode.
        return max(1,low)...high
    }
    public var controlSupported:Bool {
        #if arch(arm64)
        return false
        #else
        guard let n=count() else{return false}
        if let global=smc.read("FS! "),global.type != "ui16" {return false}
        if smc.read("FS! ")==nil && !(0..<n).allSatisfy({smc.read("F\($0)Md")?.type=="ui8 "}) {return false}
        return (0..<n).allSatisfy {i in
            guard let range=limits(i),smc.read("F\(i)Tg")?.replacing(range.upperBound) != nil else{return false}
            if let mode=smc.read("F\(i)Md") {return mode.type=="ui8 " && [0,1,3].contains(mode.number ?? -1)}
            return true
        }
        #endif
    }
    public func cpuTemperature()->Double? {
        HardwareMonitor.catalog.filter{$0.group == .cpu}.flatMap(\.keys)
            .compactMap{HardwareMonitor.validTemperature(number($0))}.filter{$0>0}.max()
    }
    public var thermallyLimited:Bool {
        let state=ProcessInfo.processInfo.thermalState
        let gpu=HardwareMonitor.catalog.filter{$0.group == .gpu}.flatMap(\.keys)
            .compactMap{HardwareMonitor.validTemperature(number($0))}.max() ?? 0
        return state == .serious || state == .critical || gpu>=90
    }
    private func write(_ key:String,_ value:Double)throws {
        guard let before=smc.read(key),let replacement=before.replacing(value) else{throw HardwareError.unsupported}
        if before != replacement {try smc.write(key,value:replacement)}
        // Firmware can acknowledge before the next read reflects the target. Never compare actual RPM here:
        // the physical fan needs time to accelerate, but its target/mode must be confirmed.
        for attempt in 0..<21 {
            if let actual=number(key),abs(actual-value)<0.6 || (key.hasSuffix("Md") && value==0 && actual==3){return}
            if attempt<20{Thread.sleep(forTimeInterval:0.05)}
        }
        throw HardwareError.readback(key)
    }
    private func flags()throws->UInt16 {
        guard let v=smc.read("FS! "),v.type=="ui16",let n=v.number,n.isFinite,(0...65535).contains(n) else{throw HardwareError.unsupported}
        return UInt16(n)
    }
    public func validateTargets(_ targets:[FanTarget])throws {
        guard controlSupported,let n=count(),targets.count==n,
              Set(targets.map(\.id))==Set(0..<n) else{throw HardwareError.invalidTarget}
        let current=smc.read("FS! ")==nil ? UInt16(0):try flags()
        for target in targets {
            guard target.rpm.isFinite,let range=limits(target.id),range.contains(target.rpm) else{throw HardwareError.invalidTarget}
            if !owned.contains(target.id) {
                guard current & (UInt16(1)<<target.id)==0,number("F\(target.id)Md") != 1 else{throw HardwareError.conflict}
                // Before forcing, the current OS target must already be within factory limits.
                guard let prior=number("F\(target.id)Tg"),range.contains(prior) else{throw HardwareError.unsupported}
            }
        }
    }
    private func apply(_ targets:[FanTarget])throws {
        try validateTargets(targets)
        do {
            for target in targets.sorted(by:{$0.id<$1.id}) {
                let i=target.id
                owned.insert(i);try persist(owned) // Recovery ownership must exist before any hardware mutation.
                // Intel/T2 firmware owns Tg in automatic mode. Force the mode first, then set Tg.
                // The validated previous target remains safe during this short transition.
                if smc.read("F\(i)Md") != nil {try write("F\(i)Md",1)}
                if smc.read("FS! ") != nil {try write("FS! ",Double(try flags() | (UInt16(1)<<i)))}
                try write("F\(i)Tg",target.rpm)
            }
        }catch{
            let original=error
            do{try restore()}catch{throw HardwareError.recovery(original.localizedDescription,error.localizedDescription)}
            throw original
        }
    }
    public func maximum()throws {
        guard let n=count() else{throw HardwareError.unsupported}
        let targets=try (0..<n).map {id->FanTarget in
            guard let range=limits(id) else{throw HardwareError.unsupported}
            return FanTarget(id:id,rpm:range.upperBound)
        }
        try apply(targets)
    }
    public func manual(_ targets:[FanTarget])throws {try apply(targets)}
    public func restore()throws {
        guard !owned.isEmpty else{return}
        var failures:[String]=[]
        let global=smc.read("FS! ")
        for i in owned {
            if smc.read("F\(i)Md")==nil && global==nil {failures.append("F\(i)Md / FS! ")}
            if smc.read("F\(i)Md") != nil {do{try write("F\(i)Md",0)}catch{failures.append(error.localizedDescription)}}
        }
        do {
            let mask=owned.reduce(UInt16(0)){$0 | UInt16(1)<<$1}
            if smc.read("FS! ") != nil {try write("FS! ",Double(try flags() & ~mask))}
            for i in owned {
                if let mode=number("F\(i)Md"),![0,3].contains(mode){failures.append("F\(i)Md / FS! ")}
            }
        }catch{failures.append(error.localizedDescription)}
        guard failures.isEmpty else{throw HardwareError.recovery(HardwareError.reset.localizedDescription,failures.joined(separator:"; "))}
        try persist([]);owned.removeAll()
    }
}

/// No saved overrides. CPU/GPU/OS thermal guards can supersede manual targets.
public final class FanSafetyEngine {
    private let hardware:SafeFanHardware
    private let clock:()->Double
    private var heartbeatAt:Double=0
    private var lastTick:Double?
    private var coolSince:Double?
    public private(set) var state=FanControlState()
    public init(hardware:SafeFanHardware,clock:@escaping()->Double={ProcessInfo.processInfo.systemUptime}){self.hardware=hardware;self.clock=clock}
    public func heartbeat(){if state.mode != .system{heartbeatAt=clock()}}
    public func setMode(_ mode:FanControlMode)throws {
        guard mode != .manual else{throw HardwareError.invalidTarget}
        guard mode != .system else{try reset();return}
        guard hardware.controlSupported else{throw HardwareError.unsupported}
        if mode == .autoMaximum,hardware.cpuTemperature()==nil{throw HardwareError.unsupported}
        state.error=nil;state.mode=mode;state.targets=nil;state.thermalBoost=nil
        heartbeatAt=clock();lastTick=clock();coolSince=nil
        do{try apply()}catch{let original=error;fail(original);throw original}
    }
    public func setManual(_ targets:[FanTarget])throws {
        guard hardware.controlSupported,let t=hardware.cpuTemperature(),t.isFinite,(0...150).contains(t) else{throw HardwareError.unsupported}
        let boost=t>=90 || hardware.thermallyLimited
        do{
            try hardware.validateTargets(targets)
            if boost{try hardware.maximum()}else{try hardware.manual(targets)}
        }catch{let original=error;fail(original);throw original}
        state.mode = .manual;state.targets=targets;state.error=nil;state.forcingMaximum=boost;state.thermalBoost=boost
        heartbeatAt=clock();lastTick=clock();coolSince=nil
        do{try apply()}catch{let original=error;fail(original);throw original}
    }
    private func apply()throws {
        if state.mode == .maximum {
            if !state.forcingMaximum{try hardware.maximum();state.forcingMaximum=true};return
        }
        if state.mode == .manual {
            guard let t=hardware.cpuTemperature(),t.isFinite,(0...150).contains(t) else{throw HardwareError.sensorLost}
            if t>=90 || hardware.thermallyLimited {
                if !state.forcingMaximum{try hardware.maximum();state.forcingMaximum=true;state.thermalBoost=true}
            }else if t<=80,state.forcingMaximum {
                try hardware.manual(state.targets ?? []);state.forcingMaximum=false;state.thermalBoost=false
            }
            return
        }
        guard state.mode == .autoMaximum else{return}
        guard let temperature=hardware.cpuTemperature(),temperature.isFinite,(0...150).contains(temperature) else{throw HardwareError.sensorLost}
        if temperature>=80 {
            coolSince=nil
            if !state.forcingMaximum{try hardware.maximum();state.forcingMaximum=true}
        }else if temperature<=70,state.forcingMaximum {
            if coolSince==nil{coolSince=clock()}
            if clock()-(coolSince ?? clock())>=30{try hardware.restore();state.forcingMaximum=false;coolSince=nil}
        }else{coolSince=nil}
    }
    private func fail(_ error:Error) {
        let original=error.localizedDescription
        do{try reset();state.error=original}catch{state.error=original+"\n"+error.localizedDescription}
    }
    public func tick() {
        let now=clock();defer{lastTick=now}
        if state.resetPending{try? reset();return}
        guard state.mode != .system else{return}
        if now-heartbeatAt>10 || lastTick.map({now-$0>8})==true{try? reset();return}
        do{try apply()}catch{fail(error)}
    }
    public func reset()throws {
        do{try hardware.restore();state=FanControlState();coolSince=nil}
        catch{state.mode = .system;state.resetPending=true;state.error=error.localizedDescription;throw error}
    }
}
