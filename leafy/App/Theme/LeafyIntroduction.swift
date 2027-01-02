import SwiftUI
import TipKit

struct ForestLeaf: View {
    var body: some View {
        Canvas { context, size in
            let length = min(size.width, size.height)
            context.translateBy(x: (size.width - length) / 2, y: (size.height - length) / 2)
            context.scaleBy(x: length / 100, y: length / 100)
            var blade = Path()
            blade.move(to: CGPoint(x: 16, y: 85))
            blade.addCurve(to: CGPoint(x: 88, y: 5), control1: CGPoint(x: -4, y: 25), control2: CGPoint(x: 62, y: 25))
            blade.addCurve(to: CGPoint(x: 16, y: 85), control1: CGPoint(x: 92, y: 64), control2: CGPoint(x: 66, y: 99))
            context.fill(
                blade,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.66, green: 0.84, blue: 0.29),
                        Color(red: 0.03, green: 0.48, blue: 0.33)
                    ]),
                    startPoint: .init(x: 30, y: 10),
                    endPoint: .init(x: 64, y: 90)
                )
            )
            var veins = Path()
            veins.move(to: .init(x: 7, y: 96))
            veins.addQuadCurve(to: .init(x: 78, y: 22), control: .init(x: 30, y: 67))
            context.stroke(veins, with: .color(.mint), style: .init(lineWidth: 3, lineCap: .round))
            let branches: [(CGFloat, CGFloat)] = [(29, 71), (46, 54), (61, 39)]
            for (x, y) in branches {
                veins.move(to: .init(x: x, y: y))
                veins.addQuadCurve(to: .init(x: x + 20, y: y - 4), control: .init(x: x + 9, y: y + 1))
                veins.move(to: .init(x: x, y: y))
                veins.addQuadCurve(to: .init(x: x + 3, y: y - 19), control: .init(x: x - 1, y: y - 8))
            }
            context.stroke(veins, with: .color(.white.opacity(0.55)), lineWidth: 1.6)
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

struct ForestSprout: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var expanded = false
    var body: some View {
        ZStack {
            ForEach(0 ..< 3) { i in
                ForestLeaf()
                    .scaleEffect(i == 1 ? 1 : 0.74, anchor: .bottomLeading)
                    .rotationEffect(
                        .degrees(-45 + (expanded || reduced ? Double(i - 1) * 49 : 0)),
                        anchor: .bottomLeading
                    )
                    .scaleEffect(expanded || reduced ? 1 : 0.12, anchor: .bottomLeading)
                    .animation(
                        reduced ? nil : .spring(duration: 0.95, bounce: 0.14).delay(Double(i) * 0.09),
                        value: expanded
                    )
            }
        }
        .visualEffect { content, proxy in content.offset(x: proxy.size.width * 0.43, y: proxy.size.height * 0.12) }
        .onAppear { expanded = true }
        .accessibilityHidden(true)
    }
}

