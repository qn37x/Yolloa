import Foundation
#if canImport(os)
import os
#endif
import SwiftData

private enum PersistenceFactoryLog {
    #if canImport(os)
    private static let logger = Logger(subsystem: "com.orbitoa.app", category: "PersistenceFactory")
    #endif

    static func error(_ message: String) {
        #if canImport(os)
        logger.error("\(message, privacy: .public)")
        #endif
    }
}

/// Versioned baseline SwiftData schema for Orbitoa enabling safe future schema migrations.
public enum OrbitoaSchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)

    public static var models: [any PersistentModel.Type] {
        OrbitoaModelContainerFactory.schemaTypes
    }
}

/// Migration plan registered with SwiftData `ModelContainer` to support future schema evolutions.
public enum OrbitoaMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [OrbitoaSchemaV1.self]
    }

    public static var stages: [MigrationStage] {
        []
    }
}

/// Storage tier selected when initializing the SwiftData `ModelContainer`.
public enum OrbitoaModelStorageTier: Equatable, Sendable {
    case appGroup(URL)
    case localSandbox(URL)
    case inMemory
}

/// Factory for configuring the shared SwiftData `ModelContainer` with 3-tier storage fallback.
public enum OrbitoaModelContainerFactory {
    public static let storeFileName = "Orbitoa.store"

    public static var schemaTypes: [any PersistentModel.Type] {
        [
            OrbitoaTask.self,
            SubTask.self,
            TaskList.self,
            RoutineTemplate.self,
            RoutineStep.self,
            FocusSessionRecord.self,
            MoodReflection.self,
            CalendarConnection.self,
            UserProfile.self,
            OrbitoaChatSession.self,
            OrbitoaChatMessage.self
        ]
    }

    /// Creates a `ModelContainer` using the resilient 3-tier storage strategy.
    public static func makeContainer(
        inMemory: Bool = false,
        appGroupIdentifier: String = OrbitoaAppGroup.identifier,
        appGroupContainerURLProvider: (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        },
        applicationSupportDirectoryProvider: () throws -> URL = {
            try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        },
        fileManager: FileManager = .default
    ) throws -> ModelContainer {
        try makeContainerWithTier(
            inMemory: inMemory,
            appGroupIdentifier: appGroupIdentifier,
            appGroupContainerURLProvider: appGroupContainerURLProvider,
            applicationSupportDirectoryProvider: applicationSupportDirectoryProvider,
            fileManager: fileManager
        ).container
    }

    /// Creates a `ModelContainer` and reports the `OrbitoaModelStorageTier` actually used.
    public static func makeContainerWithTier(
        inMemory: Bool = false,
        appGroupIdentifier: String = OrbitoaAppGroup.identifier,
        appGroupContainerURLProvider: (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        },
        applicationSupportDirectoryProvider: () throws -> URL = {
            try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        },
        fileManager: FileManager = .default
    ) throws -> (container: ModelContainer, tier: OrbitoaModelStorageTier) {
        let schema = Schema(versionedSchema: OrbitoaSchemaV1.self)
        if inMemory {
            return try makeInMemoryContainer(schema: schema)
        }

        if let groupBaseURL = appGroupContainerURLProvider(appGroupIdentifier) {
            let groupSupportDir = groupBaseURL
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
            do {
                let result = try makePersistentContainer(
                    schema: schema,
                    in: groupSupportDir,
                    fileManager: fileManager
                )
                return (result.container, .appGroup(result.storeURL))
            } catch {
                PersistenceFactoryLog.error(
                    "App Group SwiftData store initialization failed: \(error.localizedDescription)"
                )
            }
        }

        do {
            let appSupportDir = try applicationSupportDirectoryProvider()
            let localStoreDir = appSupportDir.appendingPathComponent("Orbitoa", isDirectory: true)
            let result = try makePersistentContainer(
                schema: schema,
                in: localStoreDir,
                fileManager: fileManager
            )
            return (result.container, .localSandbox(result.storeURL))
        } catch {
            PersistenceFactoryLog.error(
                "Local sandbox SwiftData store init failed; using in-memory: \(error.localizedDescription)"
            )
        }

        return try makeInMemoryContainer(schema: schema)
    }

    private static func makePersistentContainer(
        schema: Schema,
        in directoryURL: URL,
        fileManager: FileManager
    ) throws -> (container: ModelContainer, storeURL: URL) {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let storeURL = directoryURL.appendingPathComponent(storeFileName)
        let configuration = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: OrbitoaMigrationPlan.self,
            configurations: configuration
        )
        return (container, storeURL)
    }

    private static func makeInMemoryContainer(
        schema: Schema
    ) throws -> (container: ModelContainer, tier: OrbitoaModelStorageTier) {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: OrbitoaMigrationPlan.self,
            configurations: configuration
        )
        return (container, .inMemory)
    }
}