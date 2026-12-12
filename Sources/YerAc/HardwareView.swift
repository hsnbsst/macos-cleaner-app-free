import SwiftUI
import YerAcCore
import ServiceManagement

struct HardwareView:View {
    @ObservedObject var model:AppModel
    @ObservedObject var controller:FanController
    @State private var editingManual=false
    @State private var targetText:[Int:String]=[:]
    private var reading:HardwareReading {model.system.hardware ?? HardwareReading()}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            VStack(alignment:.leading,spacing:12){
                Label(L("Fanlar"),systemImage:"fanblades.fill").font(.headline)
                HStack(spacing:6){
                    ForEach(FanControlMode.allCases,id:\.rawValue){ mode in
                        Button{
                            if mode == .manual{editingManual=true;prepareTargets()}
                            else{editingManual=false;controller.select(mode)}
                        }label:{Text(mode.title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity).padding(.vertical,7)
                            .background(selected(mode) ? Color.accentColor.opacity(0.22):Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:7))}
                            .buttonStyle(.plain).disabled(!controller.ready || !reading.controlSupported || controller.working || model.busy)
                    }
                }
                if reading.fans.isEmpty {
                    Text(reading.available ? L("Bu Mac’te okunabilir fan bulunamadı; aygıt fansız olabilir."):L("Fan ve sensör verilerine erişilemiyor.")).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(reading.fans){fan in
                    VStack(alignment:.leading,spacing:5){
                        HStack{
                            VStack(alignment:.leading,spacing:2){
                                Text(fan.name).font(.callout.weight(.medium))
                                Text(fan.rpm.map{String(format:"%.0f RPM",$0)} ?? "N/A").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment:.trailing,spacing:2){
                                Text(fan.manual.map{$0 ? L("Manuel"):L("Sistem")} ?? "N/A").font(.caption2).foregroundStyle(.secondary)
                                if let min=fan.minimum,let max=fan.maximum{Text(String(format:"%.0f–%.0f RPM",min,max)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)}
                            }
                        }
                        ProgressView(value:fan.fraction).tint(fan.fraction>=0.9 ? .orange:.green)
                        if editingManual || controller.state.mode == .manual,let low=fan.minimum,let high=fan.maximum,high>max(1,low){
                            HStack{
                                Text(L("Hedef")).font(.caption).foregroundStyle(.secondary)
                                TextField("RPM",text:Binding(get:{targetText[fan.id] ?? String(format:"%.0f",draft(fan))},set:{targetText[fan.id]=String($0.filter{$0.isASCII && $0.isNumber}.prefix(5))}))
                                    .textFieldStyle(.roundedBorder).font(.caption.monospacedDigit()).frame(width:68)
                                    .accessibilityLabel(L("%@ hedef RPM",fan.name))
                                    .disabled(!controller.ready || controller.working || model.busy)
                                Text("RPM").font(.caption2).foregroundStyle(.secondary)
                                Spacer();Text(String(format:"%.0f–%.0f",max(1,low),high)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Slider(value:Binding(get:{draft(fan)},set:{targetText[fan.id]=String(format:"%.0f",$0)}),in:max(1,low)...high)
                                .tint(.blue).disabled(!controller.ready || controller.working || model.busy)
                        }
                    }
                }
                if editingManual || controller.state.mode == .manual {
                    Button(L("RPM’leri uygula")){
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        DispatchQueue.main.async{
                            guard validManualTargets else{return}
                            controller.setManual(reading.fans.map{FanTarget(id:$0.id,rpm:draft($0))})
                        }
                    }.disabled(!controller.ready || !reading.controlSupported || controller.working || model.busy || reading.fans.isEmpty || !validManualTargets)
                    Text(L("Her fanı kendi fabrika sınırlarında ayarla. Kaydırıcıyı değiştirmek tek başına komut göndermez; Uygula’ya bas. Hedefler açılışta yeniden uygulanmaz.")).font(.caption2).foregroundStyle(.secondary)
                }
                if controller.state.thermalBoost == true {
                    Label(L("Isı koruması: manuel hedef geçici olarak maksimuma yükseltildi."),systemImage:"thermometer.high").font(.caption).foregroundStyle(.orange)
                }
                if controller.state.resetPending {
                    Label(L("Sistem moduna dönüş doğrulanıyor…"),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                if controller.working {ProgressView().controlSize(.small)}
                if !reading.controlSupported {
                    Text(L("RPM ve sıcaklık izleme kullanılabilir. Fan kontrolü yalnız doğrulanmış Intel SMC aygıtlarında açılır; Apple Silicon kontrolü bu sürümde desteklenmez.")).font(.caption2).foregroundStyle(.secondary)
                }else{
                    helperControls
                    FanPresetControls(controller:controller,fans:reading.fans,busy:model.busy || controller.working,targets:{validManualTargets ? reading.fans.map{FanTarget(id:$0.id,rpm:draft($0))}:nil})
                    Text(L("Otomatik Maksimum: CPU 80 °C’ye ulaşınca maksimum; 70 °C ve altında 30 saniye sonra sistem. Sensör kaybında, uykuya geçişte veya uygulama bağlantısı kesilince sistem yönetimine döner. Mod açılışta otomatik uygulanmaz.")).font(.caption2).foregroundStyle(.secondary)
                    Text(L("Manuel modda CPU 90 °C’ye ulaşırsa, GPU 90 °C’ye ulaşırsa veya macOS ciddi ısınma bildirirse maksimum uygulanır. CPU 80 °C’ye düşünce ve diğer uyarılar bitince manuel hedefe dönülür. CPU sensörü kaybolursa sistem yönetimine dönülür." )).font(.caption2).foregroundStyle(.secondary)
                    Text(L("Maksimum mod daha fazla fan sesi ve güç tüketimi oluşturabilir.")).font(.caption2).foregroundStyle(.secondary)
                }
                if let error=controller.error{Text(error).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            }.hardwarePanel()
            if !reading.gpuNames.isEmpty {
                VStack(alignment:.leading,spacing:7){
                    Label(L("Grafik işlemcileri"),systemImage:"gpu").font(.headline)
                    ForEach(reading.gpuNames,id:\.self){Text($0).font(.caption)}
                }.hardwarePanel()
            }
            HStack{Label(L("Sıcaklıklar"),systemImage:"thermometer.medium").font(.headline);Spacer();Text("°C").font(.caption).foregroundStyle(.secondary)}
            ForEach(TemperatureGroup.allCases,id:\.rawValue){group in
                let sensors=reading.temperatures.filter{$0.group==group}
                if !sensors.isEmpty {
                    VStack(alignment:.leading,spacing:10){
                        Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(sensors){ sensor in
                            HStack{
                                Text(sensor.name).font(.caption).lineLimit(2)
                                Spacer()
                                Text(sensor.celsius.map{String(format:"%.1f °C",$0)} ?? "N/A").font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(sensor.celsius.map{ $0>=90 ? Color.red:($0>=80 ? .orange:.primary)} ?? .secondary)
                            }
                        }
                    }.hardwarePanel()
                }
            }
            Text(L("Sensörler ve etiketleri Mac modeline göre değişir. N/A erişilemeyen ölçümdür; çekirdek sensörleri fiziksel çekirdek sayımı veya arıza göstergesi değildir. İzle paneli açıkken 3 saniyede bir okunur.")).font(.caption2).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private var helperControls:some View {
        switch controller.status {
        case .enabled:
            if controller.needsHelperRefresh {
                Text(L("Önceki sürümün fan yardımcısı çalışıyor. Yeni manuel kontrol ve düzeltmeler için yardımcısını güncelle.")).font(.caption).foregroundStyle(.orange)
                Button(L("Fan yardımcısını güncelle")){controller.refreshHelper()}.disabled(controller.working || model.busy || !controller.canEnable)
            }
            HStack{
                Label(L("Fan kontrol yardımcısı etkin"),systemImage:"checkmark.shield").font(.caption2).foregroundStyle(.secondary)
                Spacer();Button(L("Devre dışı bırak")){controller.disable()}.font(.caption2).disabled(controller.working || model.busy)
            }
        case .requiresApproval:
            Text(L("Fan kontrolü için macOS yönetici onayı gerekiyor. Sistem Ayarları → Genel → Giriş Öğeleri ve Uzantılar bölümünden Yer Aç yardımcısını onayla.")).font(.caption).foregroundStyle(.secondary)
            Button(L("Yardımcı onay ayarlarını aç")){controller.openApproval()}
            Button(L("Durumu yenile")){controller.refresh()}.font(.caption)
        default:
            Button(L("Fan kontrolünü etkinleştir…")){controller.enable()}.disabled(!controller.canEnable || model.busy)
            Text(controller.canEnable ? L("İsteğe bağlı yardımcı macOS onayıyla çalışır. Yalnız sınırlandırılmış fan komutlarını kabul eder; sıcaklık okumak için gerekli değildir."):L("Fan kontrolü için imzalı uygulamayı Applications klasörüne kur. Okuma için yardımcı gerekmez.")).font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func draft(_ fan:FanReading)->Double {
        let low=max(1,fan.minimum ?? 1),high=max(low,fan.maximum ?? low)
        let value=targetText[fan.id].flatMap(Double.init) ?? controller.state.targets?.first{$0.id==fan.id}?.rpm ?? fan.rpm ?? low
        return min(high,max(low,value.rounded()))
    }
    private var validManualTargets:Bool {
        !reading.fans.isEmpty && reading.fans.allSatisfy{fan in
            guard let low=fan.minimum,let high=fan.maximum,let value=Double(targetText[fan.id] ?? String(format:"%.0f",draft(fan))),value.isFinite else{return false}
            return (max(1,low)...max(max(1,low),high)).contains(value)
        }
    }
    private func prepareTargets(){for fan in reading.fans{targetText[fan.id]=String(format:"%.0f",draft(fan))}}
    private func selected(_ mode:FanControlMode)->Bool {
        if editingManual{return mode == .manual}
        guard !controller.state.resetPending,controller.state.mode==mode else{return false}
        return mode != .system || !reading.fans.contains{$0.manual==true}
    }
}
private extension View {
    func hardwarePanel()->some View{frame(maxWidth:.infinity,alignment:.leading).padding(13).background(Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:12))}
}