struct LeafyIntroduction: View {
    var update = false
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var revealed = false
    // AppIcon is an icon catalog, not an ordinary UIImage asset. Load only a decoded bitmap.
    private static let brandIcon: UIImage? = {
        guard let url = Bundle.main.url(forResource: "AppIcon60x60@2x", withExtension: "png"),
              let image = UIImage(contentsOfFile: url.path), image.cgImage != nil else { return nil }
        return image
    }()
    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                if update {
                    CoursePreview().frame(height: 146)
                } else {
                    ZStack {
                        ForestSprout().frame(width: 102, height: 102).opacity(revealed && !reduced ? 0 : 1)
                        if !reduced, let icon = Self.brandIcon {
                            Image(uiImage: icon).resizable().frame(width: 100, height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                                .opacity(revealed ? 1 : 0)
                        }
                    }.frame(height: 146)
                        .task {
                            guard !reduced, Self.brandIcon != nil else { return }
                            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
                            withAnimation(.easeInOut(duration: 0.42)) { revealed = true }
                        }
                }
                VStack(spacing: 8) {
                    Text(update ? "MyLeafy 的新功能" : "欢迎来到林间校园").font(.largeTitle.bold())
                    Text(update ? "3.3.0" : "在校园，安排每一天。").foregroundStyle(.secondary)
                }.multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 28) {
                    if update {
                        row("scope", .green, "一眼找到下一节课", "轻点课表提示，定位到课程和教室。")
                        row("rectangle.expand.vertical", .blue, "展开课程详情", "向上拖看更多，向下轻扫回到课表。")
                        row("checkmark.circle.fill", .orange, "备注自动保存", "写完稍停即可保存，清空后离开才删除。")
                    } else {
                        row("calendar", .green, "掌握课表", "课程、考试与日程，一目了然。")
                        row("building.2.crop.circle.fill", .blue, "探索校园", "发现身边的新鲜事与校园动态。")
                        row("book.pages.fill", .orange, "记录日常", "留下大学生活中的每一个片段。")
                    }
                }.frame(maxWidth: 460, alignment: .leading)
            }.frame(maxWidth: .infinity).padding(28)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: finish) { Text(update ? "知道了" : "继续").font(.headline).frame(maxWidth: 460, minHeight: 34) }
                .buttonStyle(.borderedProminent).controlSize(.large).tint(AppTheme.accent)
                .foregroundStyle(AppTheme.textOnAccent).padding()
        }
        .overlay(alignment: .topTrailing) {
            if update {
                Button(action: finish) {
                    Image(systemName: "xmark").font(.body.bold()).foregroundStyle(Color.primary).frame(
                        width: 36,
                        height: 36
                    ).background(.thinMaterial, in: Circle()).padding(12) }
                    .accessibilityLabel("关闭") }
        }
    }
    private func row(_ symbol: String, _ color: Color, _ title: LocalizedStringKey,
                     _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).symbolRenderingMode(.hierarchical).font(.title).foregroundStyle(color)
                .frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Color.primary.opacity(0.76)).fixedSize(
                    horizontal: false,
                    vertical: true
                )
            }
        }
    }
}

nonisolated enum IntroductionRoute: Equatable {
    case welcome, update, normal
    static func resolve(completed: Bool, knownUser: Bool, external: Bool) -> Self {
        if completed || external { return .normal }
        return knownUser ? .update : .welcome
    }
}

struct CampusHint: Tip {
    enum Feature: String { case course, widget, exam, memo }
    let feature: Feature
    var id: String { "campus." + feature.rawValue }
    var title: Text {
        switch feature {
        case .course: Text("轻点课程，添加备注和提醒")
        case .widget: Text("将课表小组件添加到主屏幕")
        case .exam: Text("在课表分享中选择「导出到系统日历」并勾选考试")
        case .memo: Text("记下今天的一句话或一张照片")
        }
    }
    var options: [TipOption] { [MaxDisplayCount(1)] }
    static func used(_ feature: Feature) { Self(feature: feature).invalidate(reason: .actionPerformed) }
}

struct UpdateHighlights: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        LeafyIntroduction(update: true) { dismiss() }
    }
}

private struct CoursePreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var phase = 0
    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .top, spacing: 5) {
                ForEach(0 ..< 5) { day in
                    VStack(spacing: 4) {
                        Text(["一", "二", "三", "四", "五"][day]).font(.caption2.bold())
                        RoundedRectangle(cornerRadius: 6)
                            .fill(day == 2 ? AppTheme.accent.opacity(0.32) : Color.secondary.opacity(0.1))
                            .frame(height: day == 2 ? 64 : 36)
                            .overlay {
                                if day == 2 { Image(systemName: "book.closed.fill").foregroundStyle(AppTheme.accent) }
                            }
                            .offset(y: CGFloat(day % 3) * 9)
                    }
                }
            }.frame(width: 222, height: 130, alignment: .top)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: phase >= 2 ? "checkmark.circle.fill" : "scope")
                        .foregroundStyle(AppTheme.accent)
                        .contentTransition(.symbolEffect(.replace))
                    Text("森林生态学").font(.subheadline.bold())
                    Spacer()
                    Text("10:00").font(.caption.monospacedDigit())
                }
                if phase > 0 {
                    Label("学研中心 A0302", systemImage: "mappin.and.ellipse").font(.caption)
                    if phase >= 2 { Text("备注已保存").foregroundStyle(.secondary).font(.caption) }
                }
            }.padding(12).frame(width: 230)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
        .task(id: reduced) {
            guard !reduced else { phase = 2; return }
            for step in [1, 2, 0] {
                do { try await Task.sleep(for: .seconds(1.25)) } catch { return }
                withAnimation(.spring(duration: 0.38, bounce: 0.1)) { phase = step }
            }
        }
    }
}
