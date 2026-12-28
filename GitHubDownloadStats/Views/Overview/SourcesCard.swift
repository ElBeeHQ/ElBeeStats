import SwiftUI

/// In the Overview, after the headline figures: a "Downloads by Source" card when the repository has linked sources,
/// otherwise a small button to link one.
struct SourcesSection: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model

    var body: some View {
        if repository.linkedSources.isEmpty {
            HStack {
                Button { model.showLinkSourceSheet(for: repository) } label: {
                    Label("Link a Homebrew cask or formula…", systemImage: "link")
                }
                .controlSize(.small)
                .help("Show Homebrew installs beside GitHub downloads.")
                Spacer()
            }
        } else {
            SourcesCard(repository: repository)
        }
    }
}

struct SourcesCard: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model
    @State private var window: SourceWindow = .days30

    private var comparison: SourceComparison { SourceComparison.make(window: window, repository: repository) }

    var body: some View {
        let comparison = comparison
        ChartCard(title: "Downloads by Source", subtitle: "GitHub downloads and Homebrew installs over the same days",
                  systemImage: "square.stack.3d.up") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    BrandSegmentedPicker("Period", selection: $window, options: SourceWindow.allCases) { Text("\($0.days) days") }
                        .frame(maxWidth: 300)
                    Spacer()
                    menu
                }

                VStack(alignment: .leading, spacing: 12) {
                    githubRow(comparison)
                    ForEach(repository.linkedSources.sorted { $0.addedAt < $1.addedAt }) { linked in
                        sourceRow(linked, figure: comparison.sources.first { $0.title == linked.displayTitle })
                    }
                }

                Divider()
                everyWayRow(comparison)

                Text("Homebrew shows installs for the last \(window.days) days only, and ElBee Stats doesn’t keep older ones. GitHub’s figure comes from the snapshots taken at each refresh.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var menu: some View {
        Menu {
            Button { model.showLinkSourceSheet(for: repository) } label: { Label("Link Another…", systemImage: "link") }
            Divider()
            ForEach(repository.linkedSources.sorted { $0.addedAt < $1.addedAt }) { linked in
                Button(role: .destructive) { model.unlinkSource(linked) } label: { Text("Unlink \(linked.displayTitle)") }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Link another source, or unlink one")
    }

    private func githubRow(_ comparison: SourceComparison) -> some View {
        row(title: "GitHub", systemImage: "arrow.down.circle.fill", value: comparison.githubDownloads.map { $0.formatted() } ?? "—") {
            if comparison.githubDownloads == nil {
                note("Needs at least two refreshes before ElBee Stats can say how many downloads there were.")
            } else if comparison.githubIsPartial, let since = comparison.githubSince {
                note("Only since \(since.formatted(date: .abbreviated, time: .omitted)), when ElBee Stats started taking snapshots, so it covers less than \(window.days) days.")
            }
        }
    }

    private func sourceRow(_ linked: LinkedSource, figure: SourceComparison.Figure?) -> some View {
        row(title: linked.displayTitle, systemImage: "shippingbox.fill", value: figure?.installs.map { $0.formatted() } ?? "—") {
            if let error = linked.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
            if linked.isIncludedInGitHub {
                note("Already counted in GitHub downloads: the cask downloads the release file")
            } else if figure?.installs == nil {
                note(linked.lastFetchedAt == nil ? "Not fetched yet. It’s fetched with the next refresh." : "Homebrew has no figure for this period.")
            }
            if let fetched = linked.lastFetchedAt {
                note("Installs in the last \(window.days) days, as of \(fetched.formatted(date: .abbreviated, time: .shortened))")
            }
        }
    }

    private func everyWayRow(_ comparison: SourceComparison) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Every way people get it").font(.subheadline.weight(.semibold))
                Spacer()
                Text(comparison.everyWay.map { $0.formatted() } ?? "—")
                    .font(.title3.weight(.semibold).monospacedDigit())
            }
            if let github = comparison.githubDownloads {
                let added = comparison.addedInstalls
                Text(added > 0
                     ? "\(github.formatted()) from GitHub + \(added.formatted()) from Homebrew"
                     : "\(github.formatted()) from GitHub. Homebrew adds nothing on top, as its installs are already in GitHub’s count.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row<Notes: View>(title: String, systemImage: String, value: String,
                                  @ViewBuilder notes: () -> Notes) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: systemImage).foregroundStyle(.primary)
                    .labelStyle(AccentIconLabelStyle())
                Spacer()
                Text(value).font(.title3.weight(.semibold).monospacedDigit())
            }
            notes()
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct AccentIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(Color.brandAccentText)
            configuration.title
        }
    }
}

/// Link a Homebrew cask or formula to a repository.
struct LinkSourceSheet: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kind: LinkedSourceKind = .homebrewCask
    @State private var name = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "shippingbox.fill").font(.system(size: 30)).foregroundStyle(Color.brandAccentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Link Homebrew").font(.title3.bold())
                    Text("Install counts from Homebrew’s public analytics at formulae.brew.sh, for the last 30, 90 and 365 days.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            BrandSegmentedPicker("Kind", selection: $kind, options: LinkedSourceKind.allCases) { Text($0.title) }
                .disabled(isWorking)

            TextField(kind == .homebrewCask ? "Cask name, for example my-app" : "Formula name, for example my-tool", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(link)
                .disabled(isWorking)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Linking to \(repository.fullName). A cask is an app you install with brew install --cask; a formula is a command line tool.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if isWorking { ProgressView().controlSize(.small); Text("Asking Homebrew…").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Link", action: link)
                    .buttonStyle(.accentProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { focused = true }
        .onChange(of: name) { errorMessage = nil }
        .onChange(of: kind) { errorMessage = nil }
    }

    private func link() {
        guard !isWorking, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            if let message = await model.linkSource(kind: kind, name: name, to: repository) {
                errorMessage = message
            } else {
                dismiss()
            }
        }
    }
}
