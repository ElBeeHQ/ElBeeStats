import AppKit
import SwiftUI

/// Shown instead of the app when its database can't be opened. Nothing is deleted from here: the file can be kept
/// aside, so the app starts fresh and a backup can be restored.
struct StoreRecoveryView: View {
    let problem: StoreProblem
    @State private var confirming = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Label("ElBee Stats can’t open its saved data", systemImage: "externaldrive.badge.exclamationmark")
                .font(.title2.bold())
            Text("Nothing has been deleted. The file with your repositories and their history is still on this Mac, but it can’t be read. This can happen after a sudden shutdown, or after going back to an older version of the app.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: Space.s) {
                Text("What you can do").font(.headline)
                Text("1. Quit, restart your Mac and open ElBee Stats again.")
                Text("2. If you went back to an older version, install the newest one.")
                Text("3. If neither helps, start again with an empty database. The old file is kept beside it, and you can restore a backup in Settings › Data.")
            }
            .fixedSize(horizontal: false, vertical: true)

            DisclosureGroup("What went wrong") {
                Text(problem.message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.statusFailure)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([problem.url]) }
                Button("Start Again…") { confirming = true }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.accentProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 560)
        .confirmationDialog("Start again with an empty database?", isPresented: $confirming) {
            Button("Set the Old File Aside and Quit") {
                do {
                    try StatsStore.setAside(at: problem.url)
                    NSApp.terminate(nil)
                } catch {
                    failure = "The old file couldn’t be moved. \(error.localizedDescription)"
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The old file is renamed, not deleted. Open ElBee Stats again to add your repositories or restore a backup.")
        }
    }
}
