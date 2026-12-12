import SwiftUI
import UserNotifications
import YerAcCore

@MainActor final class ReminderController:ObservableObject {
    @Published var days=UserDefaults.standard.integer(forKey:"cleanupReminderDays")
    @Published var error:String?
    func set(_ days:Int){
        guard [0,1,7].contains(days) else{return};let center=UNUserNotificationCenter.current()
        if days==0{center.removePendingNotificationRequests(withIdentifiers:["cleanup-reminder"]);self.days=0;UserDefaults.standard.set(0,forKey:"cleanupReminderDays");return}
        center.requestAuthorization(options:[.alert,.sound]){[weak self] granted,error in Task{@MainActor in
            guard let self else{return};guard granted else{self.error=error?.localizedDescription ?? L("Bildirim izni verilmedi. Sistem Ayarları’ndan izin verebilirsin.");return}
            let content=UNMutableNotificationContent();content.title="Yer Aç";content.body=L("Disk alanını inceleme zamanı. Temizlenecek öğeleri kendin seç.")
            var components=DateComponents();components.hour=18;components.minute=0;if days==7{components.weekday=1}
            let request=UNNotificationRequest(identifier:"cleanup-reminder",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:components,repeats:true))
            center.add(request){error in Task{@MainActor in if let error{self.error=error.localizedDescription}else{self.days=days;self.error=nil;UserDefaults.standard.set(days,forKey:"cleanupReminderDays")}}}
        }}
    }
}
struct ReminderSettings:View {
    @ObservedObject var controller:ReminderController
    var body:some View{VStack(alignment:.leading,spacing:8){
        Text(L("Temizlik hatırlatıcısı")).font(.headline)
        Picker(L("Sıklık"),selection:Binding(get:{controller.days},set:{controller.set($0)})){Text(L("Kapalı")).tag(0);Text(L("Her gün 18:00")).tag(1);Text(L("Pazar 18:00")).tag(7)}
        Text(L("Yalnız bildirim gönderir; otomatik dosya silmez. İzin yalnız bu ayarı açınca istenir.")).font(.caption).foregroundStyle(.secondary)
        if let error=controller.error{Text(error).font(.caption).foregroundStyle(.orange)}
    }}
}
