import Foundation

/// Pure rule-based AI breakdown and natural-language voice parser for task creation.
public enum TaskBreakdownEngine {
    private struct StyleRule {
        let keywords: [String]
        let emoji: String
        let color: OrbitoaBadgeColor
    }

    private struct BreakdownRule {
        let keywords: [String]
        let steps: [String]
    }

    private static let styleRules: [StyleRule] = [
        StyleRule(
            keywords: [
                "laundry", "washer", "washing machine",
                "wash clothes", "wash towels", "fold", "clothes", "dryer"
            ],
            emoji: "🧺",
            color: .sky
        ),
        StyleRule(keywords: ["clean", "tidy", "vacuum", "dishes", "declutter", "kitchen"], emoji: "🧹", color: .mint),
        StyleRule(
            keywords: ["bill", "bills", "pay", "budget", "tax", "invoice", "bank", "rent"],
            emoji: "💳",
            color: .butter
        ),
        StyleRule(
            keywords: ["study", "read", "book", "homework", "exam", "course", "flashcard"],
            emoji: "📚",
            color: .lavender
        ),
        StyleRule(
            keywords: ["workout", "gym", "running", "jog", "run a 5k", "yoga", "bike", "walk", "stretch", "exercise"],
            emoji: "🏃",
            color: .mint
        ),
        StyleRule(keywords: ["grocer", "shop", "market", "store", "errand", "supermarket"], emoji: "🛒", color: .cream),
        StyleRule(
            keywords: ["cook", "meal", "dinner", "lunch", "breakfast", "bake", "recipe"],
            emoji: "🥗",
            color: .sage
        ),
        StyleRule(
            keywords: ["call", "phone", "email", "reply", "message", "text", "dentist", "doctor"],
            emoji: "📞",
            color: .peach
        ),
        StyleRule(
            keywords: ["work", "focus", "sprint", "project", "report", "meeting", "code", "slides"],
            emoji: "🧠",
            color: .lavender
        ),
        StyleRule(
            keywords: ["sleep", "wind down", "bedtime", "journal", "meditat", "breathe"],
            emoji: "🌙",
            color: .sky
        ),
        StyleRule(keywords: ["morning", "wake", "routine", "hydrate"], emoji: "☀️", color: .peach),
        StyleRule(keywords: ["art", "draw", "paint", "music", "design", "write"], emoji: "🎨", color: .blush)
    ]

    private static let breakdownRules: [BreakdownRule] = [
        BreakdownRule(
            keywords: [
                "laundry", "washer", "washing machine",
                "wash clothes", "wash towels", "fold", "clothes", "dryer"
            ],
            steps: [
                "Gather clothes and sort lights from darks",
                "Start the wash cycle with detergent",
                "Move laundry to the dryer or drying rack",
                "Fold clean items and put them away"
            ]
        ),
        BreakdownRule(
            keywords: ["clean", "tidy", "vacuum", "dishes", "declutter", "kitchen"],
            steps: [
                "Set a gentle 5-minute timer to clear clutter",
                "Gather dishes, trash, and out-of-place items",
                "Wipe down surfaces from top to bottom",
                "Put away supplies and enjoy the fresh space"
            ]
        ),
        BreakdownRule(
            keywords: ["bill", "bills", "pay", "budget", "tax", "invoice", "bank", "rent"],
            steps: [
                "Open your banking app and statement inbox",
                "List the bills due this week with amounts",
                "Submit payments or confirm autopay status",
                "Save confirmation details and check off"
            ]
        ),
        BreakdownRule(
            keywords: ["study", "read", "book", "homework", "exam", "course", "flashcard"],
            steps: [
                "Set up a quiet spot with water and notes",
                "Skim headings to preview the key topics",
                "Focus on one 20-minute study block",
                "Write down 3 takeaways in your own words"
            ]
        ),
        BreakdownRule(
            keywords: ["workout", "gym", "running", "jog", "run a 5k", "yoga", "bike", "walk", "stretch", "exercise"],
            steps: [
                "Put on comfortable movement clothes and shoes",
                "Fill a water bottle and queue your playlist",
                "Warm up gently for 3 to 5 minutes",
                "Complete your movement block at your own pace"
            ]
        ),
        BreakdownRule(
            keywords: ["grocer", "shop", "market", "store", "errand", "supermarket"],
            steps: [
                "Quickly check fridge and pantry staples",
                "Group your shopping list by store aisle",
                "Grab reusable bags and head out",
                "Put cold items away first when back"
            ]
        ),
        BreakdownRule(
            keywords: ["cook", "meal", "dinner", "lunch", "breakfast", "bake", "recipe"],
            steps: [
                "Read through the recipe and clear counter space",
                "Gather all ingredients and utensils first",
                "Prep and chop items before turning on heat",
                "Cook step by step and tidy as you go"
            ]
        ),
        BreakdownRule(
            keywords: ["call", "phone", "email", "reply", "message", "text", "dentist", "doctor"],
            steps: [
                "Jot down 2 or 3 bullet points to cover",
                "Open the contact or draft message",
                "Make the brief call or send the message",
                "Note any follow-up date if needed"
            ]
        ),
        BreakdownRule(
            keywords: ["work", "focus", "sprint", "project", "report", "meeting", "code", "slides"],
            steps: [
                "Close extra tabs and silence notifications",
                "Define one clear outcome for this block",
                "Complete the first small deliverable",
                "Save progress and write your next starting point"
            ]
        )
    ]

