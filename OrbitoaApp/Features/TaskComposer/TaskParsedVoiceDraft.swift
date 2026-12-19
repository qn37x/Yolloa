import Foundation

/// Structured result extracted from a spoken task capture transcript.
public struct TaskParsedVoiceDraft: Equatable, Sendable {
    public let title: String
    public let emoji: String
    public let badgeColor: OrbitoaBadgeColor
    public let section: TimeOfDaySection
    public let durationMinutes: Int
    public let suggestedHour: Int?
    public let suggestedMinute: Int?

    public init(
        title: String,
        emoji: String,
        badgeColor: OrbitoaBadgeColor,
        section: TimeOfDaySection,
        durationMinutes: Int,
        suggestedHour: Int? = nil,
        suggestedMinute: Int? = nil
    ) {
        self.title = title
        self.emoji = emoji
        self.badgeColor = badgeColor
        self.section = section
        self.durationMinutes = durationMinutes
        self.suggestedHour = suggestedHour
        self.suggestedMinute = suggestedMinute
    }
}
