import SwiftUI

/// In Downloads: how many people got it from GitHub and from Homebrew, when the repository has linked sources,
/// otherwise a small button to link one.
struct SourcesSection: View {
    let repository: TrackedRepository
    let range: StatsRange
    @Environment(AppModel.self) private var model

    var body: some View {
        if repository.linkedSources.isEmpty {
            HStack {
                Button { model.showLinkSourceSheet(for: repository) } label: {
                    Label("Add Homebrew Installs…", systemImage: "link")
                }
                Text("If people can also install this with Homebrew, see both together.").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
        } else {
            SourcesCard(repository: repository, range: range)
        }
    }
}

struct SourcesCard: View {
    let repository: TrackedRepository
    @Environment(AppModel.self) private var model
    let range: StatsRange
    /// Homebrew counts only 30, 90 and 365 days.
    private var window: SourceWindow {
        switch range {
        case .week, .month: .days30
        case .quarter: .days90
        case .year, .all: .days365
        }
    }

    private var comparison: SourceComparison { SourceComparison.make(window: window, repository: repository) }

    var body: some View {
        let comparison = comparison
        ChartCard(title: "GitHub and Homebrew together", systemImage: "square.stack.3d.up",
                  takeaway: comparison.everyWay.map { Takeaway("People got it \(comparison.githubIsPartial ? "at least " : "")\($0.formatted()) times in the last \(window.days) days.", everyWayDetail(comparison)) },
                  explanation: range.days == window.days ? nil : "Homebrew counts only the last 30, 90 or 365 days, so this covers \(window.days) days.") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    githubRow(comparison)
                    ForEach(repository.linkedSources.sorted { $0.addedAt < $1.addedAt }) { linked in
                        sourceRow(linked, figure: comparison.sources.first { $0.title == linked.displayTitle })
                    }
                }

                menu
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
            Text("Change…")
        }
        .fixedSize()
        .help("Link another source, or unlink one")
    }

    private func githubRow(_ comparison: SourceComparison) -> some View {
        row(title: "GitHub", systemImage: "arrow.down.circle.fill", value: comparison.githubDownloads.map { $0.formatted() } ?? "—") {
            if comparison.githubDownloads == nil {
                note("Needs at least two refreshes before ElBee Stats can say how many downloads there were.")
            } else if comparison.githubIsPartial, let since = comparison.githubSince {
                note("Only since \(since.formatted(date: .abbreviated, time: .omitted)), when ElBee Stats started saving history, so it covers less than \(window.days) days.")
            }
        }
    }

    private func sourceRow(_ linked: LinkedSource, figure: SourceComparison.Figure?) -> some View {
        row(title: linked.displayTitle, systemImage: "shippingbox.fill", value: figure?.installs.map { $0.formatted() } ?? "—") {
            if let error = linked.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Color.statusWarning)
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

    private func everyWayDetail(_ comparison: SourceComparison) -> String? {
        guard let github = comparison.githubDownloads else { return nil }
        let added = comparison.addedInstalls
        return added > 0 ? "\(github.formatted()) from GitHub and \(added.formatted()) from Homebrew."
            : "Homebrew’s installs are already in GitHub’s count, so they aren’t added twice."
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
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                    .foregroundStyle(Color.statusFailure).font(.callout).fixedSize(horizontal: false, vertical: true)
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
