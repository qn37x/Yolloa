import Foundation
import SwiftData

/// Main-actor SwiftData store managing local Orbitoa AI chat sessions and persisted messages.
@MainActor
public final class ChatHistoryStore {
    public static let defaultSessionTitle = "New Chat"
    public static let maxAutoTitleLength = 44

    private let modelContext: ModelContext

    public init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// Returns all persisted chat sessions sorted newest-updated first.
    public func fetchSessions() -> [OrbitoaChatSession] {
        let descriptor = FetchDescriptor<OrbitoaChatSession>(
            sortBy: [
                SortDescriptor(\OrbitoaChatSession.updatedAt, order: .reverse),
                SortDescriptor(\OrbitoaChatSession.createdAt, order: .reverse)
            ]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    /// Creates and persists a new empty chat session.
    @discardableResult
    public func createSession(
        title: String = defaultSessionTitle,
        at date: Date = Date()
    ) -> OrbitoaChatSession {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmed.isEmpty ? Self.defaultSessionTitle : trimmed
        let session = OrbitoaChatSession(title: resolvedTitle, createdAt: date, updatedAt: date)
        modelContext.insert(session)
        modelContext.orbitoaSave(operation: "ChatHistoryStore")
        return session
    }

    /// Appends a message to `session`, auto-titling from the first user prompt when needed.
    @discardableResult
    public func appendMessage(
        _ message: AICompanionMessage,
        to session: OrbitoaChatSession
    ) -> OrbitoaChatMessage {
        let nextOrder = (session.messages.map(\.sortOrder).max() ?? -1) + 1
        let persisted = message.makePersistedMessage(sortOrder: nextOrder, session: session)
        modelContext.insert(persisted)
        session.messages.append(persisted)
        session.updatedAt = max(session.updatedAt, message.timestamp)

        if message.role == .user && session.title == Self.defaultSessionTitle {
            session.title = Self.autoTitle(from: message.text)
        }
        modelContext.orbitoaSave(operation: "ChatHistoryStore")
        return persisted
    }

    /// Updates persisted content and proposal/action metadata for an existing message in `session`.
    public func updateMessage(_ message: AICompanionMessage, in session: OrbitoaChatSession) {
        guard let existing = session.messages.first(where: { $0.id == message.id }) else {
            return
        }
        existing.content = message.text
        existing.metadataJSON = message.encodeMetadata()
        session.updatedAt = max(session.updatedAt, Date())
        modelContext.orbitoaSave(operation: "ChatHistoryStore")
    }

    /// Deletes all persisted messages inside `session` and resets its title for a clean slate.
    public func clearMessages(in session: OrbitoaChatSession, at date: Date = Date()) {
        let existing = session.messages
        session.messages.removeAll()
        for message in existing {
            modelContext.delete(message)
        }
        session.title = Self.defaultSessionTitle
        session.updatedAt = date
        modelContext.orbitoaSave(operation: "ChatHistoryStore")
    }

    /// Deletes `session` and cascades deletion to all of its persisted messages.
    public func deleteSession(_ session: OrbitoaChatSession) {
        modelContext.delete(session)
        modelContext.orbitoaSave(operation: "ChatHistoryStore")
    }

    /// Derives a concise session title from the first user message.
    public static func autoTitle(from rawText: String) -> String {
        let collapsed = rawText
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return defaultSessionTitle }
        guard collapsed.count > maxAutoTitleLength else { return collapsed }
        let prefix = collapsed.prefix(maxAutoTitleLength - 1).trimmingCharacters(in: .whitespaces)
        return "\(prefix)…"
    }
}
