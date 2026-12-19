import Foundation
#if canImport(os)
import os
#endif
import SwiftData

/// Structured logger for SwiftData persistence failures across features and stores.
public enum OrbitoaPersistenceLog {
    #if canImport(os)
    private static let logger = Logger(subsystem: "com.orbitoa.app", category: "Persistence")
    #endif

    public static func error(_ message: String) {
        #if canImport(os)
        logger.error("\(message, privacy: .public)")
        #endif
    }
}

public extension ModelContext {
    /// Saves pending SwiftData changes and logs any error via `OrbitoaPersistenceLog` instead of failing silently.
    @discardableResult
    func orbitoaSave(operation: String) -> Bool {
        do {
            try save()
            return true
        } catch {
            OrbitoaPersistenceLog.error(
                "SwiftData save failed during \(operation): \(error.localizedDescription)"
            )
            return false
        }
    }
}
