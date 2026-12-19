#if canImport(AppIntents)
import AppIntents
#endif
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// App Group constants matching `OrbitoaPersistence` in the main app target.
enum OrbitoaWidgetAppGroup {
    static let identifier = "group.com.orbitoa.shared"
    static let snapshotKey = "orbitoa.widget.tasks.snapshot"
    static let focusStateKey = "orbitoa.widget.focus.snapshot"
    static let pendingTaskCompletionsKey = "orbitoa.widget.tasks.pendingCompletions"
}

/// Self-contained task projection matching `WidgetTaskSnapshot` JSON schema.
struct OrbitoaWidgetTaskItem: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    let title: String
    let emoji: String
    let badgeColorHex: String
    let section: String
    let startTime: Date?
    let durationMinutes: Int
    var isCompleted: Bool
}

/// Self-contained focus projection matching `FocusActivitySnapshot` JSON schema.
struct OrbitoaWidgetFocusItem: Codable, Hashable, Sendable {
    let taskID: UUID?
    let taskTitle: String
    let taskEmoji: String
    let totalSeconds: Int
    let remainingSeconds: Int
    let isRunning: Bool
    let soundscape: String
    let updatedAt: Date

    var soundscapeDisplayName: String {
        switch soundscape {
        case "silence":
            return "Silence"
        case "lofiBeats":
            return "Lo-Fi Beats"
        case "rainOnWindow":
            return "Rain on Window"
        case "brownNoise":
            return "Brown Noise"
        case "forestBreeze":
            return "Forest Breeze"
        case "softPiano":
            return "Soft Piano"
        default:
            return "Focus Audio"
        }
    }
}

/// App Group defaults reader/writer used inside the `OrbitoaWidgets` extension.
struct OrbitoaWidgetStore: Sendable {
    let suiteName: String?
    private let appGroupContainerURLProvider: @Sendable (String) -> URL?

    init(
        suiteName: String? = OrbitoaWidgetAppGroup.identifier,
        appGroupContainerURLProvider: @escaping @Sendable (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    ) {
        self.suiteName = suiteName
        self.appGroupContainerURLProvider = appGroupContainerURLProvider
    }

    private func resolveDefaults() -> UserDefaults {
        guard let suiteName, !suiteName.isEmpty else {
            return .standard
        }
        if suiteName == OrbitoaWidgetAppGroup.identifier,
           appGroupContainerURLProvider(suiteName) == nil {
            return .standard
        }
        return UserDefaults(suiteName: suiteName) ?? .standard
    }

    func loadTasks() -> [OrbitoaWidgetTaskItem] {
        guard let data = resolveDefaults().data(forKey: OrbitoaWidgetAppGroup.snapshotKey) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([OrbitoaWidgetTaskItem].self, from: data)) ?? []
    }

    func saveTasks(_ tasks: [OrbitoaWidgetTaskItem]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(tasks) else {
            return
        }
        resolveDefaults().set(data, forKey: OrbitoaWidgetAppGroup.snapshotKey)
    }

    func loadFocus() -> OrbitoaWidgetFocusItem? {
        guard let data = resolveDefaults().data(forKey: OrbitoaWidgetAppGroup.focusStateKey) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(OrbitoaWidgetFocusItem.self, from: data)
    }

    func toggleTask(idString: String) {
        guard let targetID = UUID(uuidString: idString) else {
            return
        }
        var tasks = loadTasks()
        guard let index = tasks.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        tasks[index].isCompleted.toggle()
        saveTasks(tasks)
        recordPendingTaskCompletion(taskID: targetID, isCompleted: tasks[index].isCompleted)
    }

    private func recordPendingTaskCompletion(taskID: UUID, isCompleted: Bool) {
        let defaults = resolveDefaults()
        var pending: [String: Bool]
        if let data = defaults.data(forKey: OrbitoaWidgetAppGroup.pendingTaskCompletionsKey),
           let decoded = try? JSONDecoder().decode([String: Bool].self, from: data) {
            pending = decoded
        } else {
            pending = [:]
        }
        pending[taskID.uuidString] = isCompleted
        if let encoded = try? JSONEncoder().encode(pending) {
            defaults.set(encoded, forKey: OrbitoaWidgetAppGroup.pendingTaskCompletionsKey)
        }
    }

    static var sampleTasks: [OrbitoaWidgetTaskItem] {
        [
            OrbitoaWidgetTaskItem(
                id: UUID(),
                title: "Morning routine",
                emoji: "☀️",
                badgeColorHex: "#FFE6D4",
                section: "morning",
                startTime: nil,
                durationMinutes: 30,
                isCompleted: true
            ),
            OrbitoaWidgetTaskItem(
                id: UUID(),
                title: "Deep work",
                emoji: "🧠",
                badgeColorHex: "#E8E2FF",
                section: "morning",
                startTime: nil,
                durationMinutes: 90,
                isCompleted: false
            ),
            OrbitoaWidgetTaskItem(
                id: UUID(),
                title: "Lunch break",
                emoji: "🥗",
                badgeColorHex: "#DCEFE0",
                section: "day",
                startTime: nil,
                durationMinutes: 45,
                isCompleted: false
            )
        ]
    }
}

/// Self-contained color helpers for widgets without importing `OrbitoaApp/DesignSystem`.
enum OrbitoaWidgetPalette {
    static let periwinkle = Color(red: 0.545, green: 0.471, blue: 1.0)
    static let periwinkleSoft = Color(red: 0.835, green: 0.784, blue: 0.973)
    static let lavenderSurface = Color(red: 0.933, green: 0.925, blue: 0.984)
    static let canvasDark = Color(red: 0.075, green: 0.059, blue: 0.129)
    static let success = Color(red: 0.278, green: 0.788, blue: 0.514)

    static var systemBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemBackground)
        #else
        Color.white
        #endif
    }

    static func color(hex: String) -> Color {
        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, cleaned.allSatisfy(\.isHexDigit) else {
            return periwinkleSoft
        }
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            return periwinkleSoft
        }
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        return Color(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

#if canImport(AppIntents)
/// Interactive widget button intent toggling a task's completion inside App Group defaults.
struct ToggleWidgetTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Task Completion"
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Task ID")
    var taskIDString: String

    init() {
        self.taskIDString = ""
    }

    init(taskIDString: String) {
        self.taskIDString = taskIDString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        OrbitoaWidgetStore().toggleTask(idString: taskIDString)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        return .result()
    }
}
#endif
