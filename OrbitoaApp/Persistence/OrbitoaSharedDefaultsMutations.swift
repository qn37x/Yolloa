import Foundation

public extension OrbitoaSharedDefaults {
    /// Queues a task completion toggle written by widgets or AppIntents for SwiftData reconciliation.
    func recordPendingTaskCompletion(taskID: UUID, isCompleted: Bool) {
        let defaults = resolveDefaults()
        var pending = loadRawPendingTaskCompletions(from: defaults)
        pending[taskID.uuidString] = isCompleted
        guard let data = try? JSONEncoder().encode(pending) else {
            return
        }
        defaults.set(data, forKey: OrbitoaAppGroup.pendingTaskCompletionsKey)
    }

    /// Loads queued task completion mutations awaiting reconciliation into SwiftData.
    func loadPendingTaskCompletions() -> [UUID: Bool] {
        let raw = loadRawPendingTaskCompletions(from: resolveDefaults())
        var resolved: [UUID: Bool] = [:]
        resolved.reserveCapacity(raw.count)
        for (key, value) in raw {
            if let uuid = UUID(uuidString: key) {
                resolved[uuid] = value
            }
        }
        return resolved
    }

    /// Clears queued task completion mutations after they have been applied to SwiftData.
    func clearPendingTaskCompletions() {
        resolveDefaults().removeObject(forKey: OrbitoaAppGroup.pendingTaskCompletionsKey)
    }

    /// Stores a pending `orbitoa://` deep link requested by an AppIntent before the app becomes active.
    func setPendingDeepLink(_ urlString: String?) {
        let defaults = resolveDefaults()
        guard let urlString, !urlString.isEmpty else {
            defaults.removeObject(forKey: OrbitoaAppGroup.pendingDeepLinkKey)
            return
        }
        defaults.set(urlString, forKey: OrbitoaAppGroup.pendingDeepLinkKey)
    }

    /// Reads and clears any pending `orbitoa://` deep link queued by an AppIntent.
    func consumePendingDeepLink() -> String? {
        let defaults = resolveDefaults()
        guard let value = defaults.string(forKey: OrbitoaAppGroup.pendingDeepLinkKey), !value.isEmpty else {
            return nil
        }
        defaults.removeObject(forKey: OrbitoaAppGroup.pendingDeepLinkKey)
        return value
    }

    private func loadRawPendingTaskCompletions(from defaults: UserDefaults) -> [String: Bool] {
        guard let data = defaults.data(forKey: OrbitoaAppGroup.pendingTaskCompletionsKey) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: Bool].self, from: data)) ?? [:]
    }
}
