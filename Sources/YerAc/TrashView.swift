import SwiftUI
import AppKit
import YerAcCore

struct TrashView: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false
    @State private var acknowledged = false
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Çöp Kutusu")).font(.headline)
                    Text(L("Yalnız bu kullanıcının Mac’teki Çöp Kutusu.")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.busy { ProgressView().controlSize(.small); Button(L("Durdur")) { model.cancel() } }
                else { Button(L("Tara")) { acknowledged = false; model.scanTrash() }.buttonStyle(.bordered) }
            }
            Text(L("Çöp öğeleri kişisel dosyalar içerebilir. Hiçbiri kendiliğinden seçilmez; silme kalıcıdır.")).font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            if let result = model.trashResult {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("%ld öğe temizlendi · %@ boş alan artışı", result.removed.count, byteText(result.freedBytes))).font(.caption.weight(.semibold))
                    ForEach(Array((result.errors + result.skipped).enumerated()), id: \.offset) { _, text in Text(text).font(.caption2).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let error = model.trashError {
                        Label(error, systemImage: "lock.shield").font(.callout).foregroundStyle(.secondary)
                        Text(L("Sistem Ayarları → Gizlilik ve Güvenlik → Tam Disk Erişimi. İzin verirsen uygulamayı yeniden açıp tara.")).font(.caption).foregroundStyle(.secondary)
                        Button(L("Sistem Ayarları’nı aç")) {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") { NSWorkspace.shared.open(url) }
                        }.buttonStyle(.bordered)
                        Button(L("Çöpü Finder’da aç")) { NSWorkspace.shared.open(TrashManager().root) }.buttonStyle(.bordered)
                    } else if let snapshot = model.trashSnapshot {
                        if snapshot.items.isEmpty {
                            Label(L("Çöp Kutusu boş"), systemImage: "trash").font(.headline).frame(maxWidth: .infinity).padding(.top, 35)
                        } else {
                            HStack {
                                Button(L("Tümünü seç")) { model.trashSelected = Set(snapshot.items.map(\.id)) }
                                Button(L("Seçimi kaldır")) { model.trashSelected.removeAll() }
                            }.buttonStyle(.plain).font(.caption).disabled(model.busy)
                            ForEach(snapshot.items) { item in
                                Toggle(isOn: Binding(get: { model.trashSelected.contains(item.id) }, set: { on in
                                    if on { model.trashSelected.insert(item.id) } else { model.trashSelected.remove(item.id) }
                                })) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name).font(.callout).lineLimit(2)
                                        Text(L("%@ · %ld dosya", byteText(item.bytes), item.fileCount)).font(.caption2).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.toggleStyle(.checkbox).disabled(model.busy).padding(11).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    } else if !model.busy && model.trashResult == nil {
                        VStack(spacing: 12) {
                            Image(systemName: "trash").font(.system(size: 36, weight: .light))
                            Text(L("Önce Çöp Kutusu’nu tara")).font(.headline)
                            Text(L("Öğeleri adları ve boyutlarıyla incele, sonra silmek istediklerini seç.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button(L("Çöp Kutusu’nu tara")) { acknowledged = false; model.scanTrash() }.buttonStyle(.bordered)
                        }.frame(maxWidth: .infinity).padding(.top, 30)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle(L("Seçtiğim çöp öğelerinin kalıcı silineceğini anladım."), isOn: $acknowledged).toggleStyle(.checkbox).font(.caption).disabled(model.busy)
            Button(role: .destructive) { confirm = true } label: {
                Label(L("Seçilen çöpleri sil · %@", byteText(model.trashBytes)), systemImage: "trash").frame(maxWidth: .infinity).padding(.vertical, 6)
            }.buttonStyle(.borderedProminent).tint(.red).disabled(model.busy || model.trashChosen.isEmpty || !acknowledged)
        }.padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 10)
        .alert(L("Çöp öğeleri kalıcı silinsin mi?"), isPresented: $confirm) {
            Button(L("Vazgeç"), role: .cancel) {}
            Button(L("Kalıcı sil"), role: .destructive) { acknowledged = false; model.cleanTrash() }
        } message: {
            Text(L("%ld seçili çöp öğesi (%@) geri alınamaz biçimde silinecek. Belgeler ve fotoğraflar da dahil olabilir. Bu işlem geri alınamaz.", model.trashChosen.count, byteText(model.trashBytes)))
        }
    }
}