    /// Infers a matching emoji and pastel badge color from a task title.
    public static func inferVisualStyle(forTitle title: String) -> (emoji: String, color: OrbitoaBadgeColor) {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            return ("✅", .lavender)
        }
        for rule in styleRules where containsAnyKeyword(rule.keywords, in: normalized) {
            return (rule.emoji, rule.color)
        }
        return ("✅", .lavender)
    }

    /// Generates 3 to 5 neurodiversity-friendly micro-steps tailored to the task title and notes.
    public static func suggestSubtasks(forTitle title: String, notes: String = "") -> [String] {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerTitle = cleanTitle.lowercased()
        if !lowerTitle.isEmpty,
           let match = breakdownRules.first(where: { containsAnyKeyword($0.keywords, in: lowerTitle) }) {
            return match.steps
        }

        let combined = "\(cleanTitle) \(notes)".trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !combined.isEmpty,
           let match = breakdownRules.first(where: { containsAnyKeyword($0.keywords, in: combined) }) {
            return match.steps
        }

        if cleanTitle.isEmpty {
            return [
                "Gather anything you need to get started",
                "Choose one tiny 5-minute starting step",
                "Work through the main part at a calm pace",
                "Wrap up and check off your progress"
            ]
        }

        return [
            "Set up your space and gather what you need",
            "Take the easiest 5-minute first step on \"\(cleanTitle)\"",
            "Keep a steady pace without aiming for perfection",
            "Wrap up and celebrate checking it off"
        ]
    }

    /// Extracts title, duration, clock time, time-of-day section, and visual badge from spoken text.
    public static func parseVoiceTranscript(_ transcript: String) -> TaskParsedVoiceDraft {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return TaskParsedVoiceDraft(
                title: "", emoji: "✅", badgeColor: .lavender,
                section: .anytime, durationMinutes: 30, suggestedHour: nil, suggestedMinute: nil
            )
        }

        var working = trimmed
        let durationResult = extractDuration(from: working)
        working = durationResult.cleanedText

        let timeResult = extractClockTime(from: working)
        working = timeResult.cleanedText

        let sectionResult = extractSection(from: working)
        working = sectionResult.cleanedText

        let resolvedSection = TimeOfDaySection.section(forHour: timeResult.hour) == .anytime
            ? sectionResult.section
            : TimeOfDaySection.section(forHour: timeResult.hour)

        let cleanedTitle = cleanTitle(from: working)
        let style = inferVisualStyle(forTitle: cleanedTitle)

        return TaskParsedVoiceDraft(
            title: cleanedTitle,
            emoji: style.emoji,
            badgeColor: style.color,
            section: resolvedSection,
            durationMinutes: durationResult.minutes ?? 30,
            suggestedHour: timeResult.hour,
            suggestedMinute: timeResult.minute
        )
    }
}

