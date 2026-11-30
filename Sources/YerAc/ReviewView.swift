import SwiftUI
import AppKit
import YerAcCore

struct ReviewView: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false
    @State private var query = ""
    private var visible: [ReviewItem] { model.reviewScan?.items.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query) } ?? [] }
    var body: some View {
        VStack(spacing: 10) {
            Picker(L("İnceleme türü"), selection: $model.reviewScope) {
                ForEach(ReviewScope.allCases) { scope in Text(scope.title).tag(scope) }
            }.pickerStyle(.segmented).id(model.language).disabled(model.busy)
            HStack {
                Text(model.reviewScope == .files ? model.reviewRoot.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") : model.reviewScope.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if model.reviewScope == .files { Button(L("Klasör…")) { model.chooseReviewRoot() }.font(.caption).disabled(model.busy) }
                if model.busy { ProgressView().controlSize(.small); Button(L("Durdur")) { model.cancel() }.font(.caption) }
                else { Button(L("Tara")) { query = ""; model.scanReview() }.buttonStyle(.bordered) }
            }
            if model.reviewScope == .files {
                Toggle(L("Alt klasörleri dahil et"), isOn: $model.reviewRecursive).toggleStyle(.checkbox).font(.caption).disabled(model.busy)
            }
            Text(explanation).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if let result = model.reviewResult {
                VStack(alignment: .leading, spacing: 5) {
                    Label(L("%ld öğe Çöp Kutusu’na taşındı", result.moved.count), systemImage: "trash").font(.caption.weight(.semibold))
                    Text(L("Disk alanı Çöp Kutusu boşaltılana kadar serbest kalmaz.")).font(.caption2).foregroundStyle(.secondary)
                    ForEach(Array(result.errors.enumerated()), id: \.offset) { _, message in Text(message).font(.caption2).foregroundStyle(.orange) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            }
            if let scan = model.reviewScan {
                TextField(L("Ad veya yolda ara"), text: $query).textFieldStyle(.roundedBorder).disabled(model.busy)
                HStack {
                    Text(L("%ld öğe", visible.count)).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Görünenleri seç")) { model.reviewSelected = Set(visible.filter { $0.blockedReason == nil }.map(\.id)) }
                    Button(L("Seçimi kaldır")) { model.reviewSelected.removeAll() }
                }.font(.caption).buttonStyle(.plain).disabled(model.busy)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(scan.notices, id: \.self) { note in Text(note).font(.caption).foregroundStyle(.orange) }
                        if visible.isEmpty { Text(L("Bu kapsamda incelenecek öğe bulunamadı.")).font(.callout).foregroundStyle(.secondary).padding(.vertical, 25) }
                        ForEach(visible) { item in row(item) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Spacer(minLength: 0)
                if model.reviewResult == nil && !model.busy {
                    Image(systemName: "folder.badge.questionmark").font(.system(size: 35, weight: .light)).foregroundStyle(.secondary)
                    Text(L("Önce tara, sonra karar ver")).font(.headline)
                    Text(L("Boyut veya yaş, bir dosyanın gereksiz olduğunu göstermez. Hiçbir öğe otomatik seçilmez.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
            }
            Button(role: .destructive) { confirm = true } label: {
                Label(L("Seçilenleri Çöp Kutusu’na taşı · %@", byteText(model.reviewChosen.reduce(0) { $0 + $1.bytes })), systemImage: "trash").frame(maxWidth: .infinity).padding(.vertical, 6)
            }.buttonStyle(.borderedProminent).tint(.orange).disabled(model.busy || model.reviewChosen.isEmpty)
        }.padding(.horizontal, 20).padding(.vertical, 10)
        .alert(L("Seçilenler Çöp Kutusu’na taşınsın mı?"), isPresented: $confirm) {
            Button(L("Vazgeç"), role: .cancel) {}
            Button(L("Çöp Kutusu’na taşı"), role: .destructive) { model.moveReviewedToTrash() }
        } message: {
            Text(L("%ld öğe taşınacak. Bunlar kişisel dosyalar veya uygulamalar içerebilir; gereksiz olduklarına sen karar vermelisin. Uygulama paketi dışındaki ayar ve veriler taşınmaz. Çöp Kutusu boşaltılmaz.", model.reviewChosen.count))
        }
    }
    private var explanation: String {
        switch model.reviewScope {
        case .files: return L("14+ günlük DMG/PKG kurulumları, 100+ MB dosyalar ve 180+ gündür değişmemiş dosyalar. Projeler, anahtarlar, veritabanları ve yapılandırmalar korunur.")
        case .logs: return L("Yalnız kullanıcı Library/Logs içindeki 30+ gündür değişmemiş .log, .crash ve .ips dosyaları. Kullanımdaki öğeler taşınmaz.")
        case .applications: return L("Applications klasörlerindeki üçüncü taraf uygulama paketleri. Apple uygulamaları, Yer Aç ve çalışan uygulamalar korunur. Paket dışındaki ayarlar, lisanslar ve uygulama verileri kalır.")
        }
    }
    private func row(_ item: ReviewItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Toggle(isOn: Binding(get: { model.reviewSelected.contains(item.id) }, set: { on in
                if on { model.reviewSelected.insert(item.id) } else { model.reviewSelected.remove(item.id) }
            })) { EmptyView() }.toggleStyle(.checkbox).labelsHidden().disabled(model.busy || item.blockedReason != nil).accessibilityLabel(L("%@ seç", item.title))
            VStack(alignment: .leading, spacing: 3) {
                HStack { Text(item.title).font(.callout.weight(.medium)).lineLimit(2); Spacer(); Text(byteText(item.bytes)).font(.caption.monospacedDigit()) }
                Text(item.kind.title).font(.caption2).foregroundStyle(.secondary)
                Text(item.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption2).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                if let reason = item.blockedReason { Text(reason).font(.caption2).foregroundStyle(.orange) }
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "folder") }.buttonStyle(.plain).help(L("Finder’da göster"))
        }.padding(10).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }
}
