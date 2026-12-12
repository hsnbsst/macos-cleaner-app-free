import SwiftUI
import YerAcCore
import ServiceManagement

struct HardwareView:View {
    @ObservedObject var model:AppModel
    @ObservedObject var controller:FanController
    private var reading:HardwareReading {model.system.hardware ?? HardwareReading()}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            VStack(alignment:.leading,spacing:12){
                Label(L("Fanlar"),systemImage:"fanblades.fill").font(.headline)
                HStack(spacing:6){
                    ForEach(FanControlMode.allCases,id:\.rawValue){ mode in
                        Button{controller.select(mode)}label:{Text(mode.title).font(.caption.weight(.medium)).frame(maxWidth:.infinity).padding(.vertical,7)
                            .background(selected(mode) ? Color.accentColor.opacity(0.22):Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:7))}
                            .buttonStyle(.plain).disabled(controller.status != .enabled || !reading.controlSupported || controller.working || model.busy)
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
                        ProgressView(value:fan.fraction).tint(fan.fraction>=0.9 ? .red:.accentColor)
                    }
                }
                if controller.state.resetPending {
                    Label(L("Sistem moduna dönüş doğrulanıyor…"),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                if controller.working {ProgressView().controlSize(.small)}
                if !reading.controlSupported {
                    Text(L("RPM ve sıcaklık izleme kullanılabilir. Fan kontrolü yalnız doğrulanmış Intel SMC aygıtlarında açılır; Apple Silicon kontrolü bu sürümde desteklenmez.")).font(.caption2).foregroundStyle(.secondary)
                }else{
                    helperControls
                    Text(L("Otomatik Maksimum: CPU 80 °C’ye ulaşınca maksimum; 70 °C ve altında 30 saniye sonra sistem. Sensör kaybında, uykuya geçişte veya uygulama bağlantısı kesilince sistem yönetimine döner. Mod açılışta otomatik uygulanmaz.")).font(.caption2).foregroundStyle(.secondary)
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
            Text(controller.canEnable ? L("İsteğe bağlı yardımcı macOS onayıyla çalışır. Yalnız sistem/maksimum fan komutlarını kabul eder; sıcaklık okumak için gerekli değildir."):L("Fan kontrolü için imzalı uygulamayı Applications klasörüne kur. Okuma için yardımcı gerekmez.")).font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func selected(_ mode:FanControlMode)->Bool {
        guard !controller.state.resetPending,controller.state.mode==mode else{return false}
        return mode != .system || !reading.fans.contains{$0.manual==true}
    }
}
private extension View {
    func hardwarePanel()->some View{frame(maxWidth:.infinity,alignment:.leading).padding(13).background(Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:12))}
}
