import XCTest
@testable import YerAcCore

private final class FakeSMC:SMCTransport {
    var values:[String:SMCValue]=[:],writes:[String]=[],failKey:String?
    var requiresForcedTarget=false,automaticModeThree=false,delayReads=0,pendingReads=0,discoveryCalls=0
    func read(_ key:String)->SMCValue?{
        if key=="F0Md",pendingReads>0{pendingReads-=1;return SMCValue(type:"ui8 ",bytes:[0])}
        return values[key]
    }
    func write(_ key:String,value:SMCValue)throws {
        if failKey==key{failKey=nil;throw HardwareError.verification}
        if requiresForcedTarget,key.hasSuffix("Tg"),values[String(key.prefix(2))+"Md"]?.number != 1{throw HardwareError.verification}
        writes.append(key);values[key]=value
        if key=="F0Md",value.number==1{pendingReads=delayReads}
        if automaticModeThree,key.hasSuffix("Md"),value.number==0{values[key]=SMCValue(type:"ui8 ",bytes:[3])}
    }
    func temperatureKeys()->[String]{discoveryCalls+=1;return Array(values.keys).filter{$0.hasPrefix("T")}}
    func set(_ key:String,_ number:Double,type:String="ui8 "){
        let size=type=="flt " ? 4:(type=="fpe2" || type=="ui16" ? 2:1)
        values[key]=SMCValue(type:type,bytes:Array(repeating:0,count:size)).replacing(number)!
    }
    static func fans(_ count:Int=2,global:Bool=true)->FakeSMC {
        let s=FakeSMC();s.set("FNum",Double(count));if global{s.set("FS! ",0,type:"ui16")}
        for i in 0..<count {
            s.set("F\(i)Ac",2200,type:"fpe2");s.set("F\(i)Mn",2000,type:"fpe2")
            s.set("F\(i)Mx",6000,type:"fpe2");s.set("F\(i)Tg",2500,type:"fpe2");s.set("F\(i)Md",0)
        };return s
    }
}
private final class FakeFans:SafeFanHardware {
    var controlSupported=true,temperature:Double?=60,maximumCalls=0,restoreCalls=0,failRestore=false,thermallyLimited=false
    var manualCalls:[[FanTarget]]=[]
    func validateTargets(_ targets:[FanTarget])throws{guard !targets.isEmpty else{throw HardwareError.invalidTarget}}
    func manual(_ targets:[FanTarget])throws{try validateTargets(targets);manualCalls.append(targets)}
    func cpuTemperature()->Double?{temperature}
    func maximum()throws{maximumCalls+=1}
    func restore()throws{restoreCalls+=1;if failRestore{throw HardwareError.reset}}
}
final class HardwareTests:XCTestCase {
    func testSMCDecodesSignedFixedPointFloatAndRejectsMalformed() {
        XCTAssertEqual(SMCValue(type:"sp78",bytes:[0xff,0x80]).number,-0.5)
        XCTAssertEqual(SMCValue(type:"sp78",bytes:[80,128]).number,80.5)
        XCTAssertEqual(SMCValue(type:"fpe2",bytes:[0x5d,0xc0]).number,6000)
        let base=SMCValue(type:"flt ",bytes:[0,0,0,0])
        XCTAssertEqual(base.replacing(5999.5)?.number,5999.5)
        XCTAssertNil(SMCValue(type:"flt ",bytes:[0,0,192,127]).number)
        XCTAssertNil(SMCValue(type:"sp78",bytes:[1]).number)
        XCTAssertNil(base.replacing(-1));XCTAssertNil(base.replacing(.nan))
        XCTAssertNil(SMCValue(type:"fpe2",bytes:[0,0]).replacing(20000))
    }
    func testMissingTemperaturesRemainUnknownAndFanBarsStayBounded() {
        let s=FakeSMC.fans();s.values["TC1C"]=SMCValue(type:"sp78",bytes:[83,128])
        s.set("F0Ac",6100,type:"fpe2");s.set("F0Md",3)
        let r=HardwareMonitor(transport:s,gpuNames:["Fixture GPU"]).sample()
        XCTAssertEqual(r.fans[0].fraction,1);XCTAssertEqual(r.fans[0].manual,false)
        #if arch(x86_64)
        XCTAssertEqual(r.temperatures.first{$0.id=="core1"}?.celsius,83.5)
        #endif
        XCTAssertNil(r.temperatures.first{$0.id=="top"}?.celsius)
        XCTAssertEqual(r.gpuNames,["Fixture GPU"])
        for n in [Double.nan,Double.infinity,200,0] {XCTAssertNil(HardwareMonitor.validTemperature(n))}
    }
    func testMaximumIsJournaledAndForcedModePrecedesFirmwareOwnedTarget()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans();var journal:[Set<Int>]=[]
        let d=IntelFanHardware(transport:s,persist:{ ids in journal.append(ids);if s.writes.isEmpty{XCTAssertEqual(ids,[0])} })
        try d.maximum()
        XCTAssertEqual(Array(s.writes.prefix(3)),["F0Md","FS! ","F0Tg"])
        XCTAssertEqual(s.read("F0Tg")?.number,6000);XCTAssertEqual(s.read("F1Tg")?.number,6000)
        try d.restore()
        XCTAssertEqual(s.read("F0Md")?.number,0);XCTAssertEqual(s.read("FS! ")?.number,0)
        XCTAssertEqual(journal.last,[])
        XCTAssertEqual(s.read("F0Tg")?.number,6000) // Never program an unsafe low target.
        #endif
    }
    func testIntelPerFanModeWorksWithoutLegacyGlobalKey()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans(global:false),d=IntelFanHardware(transport:s)
        XCTAssertTrue(d.controlSupported);try d.maximum();try d.restore()
        XCTAssertFalse(s.writes.contains("FS! "));XCTAssertEqual(s.read("F1Md")?.number,0)
        #endif
    }
    func testExistingExternalControllerIsNeverOverridden()throws {
        let s=FakeSMC.fans();s.set("F0Md",1)
        XCTAssertThrowsError(try IntelFanHardware(transport:s).maximum());XCTAssertTrue(s.writes.isEmpty)
    }
    func testPartialFailureRollsBackAndJournalSupportsCrashRecovery()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans();s.failKey="F1Tg"
        XCTAssertThrowsError(try IntelFanHardware(transport:s).maximum())
        XCTAssertEqual(s.read("F0Md")?.number,0);XCTAssertEqual(s.read("FS! ")?.number,0)
        s.set("F0Md",1);s.set("FS! ",1,type:"ui16")
        try IntelFanHardware(transport:s,recovering:[0]).restore()
        XCTAssertEqual(s.read("F0Md")?.number,0);XCTAssertEqual(s.read("FS! ")?.number,0)
        #endif
    }
    func testMissingResetReadbacksKeepRecoveryOwnership()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans();var journal:Set<Int> = []
        let d=IntelFanHardware(transport:s,persist:{journal=$0})
        try d.maximum()
        let saved=s.values;s.values=[:]
        XCTAssertThrowsError(try d.restore());XCTAssertEqual(journal,[0,1])
        s.values=saved;try d.restore();XCTAssertEqual(journal,[])
        #endif
    }
    func testRestorePreservesUnownedGlobalFanBits()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans();s.set("F0Md",1);s.set("FS! ",5,type:"ui16")
        try IntelFanHardware(transport:s,recovering:[0]).restore()
        XCTAssertEqual(s.read("FS! ")?.number,4)
        #endif
    }
    func testMissingJournalDurabilityPreventsMutation() {
        let s=FakeSMC.fans()
        let d=IntelFanHardware(transport:s,persist:{_ in throw HardwareError.reset})
        XCTAssertThrowsError(try d.maximum());XCTAssertTrue(s.writes.isEmpty)
    }
    func testIntelFirmwareThatRejectsAutomaticTargetAcceptsModeFirst()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans(global:false);s.requiresForcedTarget=true;s.delayReads=8
        let d=IntelFanHardware(transport:s);try d.maximum()
        XCTAssertEqual(s.read("F0Tg")?.number,6000)
        s.automaticModeThree=true;try d.restore();XCTAssertEqual(s.read("F0Md")?.number,3)
        #endif
    }
    func testManualSpeedsValidatedIndividuallyAndInvalidPayloadsNeverWrite()throws {
        #if arch(x86_64)
        let s=FakeSMC.fans(global:false),d=IntelFanHardware(transport:s)
        let invalid:[[FanTarget]]=[[],[.init(id:0,rpm:3000)],[.init(id:0,rpm:3000),.init(id:0,rpm:3500)],
            [.init(id:0,rpm:1000),.init(id:1,rpm:3000)],[.init(id:0,rpm:3000),.init(id:1,rpm:6100)],
            [.init(id:0,rpm:.nan),.init(id:1,rpm:3000)],[.init(id:0,rpm:.infinity),.init(id:1,rpm:3000)]]
        for targets in invalid{XCTAssertThrowsError(try d.manual(targets));XCTAssertTrue(s.writes.isEmpty)}
        try d.manual([.init(id:0,rpm:3200),.init(id:1,rpm:3800)])
        XCTAssertEqual(s.read("F0Tg")?.number,3200);XCTAssertEqual(s.read("F1Tg")?.number,3800)
        try d.restore()
        #endif
    }
    func testSummaryDoesNotDiscoverAllSMCSensors() {
        let s=FakeSMC.fans();s.values["TCXC"]=SMCValue(type:"sp78",bytes:[65,0])
        let r=HardwareMonitor(transport:s,gpuNames:["GPU"]).sample(summaryOnly:true)
        XCTAssertEqual(s.discoveryCalls,0);XCTAssertEqual(r.cpuPeak,65);XCTAssertTrue(r.gpuNames.isEmpty)
        XCTAssertTrue(r.temperatures.allSatisfy{$0.group == .cpu})
    }
    func testLegacyHelperReplyDecodesAndSignalsRefresh()throws {
        let json=Data("{\"mode\":\"system\",\"forcingMaximum\":false,\"resetPending\":false}".utf8)
        let state=try JSONDecoder().decode(FanControlState.self,from:json)
        XCTAssertNil(state.protocolVersion);XCTAssertNil(state.targets)
        XCTAssertEqual(FanControlState().protocolVersion,2)
    }
    func testManualThermalProtectionRecoversAndLostSensorEndsOverride()throws {
        var now=0.0;let h=FakeFans(),e=FanSafetyEngine(hardware:h,clock:{now})
        let target=[FanTarget(id:0,rpm:3000)]
        try e.setManual(target);XCTAssertEqual(h.manualCalls,[target])
        h.temperature=92;now=2;e.heartbeat();e.tick()
        XCTAssertTrue(e.state.thermalBoost==true);XCTAssertEqual(h.maximumCalls,1)
        h.temperature=79;now=4;e.heartbeat();e.tick()
        XCTAssertFalse(e.state.thermalBoost==true);XCTAssertEqual(h.manualCalls,[target,target])
        h.temperature=nil;now=6;e.heartbeat();e.tick()
        XCTAssertEqual(e.state.mode,.system);XCTAssertNotNil(e.state.error)
    }
    func testHotManualStartNeverWritesLowTargetAndOSGuardAlsoBoosts()throws {
        let h=FakeFans(),e=FanSafetyEngine(hardware:h)
        h.temperature=95;try e.setManual([.init(id:0,rpm:2500)])
        XCTAssertTrue(h.manualCalls.isEmpty);XCTAssertEqual(h.maximumCalls,1)
        try e.reset();h.temperature=60;h.thermallyLimited=true
        try e.setManual([.init(id:0,rpm:2500)])
        XCTAssertTrue(h.manualCalls.isEmpty);XCTAssertEqual(h.maximumCalls,2)
    }
    func testManualLeaseExpiresAndBareManualModeIsRejected()throws {
        var now=0.0;let h=FakeFans(),e=FanSafetyEngine(hardware:h,clock:{now})
        XCTAssertThrowsError(try e.setMode(.manual))
        try e.setManual([.init(id:0,rpm:3000)]);now=11;e.tick()
        XCTAssertEqual(e.state.mode,.system);XCTAssertEqual(h.restoreCalls,1)
    }
    func testHeartbeatExpiryAndSleepGapReturnToSystem()throws {
        var now=0.0;let h=FakeFans(),e=FanSafetyEngine(hardware:h,clock:{now})
        try e.setMode(.maximum);now=11;e.tick()
        XCTAssertEqual(e.state.mode,.system);XCTAssertEqual(h.restoreCalls,1)
        try e.setMode(.maximum);now=20;e.heartbeat();e.tick()
        XCTAssertEqual(e.state.mode,.system);XCTAssertEqual(h.restoreCalls,2)
    }
    func testAutoMaximumUsesHysteresisAndNeverWritesArbitraryRPM()throws {
        var now=0.0;let h=FakeFans(),e=FanSafetyEngine(hardware:h,clock:{now})
        h.temperature=81;try e.setMode(.autoMaximum)
        XCTAssertEqual(h.maximumCalls,1)
        h.temperature=68
        for _ in 0..<17 {now+=2;e.heartbeat();e.tick()}
        XCTAssertFalse(e.state.forcingMaximum);XCTAssertEqual(e.state.mode,.autoMaximum)
        XCTAssertEqual(h.restoreCalls,1)
        h.temperature=85;now+=2;e.heartbeat();e.tick();XCTAssertEqual(h.maximumCalls,2)
    }
    func testLostTemperatureReleasesOverrideAndResetFailureIsRetried()throws {
        var now=0.0;let h=FakeFans(),e=FanSafetyEngine(hardware:h,clock:{now})
        h.temperature=nil;XCTAssertThrowsError(try e.setMode(.autoMaximum))
        h.temperature=90;try e.setMode(.autoMaximum);h.temperature=nil;now=2;e.heartbeat();e.tick()
        XCTAssertFalse(e.state.forcingMaximum)
        try e.setMode(.maximum);h.failRestore=true
        XCTAssertThrowsError(try e.reset());XCTAssertTrue(e.state.resetPending)
        h.failRestore=false;now+=2;e.tick();XCTAssertFalse(e.state.resetPending);XCTAssertEqual(e.state.mode,.system)
    }
}
