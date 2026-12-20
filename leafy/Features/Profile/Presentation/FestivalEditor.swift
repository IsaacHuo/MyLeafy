import PhotosUI
import SwiftUI

extension Festival {
    var localizedName: String {
        switch self {
        case .standard: L10n.text("默认外观")
        case .christmas: L10n.text("冬日来信")
        case .spring: L10n.text("岁岁长安")
        }
    }
}

struct FestivalPickerSection: View {
    @Environment(\.festivalAppearance) private var current
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        Section("主题") {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: type.isAccessibilitySize ? 1 : 3),
                spacing: 12
            ) {
                ForEach(Festival.allCases) { theme in
                    NavigationLink {
                        FestivalEditor(theme: theme)
                    } label: {
                        VStack(spacing: 8) {
                            ZStack(alignment: .bottomTrailing) {
                                if theme == .standard {
                                    LinearGradient(colors: [.mint.opacity(0.22), .green.opacity(0.4)],
                                                   startPoint: .top, endPoint: .bottom)
                                        .overlay {
                                            Image(systemName: "leaf.fill").font(.largeTitle).foregroundStyle(.green) }
                                } else {
                                    Image(theme.asset + "Scene").resizable().scaledToFill()
                                        .overlay(alignment: .top) {
                                            Image(theme.asset + "Decoration").resizable().scaledToFit() }
                                }
                            }
                            .frame(maxWidth: .infinity).frame(height: 130)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(alignment: .topTrailing) {
                                if current.theme == theme {
                                    Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Color.accentColor).padding(6)
                                }
                            }
                            Text(theme.title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(current.theme == theme ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct FestivalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.leafyLanguage) private var language
    @State private var scope = Festival.scope
    @State private var draft: FestivalAppearance
    @State private var original: FestivalAppearance?
    @State private var pickerItem: PhotosPickerItem?
    @State private var temporaryPhotos: Set<String> = []
    @State private var errorMessage: String?
    @State private var importing = false
    @State private var pageLoaded = false

    init(theme: Festival) {
        _draft = State(initialValue: FestivalAppearance(theme: theme, options: .init()))
    }

    var body: some View {
        Form {
            Section {
                FestivalPreview(appearance: draft)
                    .frame(height: 315).listRowInsets(EdgeInsets())
            }
            if draft.active {
                appearanceControls
                backgroundControls
                Section("主题效果") {
                    Toggle("环境动效", isOn: $draft.options.motion)
                    Toggle("节日装饰", isOn: $draft.options.decorations)
                }
                Section {
                    Button("恢复主题默认设置", role: .destructive) {
                        draft.options = FestivalOptions()
                    }.disabled(importing)
                } footer: {
                    Text("应用后才会保存更改。")
                }
            }
        }
        .navigationTitle(draft.theme.title).navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(action: apply) {
                Text("应用主题").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent).disabled(importing || original == nil)
            .padding().background(.regularMaterial)
        }
        .onAppear {
            guard !pageLoaded else { return }
            do {
                draft = try FestivalAppearance.load(draft.theme, scope: scope)
                original = draft
                pageLoaded = true
            } catch { errorMessage = error.localizedDescription }
        }
        .task(id: pickerItem) {
            guard let item = pickerItem else { return }
            await importPhoto(item)
        }
        .onDisappear {
            for name in temporaryPhotos {
                do { try TimetableBackgroundStore.discardImage(named: name) }
                catch { FestivalStore.shared.failure = error.localizedDescription }
            }
            temporaryPhotos.removeAll()
        }
        .alert("未能更新主题", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var appearanceControls: some View {
        Section("外观") {
            Picker(selection: $draft.options.icon) {
                Text(draft.theme.title).tag(LeafyAppIconAppearancePreference?.none)
                ForEach(LeafyAppIconAppearancePreference.allCases) { option in
                    Text(option.title(language: language)).tag(Optional(option))
                }
            } label: {
                HStack {
                    if let option = draft.options.icon { IconAppearanceSwatch(option: option, size: 32) }
                    else {
                        Image(draft.theme.asset + "Icon").resizable().frame(width: 32, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    Text("应用图标")
                }
            }
            ColorPicker("主题色", selection: Binding(get: { draft.accent }, set: {
                draft.options.accent = AppThemeColorPreference.hexString(from: $0)
            }), supportsOpacity: false)
            if draft.options.accent != nil {
                Button("恢复主题色") { draft.options.accent = nil }
            }
        }
    }

    private var backgroundControls: some View {
        Section("课表背景") {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                HStack {
                    Label("选择照片", systemImage: "photo")
                    if importing { Spacer(); ProgressView() }
                }
            }.disabled(importing)
            if draft.options.photo != nil {
                Button("使用主题插画") {
                    draft.options.photo = nil
                    draft.options.photoLight = []
                    draft.options.photoDark = []
                    draft.options.usePhotoColors = false
                }.disabled(importing)
                Toggle("铺满裁切", isOn: $draft.options.fill)
                LabeledContent("照片浓度") { Slider(value: $draft.options.opacity, in: 0.05 ... 1).frame(maxWidth: 170) }
                LabeledContent("模糊程度") { Slider(value: $draft.options.blur, in: 0 ... 24).frame(maxWidth: 170) }
                Picker("课程配色", selection: $draft.options.usePhotoColors) {
                    Text("跟随主题").tag(false)
                    Text("跟随背景").tag(true)
                }
            }
            LabeledContent("卡片不透明度") { Slider(value: $draft.options.cardOpacity, in: 0.45 ... 1).frame(maxWidth: 170) }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        importing = true
        defer { importing = false; pickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try Task.checkCancellation()
            let result = try await TimetableBackgroundStore.importImageData(data, festival: true)
            if Task.isCancelled { try TimetableBackgroundStore.discardImage(named: result.filename); return }
            temporaryPhotos.insert(result.filename)
            draft.options.photo = result.filename
            draft.options.photoLight = result.palette.lightHexes
            draft.options.photoDark = result.palette.darkHexes
        } catch is CancellationError {} catch { errorMessage = error.localizedDescription }
    }

    private func apply() {
        do {
            guard scope == Festival.scope, try FestivalAppearance.load(draft.theme, scope: scope) == original else {
                errorMessage = L10n.text("此主题已在其他设备更新，请返回后重新预览。")
                return
            }
            try FestivalStore.shared.apply(draft)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
