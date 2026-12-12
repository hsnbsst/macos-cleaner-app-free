import SwiftUI
import AppKit
import YerAcCore

private struct FanPreset:Codable,Identifiable {
    let id:UUID,name:String,targets:[FanTarget]
}
struct FanPresetControls:View {
    @ObservedObject var controller:FanController
    let fans:[FanReading],busy:Bool,targets:()->[FanTarget]?
    @State private var profiles:[FanPreset]=[]
    @State private var name=""
    var body:some View{VStack(alignment:.leading,spacing:7){
        Text(L("Fan profilleri")).font(.caption.bold())
        HStack{TextField(L("Profil adı"),text:$name).textFieldStyle(.roundedBorder).onChange(of:name){_,v in if v.count>40{name=String(v.prefix(40))}}
            Button(L("Kaydet")){guard let values=targets(),!name.trimmingCharacters(in:.whitespaces).isEmpty,profiles.count<20 else{return};profiles.append(FanPreset(id:UUID(),name:name.trimmingCharacters(in:.whitespaces),targets:values));name="";save()}.disabled(busy || profiles.count>=20 || targets()==nil || name.trimmingCharacters(in:.whitespaces).isEmpty)}
        ForEach(profiles){profile in
            HStack{Text(profile.name).lineLimit(1);Spacer();Button(L("Uygula")){guard valid(profile.targets) else{return};controller.setManual(profile.targets)}.disabled(busy || !controller.ready || !valid(profile.targets));Button{profiles.removeAll{$0.id==profile.id};save()}label:{Image(systemName:"trash")}.disabled(busy)}
        }.font(.caption)
        Text(L("Profiller bu Mac’te saklanır ve yalnız Uygula’ya basınca çalışır. Mevcut fanların fabrika sınırları yeniden doğrulanır; ısı koruması açık kalır.")).font(.caption2).foregroundStyle(.secondary)
    }.onAppear{if let data=UserDefaults.standard.data(forKey:"fanPresets"),data.count<=32_000,let saved=try? JSONDecoder().decode([FanPreset].self,from:data){profiles=Array(saved.prefix(20))}}}
    private func valid(_ values:[FanTarget])->Bool{!fans.isEmpty && values.count==fans.count && Set(values.map(\.id)).count==fans.count && fans.allSatisfy{fan in guard let v=values.first(where:{$0.id==fan.id}),let min=fan.minimum,let max=fan.maximum else{return false};return v.rpm.isFinite && v.rpm>=Swift.max(1,min) && v.rpm<=max}}
    private func save(){if let data=try? JSONEncoder().encode(profiles),data.count<=32_000{UserDefaults.standard.set(data,forKey:"fanPresets")}}
}
