import SwiftData
import SwiftUI

/// Settings › History: the repository the history Action saves daily snapshots to, and importing them.
struct HistorySettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKeys.historyRepository) private var repository = ""
    @AppStorage(SettingsKeys.historyAutoImport) private var autoImport = true
    @AppStorage(SettingsKeys.lastHistoryImportResult) private var lastResult = ""
    @Query(sort: \TrackedRepository.fullName) private var tracked: [TrackedRepository]
    @State private var draft = ""
    @State private var isImporting = false
    @State private var copied: String?

    /// Re-read whenever `lastResult` changes (both are written by the same import).
    private var lastImportAt: Date? { UserDefaults.standard.object(forKey: SettingsKeys.lastHistoryImportAt) as? Date }

    var body: some View {
        Form {
            Section {
                TextField("History repository", text: $draft, prompt: Text("owner/name"))
                    .onSubmit(save)
                    .onAppear { draft = repository }
                    .onChange(of: draft) { _, _ in copied = nil }
            } footer: {
                Text("A repository of your own (private is fine) where a daily GitHub Action saves your repositories’ download counts, stars and traffic. ElBee Stats adds those snapshots to its history, so there are no gaps while your Mac is asleep or the app is closed. It never changes the snapshots it took itself. Private history repositories need your token in Settings › GitHub to have Contents: Read-only on them.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Import automatically", isOn: $autoImport)
            } footer: {
                Text("Checks for new snapshot files when ElBee Stats opens and then at most every 6 hours. Each check costs one request, plus one for each new file.")
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Last import") {
                    if let lastImportAt {
                        Text(lastImportAt, format: .relative(presentation: .named))
                    } else {
                        Text("Never").foregroundStyle(.secondary)
                    }
                }
                if !lastResult.isEmpty {
                    Text(lastResult)
                        .font(.callout)
                        .foregroundStyle(lastResult.hasPrefix("Failed") ? .orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Import Now") { importNow() }
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || isImporting)
                    if isImporting { ProgressView().controlSize(.small) }
                }
            } footer: {
                Text("Reads snapshot files ElBee Stats hasn’t read yet. A file within 30 minutes of a snapshot it already has is skipped, so nothing is added twice.")
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Copy Workflow") { copy(HistoryActionFiles.workflow, as: "workflow") }
                    Button("Copy Repository List") {
                        copy(HistoryActionFiles.repositoryList(tracked.map(\.fullName)), as: "list")
                    }
                    if let copied { Text(copied == "workflow" ? "Workflow copied" : "List copied").foregroundStyle(.secondary) }
                }
            } header: {
                Text("Set up the Action")
            } footer: {
                Text("In your history repository, paste the workflow as .github/workflows/elbee-stats-snapshot.yml and the list as elbee-stats.json. For traffic and private repositories, add a fine-grained token with Administration: Read-only and Contents: Read-only as the secret ELBEE_STATS_TOKEN. Then run the workflow once from the Actions tab.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // Tall enough for all four sections, so Copy Workflow and Copy Repository List show without scrolling.
        .frame(height: 640)
        // Closing Settings or switching tab keeps what was typed, as if Return had been pressed.
        .onDisappear(perform: save)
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
        }
    }

    private func copy(_ text: String, as what: String) {
        Clipboard.copy(text)
        copied = what
    }
}
