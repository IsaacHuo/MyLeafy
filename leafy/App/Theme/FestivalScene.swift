import SwiftUI

private struct FestivalMotion<Content: View>: View {
    let enabled: Bool
    @ViewBuilder let content: (TimeInterval?) -> Content
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        Group {
            if enabled && phase == .active && !reduce && !lowPower {
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                    content(context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                content(nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

struct FestivalScene: View {
    let appearance: FestivalAppearance
    let visible: Bool
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let options = appearance.options
            ZStack(alignment: .top) {
                Color(uiColor: .systemBackground)
                if let image, options.photo != nil {
                    Image(uiImage: image).resizable()
                        .aspectRatio(contentMode: options.fill ? .fill : .fit)
                        .frame(width: size.width, height: size.height)
                        .blur(radius: options.blur).opacity(options.opacity)
                } else {
                    Image(appearance.theme.asset + "Scene").resizable().scaledToFill()
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                }
                if options.decorations {
                    Image(appearance.theme.asset + "Decoration").resizable().scaledToFit()
                        .frame(maxWidth: 540)
                }
                FestivalMotion(enabled: visible && options.motion) { time in
                    if let time {
                        Canvas { context, bounds in
                            drawParticles(&context, bounds: bounds, time: time)
                        }
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: appearance.options.photo) {
            image = nil
            guard let name = appearance.options.photo else { return }
            let loaded = await TimetableBackgroundStore.image(filename: name)
            if !Task.isCancelled { image = loaded }
        }
    }

    private func drawParticles(_ context: inout GraphicsContext, bounds: CGSize, time: Double) {
        let snow = appearance.theme == .christmas
        let tint: Color = snow ? .white : (scheme == .dark ? .orange : .red)
        for index in 0 ..< (snow ? 36 : 19) {
            let seed = Double(index)
            let progress = (time / (13 + seed.truncatingRemainder(dividingBy: 9)) + seed * 0.373)
                .truncatingRemainder(dividingBy: 1)
            let x = (seed * 0.618).truncatingRemainder(dividingBy: 1) * bounds.width + 14 * sin(seed + time * 0.7)
            let radius = (snow ? 1.5 : 2.5) + seed.truncatingRemainder(dividingBy: 3) * 0.75
            var particle = context
            particle.translateBy(x: x, y: progress * (bounds.height + 20) - 10)
            particle.rotate(by: .radians(time * 0.8 + seed))
            let rect = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * (snow ? 2 : 0.98))
            particle.fill(Path(ellipseIn: rect), with: .color(tint.opacity(snow ? 0.8 : 0.38)))
        }
    }
}

struct FestivalCharm: View {
    let appearance: FestivalAppearance
    let visible: Bool
    @State private var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Button {
            withAnimation(reduce || !appearance.options.motion ? nil : .spring(duration: 0.38)) { lit.toggle() }
        } label: {
            FestivalMotion(enabled: visible && appearance.options.motion) { time in
                Image(appearance.theme.asset + "Emblem").resizable().scaledToFit()
                    .frame(width: 42, height: 42)
                    .rotationEffect(.degrees(time.map { sin($0 * 1.8) * 6 } ?? 0), anchor: .top)
                    .shadow(color: .orange.opacity(lit ? 0.9 : 0), radius: 7)
                    .overlay(alignment: .topTrailing) {
                        if lit { Image(systemName: "sparkles").foregroundStyle(.yellow) }
                    }
                    .scaleEffect(lit ? 1.12 : 1)
            }
            .frame(width: 48, height: 50)
        }
        .buttonStyle(.plain).accessibilityLabel(lit ? Text("熄灭挂饰") : Text("点亮挂饰"))
    }
}

struct FestivalBanner: View {
    let appearance: FestivalAppearance
    let visible: Bool
    var body: some View {
        Image(appearance.theme.asset + "Decoration").resizable().scaledToFit()
            .overlay { FestivalCharm(appearance: appearance, visible: visible) }
            .accessibilityElement(children: .contain)
    }
}
