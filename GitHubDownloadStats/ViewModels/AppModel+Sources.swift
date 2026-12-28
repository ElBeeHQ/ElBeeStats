import Foundation
import SwiftData

/// Other places people get a repository (Homebrew), fetched along with its refresh. No timers of their own.
extension AppModel {
    /// A source's figures change slowly, so each is asked for at most once a day.
    nonisolated static let sourceRefreshInterval: TimeInterval = 24 * 3_600

    /// Refreshes `repo`'s linked sources that are due. A failure goes into that source's `lastError` and never
    /// fails the GitHub refresh. Demo mode and tests never go to the network.
    func refreshLinkedSources(for repo: TrackedRepository, now: Date = .now) async {
        guard !AppEnvironment.usesThrowawayState else { return }
        for linked in repo.linkedSources where Self.isDue(lastFetchedAt: linked.lastFetchedAt, now: now) {
            let name = linked.name
            do {
                let reading = try await HomebrewSource(kind: linked.kind).fetch(name: name)
                guard linked.modelContext != nil, !linked.isDeleted else { continue }
                apply(reading, to: linked, at: now)
            } catch {
                guard linked.modelContext != nil, !linked.isDeleted else { continue }
                linked.lastError = error.localizedDescription
            }
        }
        try? context.save()
    }

    /// The repository the link sheet is open for.
    var linkSourceTarget: TrackedRepository? {
        guard let id = linkSourceTargetID, id.entityName == String(describing: TrackedRepository.self) else { return nil }
        return context.registeredModel(for: id)
    }

    func showLinkSourceSheet(for repo: TrackedRepository) {
        linkSourceTargetID = repo.persistentModelID
    }

    nonisolated static func isDue(lastFetchedAt: Date?, now: Date) -> Bool {
        guard let lastFetchedAt else { return true }
        return now.timeIntervalSince(lastFetchedAt) >= sourceRefreshInterval
    }

    private func apply(_ reading: SourceReading, to linked: LinkedSource, at now: Date) {
        linked.counts = reading.counts
        linked.downloadURL = reading.downloadURL
        linked.lastFetchedAt = now
        linked.lastError = nil
    }

    /// Checks the name with Homebrew first, so only a real cask or formula is added. Returns a message to show when
    /// it couldn't be linked, nil when it was.
    @discardableResult
    func linkSource(kind: LinkedSourceKind, name rawName: String, to repo: TrackedRepository) async -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if repo.linkedSources.contains(where: { $0.kind == kind && $0.name == name }) {
            return "\(repo.name) is already linked to the \(kind.title.lowercased()) \(name)."
        }
        guard !AppEnvironment.usesThrowawayState else { return "Linking isn’t available in this copy of ElBee Stats." }
        do {
            let reading = try await HomebrewSource(kind: kind).fetch(name: name)
            guard repo.modelContext != nil, !repo.isDeleted else { return nil }
            let linked = LinkedSource(kind: kind, name: name)
            context.insert(linked)
            linked.repository = repo
            apply(reading, to: linked, at: .now)
            try context.save()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func unlinkSource(_ linked: LinkedSource) {
        context.delete(linked)
        try? context.save()
    }
}
