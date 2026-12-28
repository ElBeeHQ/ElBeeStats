import SwiftData
import SwiftUI

/// Compact summary shown from the menu bar icon.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \TrackedRepository.addedAt) private var repositories: [TrackedRepository]

    private struct Row: Identifiable {
        let repo: TrackedRepository
        let total: Int
        let today: Int?
        let week: Int?
        var id: PersistentIdentifier { repo.persistentModelID }
    }

    var body: some View {
        let rows = repositories.map { repo -> Row in
            let m = RepositoryMetrics(repository: repo)
            return Row(repo: repo, total: m.totalDownloads, today: m.delta24h?.value, week: m.delta7d?.value)
        }
        let total = rows.reduce(0) { $0 + $1.total }
        let today = rows.compactMap(\.today).reduce(0, +)
        let week = rows.compactMap(\.week).reduce(0, +)
        let hasHistory = rows.contains { $0.week != nil }
        let top = rows.filter { ($0.week ?? 0) > 0 }.sorted { ($0.week ?? 0) > ($1.week ?? 0) }.prefix(5)
        let refreshing = !model.refreshingIDs.isEmpty
        let lastRefresh = repositories.compactMap(\.lastRefreshedAt).max()

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                BrandLockup(size: 15)
                Spacer()
                Button {
                    Task { await model.userRefreshAll() }
                } label: {
                    if refreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .buttonStyle(.borderless)
                .disabled(refreshing || repositories.isEmpty)
                .help("Refresh all repositories").accessibilityLabel("Refresh all repositories")
            }

            HStack(spacing: 8) {
                tile("Last 24 hours", hasHistory ? today.signedFormatted : "—", tint: .primary)
                tile("Last 7 days", hasHistory ? week.signedFormatted : "—", tint: .primary)
                tile("Total", total.compactFormatted, tint: .primary)
            }

            if let change = model.lastRefreshChange {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: change.hasChanges ? "arrow.up.circle.fill" : "checkmark.circle")
                        .foregroundStyle(change.hasChanges ? Color.statusRise : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(change.wrappingSummary).font(.callout.weight(.medium).monospacedDigit())
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Since the last refresh · \(change.finishedAt, format: .relative(presentation: .named))")
                            .font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .help("Since the previous refresh of \(change.scope)")
                .transition(.opacity)
            }

            if repositories.isEmpty {
                Text("Add a repository or an account to see how it’s doing.").font(.callout).foregroundStyle(.secondary)
                Button("Add…") { model.isShowingAddSheet = true; openMain() }
            } else if top.isEmpty {
                Text(hasHistory ? "No downloads in the last 7 days." : "Changes appear after the next refresh.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Most downloaded this week").font(.callout).foregroundStyle(.secondary)
                    ForEach(Array(top)) { row in
                        Button {
                            model.selectedRepositoryID = row.repo.persistentModelID
                            model.detailTab = .overview
                            openMain()
                        } label: {
                            HStack {
                                Text(row.repo.name).lineLimit(1)
                                Spacer()
                                if let new = model.lastRefreshChange?.change(for: row.repo)?.downloads, new > 0 {
                                    // Neutral, and says "new", so it doesn't read as part of the week's green figure.
                                    Text("\(new.signedFormatted) new")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.quaternary, in: Capsule())
                                        .help("\(new.signedFormatted) downloads since the last refresh")
                                        .accessibilityLabel("\(new.formatted()) new since the last refresh")
                                }
                                Text((row.week ?? 0).signedFormatted).monospacedDigit().foregroundStyle(Color.statusRise)
                                    .accessibilityLabel("\((row.week ?? 0).formatted()) this week")
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            HStack(spacing: 6) {
                if let lastRefresh {
                    Text("Updated \(lastRefresh, format: .relative(presentation: .named))")
                } else {
                    Text("Not refreshed yet")
                }
                Spacer()
                RateLimitIndicator()
            }
            .font(.caption).foregroundStyle(.secondary)

            HStack {
                Button("Open ElBee Stats") { openMain() }
                    .buttonStyle(.accentProminent)
                    .keyboardShortcut(.defaultAction)
                Spacer()
                Button {
                    open { openSettings() }
                } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .help("Settings").accessibilityLabel("Settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.borderless)
                    .help("Quit ElBee Stats").accessibilityLabel("Quit ElBee Stats")
            }
        }
        .padding(14)
        .frame(width: 320)
        .animation(.easeOut(duration: 0.6), value: model.lastRefreshChange?.id)
        .onAppear { model.openMainWindow = { openWindow(id: "main") } }
    }

    private func openMain() {
        open { openWindow(id: "main") }
    }

    /// Closes this panel first: it stays open over the window otherwise, because it closes by itself only when another
    /// app or the icon is clicked.
    private func open(_ window: () -> Void) {
        dismiss()
        DockIcon.open(window)
    }

    private func tile(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
