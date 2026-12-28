import SwiftUI

/// Floating summary shown after a refresh of several repositories the person started (Refresh All or an account):
/// how many downloads, stars, forks and releases arrived since the previous refresh. Each repository's own change
/// is the "+N" under its count in the sidebar (`RefreshDeltaLabel`). Hides itself after a while, or with ✕.
struct RefreshChangeBanner: View {
    @Environment(AppModel.self) private var model
    @State private var isHovering = false
    /// Hidden here only; the menu bar keeps showing the last result.
    @State private var hiddenID: UUID?

    private static let visibleFor: Duration = .seconds(20)

    var body: some View {
        if let change = model.lastRefreshChange, change.coversSeveral, change.id != hiddenID {
            HStack(spacing: 10) {
                Image(systemName: change.hasChanges ? "arrow.up.circle.fill" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(change.hasChanges ? Color.statusRise : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Since the last refresh of \(change.scope)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(change.summary)
                        .font(.callout.weight(.semibold).monospacedDigit())
                }
                Button { dismiss(change) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Dismiss")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.separator))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.bottom, 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onHover { isHovering = $0 }
            .accessibilityElement(children: .combine)
            .task(id: change.id) {
                // Stays up while the pointer is over it, so it can be read.
                repeat { try? await Task.sleep(for: Self.visibleFor) } while isHovering && !Task.isCancelled
                guard !Task.isCancelled else { return }
                dismiss(change)
            }
        }
    }

    private func dismiss(_ change: RefreshChange) {
        withAnimation { hiddenID = change.id }
    }
}

/// The small green "+50" under a sidebar count (or beside a menu bar row): new downloads in the last refresh the
/// person started. Shown until the next refresh replaces it or an hour passes, then it fades out.
struct RefreshDeltaLabel: View {
    let downloads: Int
    var font: Font = .caption2.weight(.semibold)
    /// Increased on a selected sidebar row, where green on the accent colour is hard to read.
    @Environment(\.backgroundProminence) private var prominence

    private var style: AnyShapeStyle {
        guard prominence == .increased else { return AnyShapeStyle(Color.statusRise) }
        // Dark on ElBee's amber, white on a dark accent the person chose.
        return Color.accentWantsDarkText ? AnyShapeStyle(Color.brandOnAccent) : AnyShapeStyle(.white)
    }

    var body: some View {
        Text(downloads.signedFormatted)
            .font(font.monospacedDigit())
            .foregroundStyle(style)
            .transition(.opacity)
    }
}

extension RefreshChange.RepoChange {
    /// Tooltip text: "Since the last refresh (2 minutes ago): +50 downloads · +2 stars".
    func helpText(finishedAt: Date) -> String {
        "Since the last refresh (\(finishedAt.formatted(.relative(presentation: .named)))): \(summary)"
    }
}
