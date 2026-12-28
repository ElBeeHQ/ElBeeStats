import Foundation
import SwiftData

/// Removing a repository or an account, with Undo. What's removed is kept in memory (as a backup of just that part)
/// until the app quits, because GitHub can't give its history back.
extension AppModel {
    struct Removal: Identifiable, Equatable {
        let id = UUID()
        /// "media-player" or "@example-org".
        let title: String
        let document: BackupDocument
    }

    func remove(_ repo: TrackedRepository, undoManager: UndoManager? = nil) {
        let removal = Removal(title: repo.name, document: BackupDocument(createdAt: .now, accounts: [], repositories: [BackupService.entry(repo)]))
        if selectedRepositoryID == repo.persistentModelID { selectedRepositoryID = nil }
        // Remember the removal so the next account check doesn't bring it back.
        if let account = repo.account, !account.excludedRepoNames.contains(where: { $0.caseInsensitiveCompare(repo.name) == .orderedSame }) {
            account.excludedRepoNames.append(repo.name)
        }
        context.delete(repo)
        try? context.save()
        offerUndo(removal, undoManager: undoManager)
    }

    /// Stops following an account; optionally removes its repositories and their history.
    func removeAccount(_ account: TrackedAccount, keepRepositories: Bool, undoManager: UndoManager? = nil) {
        let removal = Removal(title: "@\(account.login)",
                              document: BackupDocument(createdAt: .now, accounts: [BackupService.entry(account)],
                                                       repositories: account.repositories.map { BackupService.entry($0) }))
        if selectedRepositoryID == account.persistentModelID { selectedRepositoryID = nil }
        if !keepRepositories {
            for repo in account.repositories {
                if selectedRepositoryID == repo.persistentModelID { selectedRepositoryID = nil }
                context.delete(repo)
            }
        }
        context.delete(account)
        try? context.save()
        offerUndo(removal, undoManager: undoManager)
    }

    private func offerUndo(_ removal: Removal, undoManager: UndoManager?) {
        pendingRemovals.append(removal)
        lastRemoval = removal
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.undo(removal) }
        }
        undoManager?.setActionName("Remove \(removal.title)")
    }

    /// Puts back what `removal` took away. Does nothing the second time (the banner's button and ⌘Z do the same).
    func undo(_ removal: Removal) {
        guard let index = pendingRemovals.firstIndex(of: removal) else { return }
        do {
            try BackupService.restore(removal.document, into: context)
            pendingRemovals.remove(at: index)
            if lastRemoval == removal { lastRemoval = nil }
            recomputeCountedTotals()
            if let name = removal.document.repositories.first?.fullName, removal.document.accounts.isEmpty {
                selectedRepositoryID = (try? context.fetch(FetchDescriptor<TrackedRepository>()))?
                    .first { $0.fullName == name }?.persistentModelID
            }
        } catch {
            alert = AppAlert(title: "Couldn’t bring back \(removal.title)", message: error.localizedDescription)
        }
    }
}

/// Something that stopped an action the person asked for, when there's no better place on the page to say it.
struct AppAlert: Equatable {
    let title: String
    let message: String
}
