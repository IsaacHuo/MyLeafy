import SwiftUI

struct SyncIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var rotating = false
    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath")
            .rotationEffect(.degrees(rotating && !reduced ? 360 : 0))
            .animation(reduced ? nil : .linear(duration: 1.2).repeatForever(autoreverses: false), value: rotating)
            .onAppear { rotating = true }
            .accessibilityLabel("正在同步")
    }
}

struct PublishedNotice: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var confirmed = false
    var body: some View {
        Label("帖子已发布", systemImage: confirmed || reduced ? "checkmark.circle.fill" : "paperplane.fill")
            .contentTransition(reduced ? .identity : .symbolEffect(.replace))
            .font(.subheadline.bold()).foregroundStyle(AppTheme.accent)
            .padding(.horizontal, 16).padding(.vertical, 10).background(.regularMaterial, in: Capsule())
            .sensoryFeedback(.success, trigger: confirmed)
            .task {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                confirmed = true
                AccessibilityNotification.Announcement("帖子已发布").post()
            }
    }
}

struct AcademicLoadingRows: View {
    let title: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.card) {
            HStack { SyncIndicator(); Text(title).font(.subheadline) }
            ForEach(0 ..< 3) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    Text("课程名称与教学班").font(.headline)
                    Text("时间、地点与课程信息").font(.subheadline)
                }.redacted(reason: .placeholder).frame(maxWidth: .infinity, alignment: .leading)
                    .padding().leafyCardStyle().accessibilityHidden(true)
            }
        }
    }
}
