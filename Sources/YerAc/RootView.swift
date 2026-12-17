import SwiftUI
import AppKit
import YerAcCore

private let mint = Color(red: 0.19, green: 0.66, blue: 0.48)

struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false
    @State private var showNotices = false
    var body: some View {
        VStack(spacing: 0) {
            header
            if model.updateBusy { Text(L("Güncelleme devam ediyor; temizlik bekletiliyor.")).font(.caption).padding(.bottom, 8) }
            Divider().opacity(0.5)
            HStack(spacing: 4) {
                tab(L("İzle"), symbol: "chart.xyaxis.line", page: 4)
                tab(L("Temizlik"), symbol: "sparkles", page: 0)
                tab(L("İncele"), symbol: "folder.badge.questionmark", page: 6)
                tab(L("Analiz"),symbol:"square.grid.2x2",page:7)
                tab(L("Ağ"),symbol:"network",page:8)
                tab(L("Çöp"), symbol: "trash", page: 5)
                tab(L("Geçmiş"), symbol: "clock.arrow.circlepath", page: 1)
                tab(L("Ayarlar"), symbol: "slider.horizontal.3", page: 2)
            }.padding(.horizontal, 18).padding(.vertical, 10)
            Group {
                switch model.page {
                case 1: history
                case 2: settings
                case 3: about
                case 4: MonitorView(model: model)
                case 5: TrashView(model: model)
                case 6: ReviewView(model: model)
                case 7: AnalysisView(model:model,controller:model.analysis)
                case 8: NetworkView(controller:model.network,profiles:model.profiles)
                default: cleaning
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 470, height: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(mint)
        .environment(\.locale, model.language.locale)
        .alert(L("Seçilenleri temizle?"), isPresented: $confirm) {
            Button(L("Vazgeç"), role: .cancel) {}
            Button(L("%@ temizle", byteText(model.chosenBytes)), role: .destructive) { model.cleanSelected() }
        } message: {
            Text(model.chosen.contains { $0.category == .simulator }
                 ? L("Seçilen test cihazlarının uygulamaları, girişleri ve kayıtları geri alınamaz biçimde silinir. Önbellekler de kalıcı silinir. Kaynak kodlar, anahtarlar ve yayın arşivleri korunur.")
                 : L("%ld öğenin doğrulanan geçici dosyaları kalıcı silinir. İlk kullanım veya derleme daha uzun sürebilir. Kaynaklar ve yayın arşivleri korunur.", model.chosen.count))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "externaldrive.fill.badge.checkmark").font(.system(size: 24)).foregroundStyle(model.warning ? Color.red : mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Yer Aç").font(.system(size: 18, weight: .bold, design: .rounded))
                    Text(L("Mac’in için seçerek temizlik")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power").font(.system(size: 13, weight: .medium)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).disabled(model.busy).help(L("Yer Aç’tan çık"))
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(byteText(model.disk.available)).font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(L("boş alan")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text(L("%%%ld dolu", Int(model.disk.usedFraction * 100))).font(.caption.weight(.medium)).foregroundStyle(model.warning ? .red : .secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.07))
                    Capsule().fill(model.warning ? Color.red : mint).frame(width: max(0, proxy.size.width * min(1, model.disk.usedFraction)))
                }
            }.frame(height: 7).accessibilityLabel(L("Disk doluluğu yüzde %ld", Int(model.disk.usedFraction * 100)))
            HStack {
                Label(model.warning ? L("Disk dolmak üzere") : L("Disk alanın iyi durumda"), systemImage: model.warning ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                    .foregroundStyle(model.warning ? .red : mint)
                Spacer()
                Text(L("Toplam %@", byteText(model.disk.total))).foregroundStyle(.secondary)
            }.font(.caption)
        }.padding(20)
    }
    private func tab(_ title: String, symbol: String, page: Int) -> some View {
        Button { model.page = page } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(model.page == page ? mint.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(model.page == page ? mint : .secondary)
    }
    private var cleaning: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.busy ? (model.scanning ? L("Taranıyor…") : L("Temizleniyor…")) : L("Temizlenebilir öğeler")).font(.headline)
                    Text(model.busy ? model.progress : L("%ld öğe · yaklaşık %@", model.visible.count, byteText(model.availableBytes)))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if model.busy {
                    ProgressView().controlSize(.small)
                    Button(L("Durdur")) { model.cancel() }.font(.caption)
                } else {
                    Button { model.scan() } label: { Label(L("Tara"), systemImage: "arrow.clockwise") }.buttonStyle(.bordered)
                }
            }.padding(.horizontal, 20).padding(.vertical, 10)

            if let result = model.lastResult { resultBanner(result).padding(.horizontal, 20).padding(.bottom, 8) }
            if !model.visible.isEmpty {
                HStack {
                    Button(L("Önerilenleri seç")) { model.selectRecommended() }
                    Button(L("Seçimi kaldır")) { model.selected.removeAll() }
                    Spacer()
                    if model.protectedCount > 0 { Label(L("%ld korunan", model.protectedCount), systemImage: "lock.shield").foregroundStyle(.secondary) }
                }.font(.caption).buttonStyle(.plain).disabled(model.busy).padding(.horizontal, 20).padding(.bottom, 9)
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    if model.visible.isEmpty && !model.busy {
                        VStack(spacing: 12) {
                            Image(systemName: model.hasScanned ? "checkmark.seal" : "sparkle.magnifyingglass").font(.system(size: 37, weight: .light)).foregroundStyle(mint)
                            Text(model.hasScanned ? (model.notices.isEmpty ? L("Şimdilik tertemiz") : L("Koruma notlarını incele")) : L("Önce bir göz atalım")).font(.headline)
                            Text(model.hasScanned ? (model.notices.isEmpty ? L("Bu kapsamda temizlenecek güvenli bir öğe bulunamadı. Kullanımdaki dosyalar korunur.") : L("Bazı klasörler kullanımda veya erişime kapalı. Aşağıdaki notlara bak; proje klasörünü Ayarlar’dan ekleyebilirsin.")) : L("Önbellekleri ve proje derlemelerini tara. Ne silineceğine sen karar ver."))
                                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 300)
                            if !model.hasScanned { Button(L("Güvenli taramayı başlat")) { model.scan() }.buttonStyle(.borderedProminent) }
                        }.padding(.vertical, 30).frame(maxWidth: .infinity)
                    }
                    ForEach(model.visible) { item in row(item) }
                    if !model.notices.isEmpty {
                        DisclosureGroup(isExpanded: $showNotices) {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(Array(model.notices.prefix(30).enumerated()), id: \.offset) { _, text in Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                            }.padding(.top, 6)
                        } label: { Label(L("%ld koruma / erişim notu", model.notices.count), systemImage: "info.circle").font(.caption) }.padding(10)
                    }
                }.padding(.horizontal, 18).padding(.bottom, 10)
            }
            Divider()
            VStack(spacing: 9) {
                Button { confirm = true } label: {
                    HStack { Image(systemName: "sparkles"); Text(model.chosen.isEmpty ? L("Temizlemek için öğe seç") : L("Seçilenleri temizle · %@", byteText(model.chosenBytes))); Spacer(); Image(systemName: "arrow.right") }
                        .font(.system(size: 13, weight: .semibold)).padding(.vertical, 8).padding(.horizontal, 6)
                }.buttonStyle(.borderedProminent).disabled(model.chosen.isEmpty || model.busy)
                Label(L("Belgeler, veritabanları, anahtarlar ve yayın arşivleri korunur."), systemImage: "lock.shield.fill")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }.padding(16)
        }
    }
    private func row(_ item: Candidate) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(get: { model.selected.contains(item.id) }, set: { _ in model.toggle(item) }))
                .labelsHidden().toggleStyle(.checkbox).padding(.top, 3).accessibilityLabel(L("%@ seç", item.title))
            Image(systemName: item.category.symbol).font(.system(size: 17)).foregroundStyle(item.review ? .orange : mint).frame(width: 24).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 6)
                    Text(byteText(item.bytes)).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                Text(item.detail).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(item.review ? L("Seçerek incele") : L("Yeniden oluşturulabilir")).foregroundStyle(item.review ? .orange : mint)
                    if item.protectedCount > 0 { Text(L("· %ld dosya / arşiv korunur", item.protectedCount)).foregroundStyle(.secondary) }
                }.font(.system(size: 9, weight: .medium))
            }
        }.padding(12).background(Color.primary.opacity(model.selected.contains(item.id) ? 0.07 : 0.035), in: RoundedRectangle(cornerRadius: 12))
            .disabled(model.busy).contextMenu { Button(L("Finder’da göster")) { NSWorkspace.shared.selectFile(item.path, inFileViewerRootedAtPath: "") } }
    }
    private func resultBanner(_ result: CleanupRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("%ld öğe temizlendi · %@ boş alan artışı", result.removed.count, byteText(result.freedBytes))).font(.caption.weight(.semibold))
            if !result.errors.isEmpty { Text(result.errors.joined(separator: "\n")).font(.caption2).lineLimit(4) }
            if !result.skipped.isEmpty { Text(L("%ld öğe kullanımda veya koruma altında olduğu için atlandı.", result.skipped.count)).font(.caption2) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background((result.errors.isEmpty ? mint : Color.orange).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                settingSection(L("Dil")) {
                    Picker(L("Dil"), selection: $model.language) {
                        ForEach(AppLanguage.allCases) { language in Text(language.title).tag(language) }
                    }.pickerStyle(.menu).id(model.language).disabled(model.busy)
                }
                settingSection(L("Hariç tutulan klasörler")){
                    ForEach(model.excludedPaths,id:\.self){path in HStack{Text(path.replacingOccurrences(of:NSHomeDirectory(),with:"~")).font(.caption).lineLimit(2);Spacer();Button{model.excludedPaths.removeAll{$0==path}}label:{Image(systemName:"minus.circle")}.disabled(model.busy)}}
                    Button(L("Hariç tutulacak klasör ekle…")){model.chooseExclusion()}.disabled(model.busy)
                    Text(L("Bu klasörler ve içlerindeki dosyalar temizlik, inceleme, analiz ve Çöp işlemlerinden korunur.")).font(.caption).foregroundStyle(.secondary)
                }
                ReminderSettings(controller:model.reminders).disabled(model.busy)
                settingSection(L("Güncellemeler")) { UpdateSettingsView(updater: model.updates, blocked: model.busy || !model.canUpdate) }
                settingSection(L("Başlangıç")) {
                    Toggle(L("Oturum açınca başlat"), isOn: Binding(get: { model.loginEnabled }, set: { model.setLoginEnabled($0) }))
                        .disabled(model.busy || !model.canConfigureLogin)
                    Text(model.loginDescription).font(.caption).foregroundStyle(model.loginNeedsApproval ? .orange : .secondary)
                    Text(L("Mac’te oturum açıldığında yalnızca menü çubuğunda çalışır. Kendiliğinden dosya silmez.")).font(.caption).foregroundStyle(.secondary)
                    if model.loginNeedsApproval { Button(L("Giriş Öğeleri ayarını aç")) { model.openLoginSettings() } }
                    if let error = model.loginError { Text(error).font(.caption).foregroundStyle(.red) }
                }
                settingSection(L("Menü çubuğu göstergeleri")) {
                    Toggle(L("Boş disk alanı"),isOn:$model.menuShowDisk)
                    Toggle(L("CPU sıcaklığı"),isOn:$model.menuShowCPU)
                    Toggle(L("Fan hızı (RPM)"),isOn:$model.menuShowFan)
                    Toggle(L("Ağ indirme / yükleme hızı"),isOn:$model.menuNetworkRates)
                    Text(L("Göstergeleri ayrı ayrı açıp kapatabilirsin. Hepsi kapalıyken yalnız Yer Aç simgesi görünür; uygulama arka planda çalışmaya devam eder.")).font(.caption).foregroundStyle(.secondary)
                }
                settingSection(L("Menü çubuğu uyarısı")) {
                    HStack { Text(L("Boş alan eşiği")); Spacer(); Text(L("%%%ld", Int(model.warningPercent))).monospacedDigit().foregroundStyle(mint) }
                    Slider(value: $model.warningPercent, in: 5...50, step: 5)
                    HStack { Text(L("En az boş alan")); Spacer(); Text("\(Int(model.minimumGB)) GB").monospacedDigit().foregroundStyle(mint) }
                    Slider(value: $model.minimumGB, in: 10...100, step: 10)
                    Text(L("Bu eşiklerden birinin altına inince üst bardaki gösterge kırmızı olur. Disk bilgisi 3 saniyede bir yenilenir.")).font(.caption).foregroundStyle(.secondary)
                }
                settingSection(L("Temizlik seçenekleri")) {
                    Toggle(L("Gelişmiş öğeleri göster"), isOn: $model.showAdvanced)
                    Text(L("Cihaz destek dosyaları, eski günlükler ve emülatör test verileri ayrı gösterilir. Önerilen seçime dahil edilmez.")).font(.caption).foregroundStyle(.secondary)
                    Toggle(L("Gerekirse yönetici doğrulaması iste"), isOn: $model.administrator)
                    Text(L("Yalnızca doğrulanmış önbellek ve eski .err dosyaları için macOS parola penceresi açılabilir. Uygulama parolanı kaydetmez.")).font(.caption).foregroundStyle(.secondary)
                }
                settingSection(L("Proje klasörleri")) {
                    ForEach(model.roots, id: \.self) { path in
                        HStack { Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption).lineLimit(2); Spacer(); Button { model.roots.removeAll { $0 == path } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).disabled(model.busy) }
                    }
                    Button(L("Klasör ekle…")) { model.chooseRoot() }.disabled(model.busy)
                    Text(L("Yalnızca tanınan Flutter ve Next.js derleme klasörleri incelenir. Sembolik bağlantılar izlenmez. Boş dosyalar da sadece bu güvenli kapsamda silinir.")).font(.caption).foregroundStyle(.secondary)
                }
                settingSection(L("Tarama raporu")) {
                    Text(L("Son Temizlik taramasının disk, RAM ve takas sayaçları yalnız bu Mac’te saklanır. Dosya adları veya içerikleri kaydedilmez.")).font(.caption).foregroundStyle(.secondary)
                    Button(L("Son tarama raporunu kopyala")) { model.copyScanReport() }.disabled(model.scanReport == nil || model.busy)
                }
                Text(L("Yer Aç, dosyalarını internete göndermez ve kendiliğinden temizlik yapmaz. Tarayıcı geçmişine, çerezlere ve çalışan araç kurulumlarına dokunmaz."))
                    .font(.caption).foregroundStyle(.secondary)
                Button { model.page = 3 } label: { Label(L("Hakkında"), systemImage: "info.circle") }.buttonStyle(.bordered)
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
    }
    private func settingSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(title).font(.headline); content() }
            .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
    private var history: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if model.history.isEmpty {
                    VStack(spacing: 10) { Image(systemName: "clock.arrow.circlepath").font(.system(size: 36, weight: .light)).foregroundStyle(mint); Text(L("Henüz temizlik yapılmadı")).font(.headline); Text(L("Sonuçlar yalnızca bu Mac’te saklanır.")).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity).padding(.top, 50)
                }
                ForEach(model.history) { record in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack { Text(record.date, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary); Spacer(); Text(record.movedToTrash == true ? L("Çöpte") : "+\(byteText(record.freedBytes))").font(.headline).foregroundStyle(mint) }
                        Text(record.movedToTrash == true ? L("%ld öğe Çöp Kutusu’na taşındı", record.removed.count) : L("%ld öğe temizlendi", record.removed.count)).font(.callout.weight(.medium))
                        ForEach(Array((record.errors + record.skipped).prefix(6).enumerated()), id: \.offset) { _, text in Text(text).font(.caption).foregroundStyle(.secondary) }
                    }.padding(14).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(18)
        }
    }
    private var about: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                    .resizable().frame(width: 76, height: 76).padding(.top, 10)
                VStack(spacing: 5) {
                    Text("Yer Aç").font(.system(size: 24, weight: .bold, design: .rounded))
                    Text(L("KustaSoft tarafından geliştirildi")).font(.callout.weight(.medium)).foregroundStyle(mint)
                    Text(L("macOS için ücretsiz, yerel çalışan temizlik aracı.")).font(.caption).foregroundStyle(.secondary)
                    UpdateCheckButton(updater: model.updates, blocked: model.busy || !model.canUpdate)
                    Text(L("Sürüm %@ (%@)", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.0", Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    aboutLink(L("Web sitesi"), detail: "kustasoft.com", symbol: "globe", url: Brand.website)
                    Divider().padding(.leading, 42)
                    aboutLink(L("Destek e-postası"), detail: Brand.email, symbol: "envelope", url: Brand.emailURL)
                    Divider().padding(.leading, 42)
                    aboutLink(L("GitHub’da kaynak kodu"), detail: "hsnbsst/macos-cleaner-app-free", symbol: "chevron.left.forwardslash.chevron.right", url: Brand.repository)
                }.background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 7) {
                    Label(L("Gizlilik ve kontrol"), systemImage: "lock.shield.fill").font(.caption.weight(.semibold)).foregroundStyle(mint)
                    Text(L("Dosyaların bu Mac’te kalır. Silme işlemi yalnızca seçimin ve onayınla yapılır. Otomatik başlatma, otomatik temizlik anlamına gelmez."))
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(L("Ücretsiz kullanım · Türkçe / English")).font(.caption2).foregroundStyle(.secondary)
                Text("© 2026 KustaSoft").font(.caption2).foregroundStyle(.tertiary)
            }.padding(.horizontal, 20).padding(.bottom, 20)
        }
    }
    private func aboutLink(_ title: String, detail: String, symbol: String, url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(mint).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) { Text(title).font(.caption.weight(.medium)); Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(); Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(.secondary)
            }.foregroundStyle(.primary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain)
    }
}
