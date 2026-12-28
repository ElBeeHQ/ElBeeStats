import SwiftData
import SwiftUI

/// Settings › Data: keeping a copy of everything saved, and filling gaps in it from a daily GitHub Action.
struct DataSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKeys.historyRepository) private var repository = ""
    @AppStorage(SettingsKeys.historyAutoImport) private var autoImport = true
    @AppStorage(SettingsKeys.lastHistoryImportResult) private var lastResult = ""
    @AppStorage(SettingsKeys.lastBackupAt) private var lastBackupAt = 0.0
    @Query(sort: \TrackedRepository.fullName) private var tracked: [TrackedRepository]
    @State private var draft = ""
    @State private var isImporting = false
    @State private var isShowingSteps = false
    @State private var copied: String?
    @State private var snapshotCount = 0
    @State private var cleanUpResult: String?
    @State private var backupMessage: (text: String, isError: Bool)?

    /// Re-read whenever `lastResult` changes (both are written by the same import).
    private var lastImportAt: Date? { UserDefaults.standard.object(forKey: SettingsKeys.lastHistoryImportAt) as? Date }

    var body: some View {
        Form {
            Section {
                LabeledContent("Last backup") {
                    if lastBackupAt > 0 {
                        Text(Date(timeIntervalSinceReferenceDate: lastBackupAt), format: .relative(presentation: .named))
                    } else {
                        Text("Never").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button("Back Up…", action: backUp).disabled(tracked.isEmpty)
                    Button("Restore…", action: restore)
                }
                if let backupMessage {
                    if backupMessage.isError {
                        Label(backupMessage.text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.statusFailure)
                    } else {
                        Text(backupMessage.text).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Backup")
            } footer: {
                SettingHelp("One file with your repositories, history and notes. Restoring adds what’s missing and never removes anything.",
                            more: "GitHub doesn’t keep a history of downloads, so if this Mac’s copy is lost, it can’t be downloaded again.\n\nYour settings and GitHub token aren’t in the file. The names and figures of any private repositories you track are, so keep it somewhere safe.")
            }

            Section {
                LabeledContent("Saved history", value: "\(snapshotCount.formatted()) \(snapshotCount == 1 ? "point" : "points") in time")
                HStack {
                    Button("Tidy Up Now") {
                        let removed = model.compactSnapshots()
                        snapshotCount = model.snapshotCount
                        cleanUpResult = removed == 0 ? "Nothing to tidy." : "Removed \(Takeaway.count(removed, "point")) you won’t miss."
                    }
                    if let cleanUpResult { Text(cleanUpResult).foregroundStyle(.secondary) }
                }
            } header: {
                Text("On this Mac")
            } footer: {
                SettingHelp("ElBee Stats tidies older history by itself.",
                            more: "It keeps every refresh from the last 7 days, one an hour for 90 days, and one a day after that. Charts look the same, and the database stays small.")
            }

            Section {
                TextField("Your history repository", text: $draft, prompt: Text("owner/name"))
                    .onSubmit(save)
                    .onAppear { draft = repository }
                    .onChange(of: draft) { _, _ in copied = nil }
                Toggle("Fetch from it automatically", isOn: $autoImport)
                HStack {
                    Button("Fetch Now") { importNow() }
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || isImporting)
                    if isImporting { ProgressView().controlSize(.small) }
                    Spacer()
                    if let lastImportAt {
                        Text("Last fetched \(lastImportAt, format: .relative(presentation: .named))").foregroundStyle(.secondary)
                    }
                }
                if !lastResult.isEmpty {
                    let failed = lastResult.hasPrefix("Failed")
                    Text(lastResult)
                        .foregroundStyle(failed ? Color.statusWarning : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                DisclosureGroup("How to set this up", isExpanded: $isShowingSteps) { steps }
            } header: {
                Text("Save figures while your Mac is asleep")
            } footer: {
                SettingHelp("A free daily job on GitHub saves the figures, and ElBee Stats fills in the days it missed.",
                            more: "The job runs in a repository of your own, which can be private. ElBee Stats looks for new files when it opens and then every 6 hours at most. It never changes the history it saved itself, and nothing is added twice.\n\nFor a private history repository, your token needs the Contents permission on it, read-only.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 640)
        .onAppear { snapshotCount = model.snapshotCount }
        // Closing Settings or switching tab keeps what was typed, as if Return had been pressed.
        .onDisappear(perform: save)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("1. On GitHub, make a new repository. Private is fine.")
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("2. In it, add a file called:")
                path(".github/workflows/elbee-stats-snapshot.yml")
                copyButton("Copy What Goes In It", HistoryActionFiles.workflow, as: "workflow")
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("3. Add a second file, with the repositories you track:")
                path("elbee-stats.json")
                copyButton("Copy the List", HistoryActionFiles.repositoryList(tracked.map(\.fullName)), as: "list")
            }
            Text("4. For visitors and private repositories, add a token to that repository as a secret called ELBEE_STATS_TOKEN. It needs the Administration and Contents permissions, read-only. Skip this for public download counts.")
            Text("5. Open its Actions tab and run the job once. Then type the repository’s name above.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Space.s)
    }

    private func path(_ name: String) -> some View {
        Text(name).font(.callout.monospaced()).textSelection(.enabled)
    }

    private func copyButton(_ title: String, _ text: String, as what: String) -> some View {
        Button(copied == what ? "Copied" : title) {
            Clipboard.copy(text)
            copied = what
        }
    }

    private func backUp() {
        do {
            guard try BackupService.save(from: model.context) else { return }
            lastBackupAt = Date.now.timeIntervalSinceReferenceDate
            backupMessage = ("Backed up.", false)
        } catch {
            backupMessage = ("The backup couldn’t be saved. \(error.localizedDescription)", true)
        }
    }

    private func restore() {
        do {
            guard let summary = try BackupService.chooseAndRestore(into: model.context) else { return }
            model.recomputeCountedTotals()
            snapshotCount = model.snapshotCount
            backupMessage = (summary.text, false)
        } catch {
            backupMessage = (error.localizedDescription, true)
        }
    }

    private func save() {
        repository = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func importNow() {
        save()
        isImporting = true
        Task {
            do { try await model.importHistory() } catch { lastResult = "Failed: \(error.localizedDescription)" }
            isImporting = false
            snapshotCount = model.snapshotCount
        }
    }
}