private extension TaskBreakdownEngine {
    static let maxDurationHours = 1_440
    static let maxDurationMinutes = 86_400

    struct ClockTimeExtraction {
        let hour: Int?
        let minute: Int?
        let cleanedText: String
    }

    static func containsAnyKeyword(_ keywords: [String], in lowercasedText: String) -> Bool {
        keywords.contains { lowercasedText.contains($0) }
    }

    static func extractDuration(from text: String) -> (minutes: Int?, cleanedText: String) {
        if let compound = extractCompoundDuration(from: text) {
            return compound
        }
        if let word = extractWordDuration(from: text) {
            return word
        }
        if let hours = extractHoursDuration(from: text) {
            return hours
        }
        return extractMinutesDuration(from: text) ?? (nil, text)
    }

    static func extractCompoundDuration(from text: String) -> (minutes: Int?, cleanedText: String)? {
        let pattern = #"(?i)(?:\bfor\s+)?\b(\d+)\s*(?:hours?|hrs?|h)\s*(?:and\s+)?(\d+)\s*(?:minutes?|mins?|m)\b"#
        guard let match = firstMatch(pattern, in: text) else {
            return nil
        }
        guard let hours = intGroup(1, in: match, text: text),
              let mins = intGroup(2, in: match, text: text),
              (0...maxDurationHours).contains(hours),
              (0...maxDurationMinutes).contains(mins) else {
            return (nil, text)
        }
        let total = hours * 60 + mins
        return (total > 0 ? total : nil, removeRange(match.range, in: text))
    }

