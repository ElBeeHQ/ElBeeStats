import Foundation
import SwiftData

/// The database as 2.0 stores it, which is also exactly how 1.4 and 1.5 did. Named, so a later version that changes
/// it can say how to move from here. When a model changes: freeze these models in their own version, add the next one
/// to `StatsMigrationPlan`, and test it by opening a store the previous version wrote.
enum StatsSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [TrackedAccount.self, TrackedRepository.self, ReleaseRecord.self, AssetRecord.self, Snapshot.self, ChartNote.self, LinkedSource.self]
    }
}

enum StatsMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [StatsSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

/// Opens the database.
enum StatsStore {
    static var schema: Schema { Schema(versionedSchema: StatsSchemaV1.self) }

    static func configuration(inMemory: Bool = false, url: URL? = nil) -> ModelConfiguration {
        if let url { return ModelConfiguration(schema: schema, url: url) }
        return ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
    }

    static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        do {
            return try ModelContainer(for: schema, migrationPlan: StatsMigrationPlan.self, configurations: configuration)
        } catch {
            // A store from before 1.4 matches no named version, so the plan refuses it. Without the plan, SwiftData
            // adds what's missing by itself, as every update until now relied on.
            return try ModelContainer(for: schema, configurations: configuration)
        }
    }

    /// The database and the two files SQLite keeps beside it.
    static func files(at url: URL) -> [URL] {
        ["", "-wal", "-shm"].map { url.deletingLastPathComponent().appending(path: url.lastPathComponent + $0) }
    }

    /// Renames the database out of the way, so the next launch starts a new one. Nothing is deleted.
    @discardableResult
    static func setAside(at url: URL, now: Date = .now) throws -> URL {
        let stamp = now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let kept = url.deletingLastPathComponent().appending(path: "Set aside \(stamp) \(url.lastPathComponent)")
        for (from, to) in zip(files(at: url), files(at: kept)) where FileManager.default.fileExists(atPath: from.path) {
            try FileManager.default.moveItem(at: from, to: to)
        }
        return kept
    }
}

/// Why the database couldn't be opened, for the recovery window.
struct StoreProblem: Equatable {
    let url: URL
    let message: String
}