    static func extractWordDuration(from text: String) -> (minutes: Int?, cleanedText: String)? {
        let wordPatterns: [(String, Int)] = [
            (#"(?i)(?:\bfor\s+)?\bhalf\s+(?:an\s+)?hour\b"#, 30),
            (#"(?i)(?:\bfor\s+)?\b(?:an|one)\s+hour\b"#, 60)
        ]
        for (pattern, minutes) in wordPatterns {
            if let match = firstMatch(pattern, in: text) {
                return (minutes, removeRange(match.range, in: text))
            }
        }
        return nil
    }

    static func extractHoursDuration(from text: String) -> (minutes: Int?, cleanedText: String)? {
        let pattern = #"(?i)(?:\bfor\s+)?\b(\d+(?:\.\d+)?)\s*(?:hours?|hrs?|h)\b"#
        guard let match = firstMatch(pattern, in: text) else {
            return nil
        }
        guard let hoursVal = doubleGroup(1, in: match, text: text),
              hoursVal.isFinite,
              (0.0...Double(maxDurationHours)).contains(hoursVal) else {
            return (nil, text)
        }
        let roundedMinutes = (hoursVal * 60.0).rounded()
        guard roundedMinutes <= Double(maxDurationMinutes) else {
            return (nil, text)
        }
        let minutes = Int(roundedMinutes)
        return (minutes > 0 ? minutes : nil, removeRange(match.range, in: text))
    }

    static func extractMinutesDuration(from text: String) -> (minutes: Int?, cleanedText: String)? {
        let pattern = #"(?i)(?:\bfor\s+)?\b(\d+)\s*(?:minutes?|mins?|m)\b"#
        guard let match = firstMatch(pattern, in: text) else {
            return nil
        }
        guard let mins = intGroup(1, in: match, text: text),
              (0...maxDurationMinutes).contains(mins) else {
            return (nil, text)
        }
        return (mins > 0 ? mins : nil, removeRange(match.range, in: text))
    }

    static func extractClockTime(from text: String) -> ClockTimeExtraction {
        let twelveHourPattern = #"(?i)(?:\bat\s+)?\b(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)\b"#
        if let match = firstMatch(twelveHourPattern, in: text),
           let rawHour = intGroup(1, in: match, text: text),
           let meridiem = stringGroup(3, in: match, text: text)?.lowercased() {
            let minute = intGroup(2, in: match, text: text) ?? 0
            if (1...12).contains(rawHour), (0...59).contains(minute) {
                let isPM = meridiem.hasPrefix("p")
                let hour24 = isPM ? (rawHour == 12 ? 12 : rawHour + 12) : (rawHour == 12 ? 0 : rawHour)
                return ClockTimeExtraction(
                    hour: hour24,
                    minute: minute,
                    cleanedText: removeRange(match.range, in: text)
                )
            }
        }

        let twentyFourPattern = #"(?i)(?:\bat\s+)?\b(\d{1,2}):(\d{2})\b"#
        if let match = firstMatch(twentyFourPattern, in: text),
           let hour = intGroup(1, in: match, text: text),
           let minute = intGroup(2, in: match, text: text),
           (0...23).contains(hour), (0...59).contains(minute) {
            return ClockTimeExtraction(
                hour: hour,
                minute: minute,
                cleanedText: removeRange(match.range, in: text)
            )
        }

        return ClockTimeExtraction(hour: nil, minute: nil, cleanedText: text)
    }

    static func extractSection(from text: String) -> (section: TimeOfDaySection, cleanedText: String) {
        let sectionPatterns: [(TimeOfDaySection, String)] = [
            (.morning, #"(?i)\b(?:this\s+|in\s+the\s+|tomorrow\s+)?morning\b"#),
            (.day, #"(?i)\b(?:this\s+|in\s+the\s+|tomorrow\s+)?afternoon\b|\b(?:at\s+)?(?:noon|midday|lunchtime)\b"#),
            (.evening, #"(?i)\b(?:this\s+|in\s+the\s+|tomorrow\s+)?evening\b|\btonight\b|\b(?:at\s+)?night\b"#)
        ]
        for (section, pattern) in sectionPatterns {
            if let match = firstMatch(pattern, in: text) {
                return (section, removeRange(match.range, in: text))
            }
        }
        return (.anytime, text)
    }

    static func cleanTitle(from raw: String) -> String {
        var result = raw
        let fillerPrefixes = [
            #"^(?i)remind me to\s+"#,
            #"^(?i)don't forget to\s+"#,
            #"^(?i)i need to\s+"#,
            #"^(?i)i have to\s+"#,
            #"^(?i)i want to\s+"#,
            #"^(?i)add a task to\s+"#,
            #"^(?i)add task to\s+"#,
            #"^(?i)add a task\s+"#,
            #"^(?i)add task\s+"#,
            #"^(?i)create a task to\s+"#,
            #"^(?i)create task to\s+"#,
            #"^(?i)create task\s+"#,
            #"^(?i)please\s+"#,
            #"^(?i)(?:to-do|todo|to do|task)\s*:\s*"#
        ]

        var changed = true
        while changed {
            changed = false
            result = result.trimmingCharacters(in: .whitespacesAndNewlines)
            for pattern in fillerPrefixes {
                if let match = firstMatch(pattern, in: result) {
                    result = removeRange(match.range, in: result)
                    changed = true
                }
            }
        }

        let trailingConnectors = #"(?i)\s+\b(?:for|at|in|on|this|the)\s*$"#
        while let match = firstMatch(trailingConnectors, in: result) {
            result = removeRange(match.range, in: result)
        }

        let collapsed = result
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!? "))

        guard let first = collapsed.first else {
            return ""
        }
        return String(first).uppercased() + collapsed.dropFirst()
    }

    static func firstMatch(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range)
    }

    static func stringGroup(_ index: Int, in match: NSTextCheckingResult, text: String) -> String? {
        let nsRange = match.range(at: index)
        guard nsRange.location != NSNotFound, let range = Range(nsRange, in: text) else { return nil }
        return String(text[range])
    }

    static func intGroup(_ index: Int, in match: NSTextCheckingResult, text: String) -> Int? {
        guard let raw = stringGroup(index, in: match, text: text) else { return nil }
        return Int(raw)
    }

    static func doubleGroup(_ index: Int, in match: NSTextCheckingResult, text: String) -> Double? {
        guard let raw = stringGroup(index, in: match, text: text) else { return nil }
        return Double(raw)
    }

    static func removeRange(_ nsRange: NSRange, in text: String) -> String {
        guard let range = Range(nsRange, in: text) else { return text }
        var updated = text
        updated.replaceSubrange(range, with: " ")
        return updated
    }
}
