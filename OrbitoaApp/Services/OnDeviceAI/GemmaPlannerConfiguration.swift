import Foundation
#if canImport(os)
import os
#endif

/// Execution backend selected for language, vision, and audio sub-pipelines.
public enum GemmaBackendKind: String, Equatable, Sendable {
    case gpu
    case cpu
}

/// Options controlling hardware backend selection and token limits for `GemmaRuntimeConfiguration`.
public struct GemmaBackendSelectionOptions: Equatable, Sendable {
    public let isSimulator: Bool
    public let preferCPUForVision: Bool
    public let forceCPUBackend: Bool
    public let maxNumTokens: Int
    public let cacheDir: String?
    public let enableThinking: Bool

    public init(
        isSimulator: Bool, preferCPUForVision: Bool = false, forceCPUBackend: Bool = false,
        maxNumTokens: Int = GemmaRuntimeConfiguration.defaultMaxNumTokens, cacheDir: String? = nil,
        enableThinking: Bool = false
    ) {
        self.isSimulator = isSimulator
        self.preferCPUForVision = preferCPUForVision
        self.forceCPUBackend = forceCPUBackend
        self.maxNumTokens = maxNumTokens
        self.cacheDir = cacheDir
        self.enableThinking = enableThinking
    }
}

/// Hardware backend and conversation configuration resolved for `LiteRTLM`.
public struct GemmaRuntimeConfiguration: Equatable, Sendable {
    public static let defaultMaxNumTokens: Int = 2048
    public static let maximumSafeNumTokens: Int = 4096
    public static let engineCacheDirectoryName = "OrbitoaEngineCache"

    public let modelPath: String
    public let backend: GemmaBackendKind
    public let visionBackend: GemmaBackendKind
    public let audioBackend: GemmaBackendKind
    public let maxNumTokens: Int
    public let cacheDir: String
    public let enableThinking: Bool

    public init(
        modelPath: String, backend: GemmaBackendKind, visionBackend: GemmaBackendKind,
        audioBackend: GemmaBackendKind,
        maxNumTokens: Int = GemmaRuntimeConfiguration.defaultMaxNumTokens,
        cacheDir: String? = nil, enableThinking: Bool = false
    ) {
        self.modelPath = modelPath
        self.backend = backend
        self.visionBackend = visionBackend
        self.audioBackend = audioBackend
        self.maxNumTokens = min(max(256, maxNumTokens), Self.maximumSafeNumTokens)
        self.cacheDir = Self.validatedCacheDirectory(cacheDir)
        self.enableThinking = enableThinking
    }

    private static func validatedCacheDirectory(
        _ requested: String?, fileManager: FileManager = .default
    ) -> String {
        guard let trimmed = requested?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return resolveEngineCacheDirectory(fileManager: fileManager)
        }
        let dirURL = URL(fileURLWithPath: trimmed, isDirectory: true)
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: dirURL.path, isDirectory: &isDir) {
            if isDir.boolValue && fileManager.isWritableFile(atPath: dirURL.path) { return trimmed }
            return resolveEngineCacheDirectory(fileManager: fileManager)
        }
        do {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
            if fileManager.isWritableFile(atPath: dirURL.path) { return trimmed }
        } catch {
            OrbitoaEngineDiagnostics.logEngineFailure(stage: "cacheDir", configuration: nil, error: error)
        }
        return resolveEngineCacheDirectory(fileManager: fileManager)
    }

    /// Resolves and creates a writable app-private engine cache directory under Caches.
    public static func resolveEngineCacheDirectory(
        fileManager: FileManager = .default, cachesDirectoryURL: URL? = nil
    ) -> String {
        let baseURL = cachesDirectoryURL
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let cacheURL = baseURL.appendingPathComponent(engineCacheDirectoryName, isDirectory: true)
        try? fileManager.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        return cacheURL.path
    }

    /// Resolves CPU-only Simulator defaults or Metal-accelerated device defaults with optional CPU vision fallback.
    public static func resolve(
        modelPath: String, isSimulator: Bool, preferCPUForVision: Bool = false, cacheDir: String? = nil
    ) -> GemmaRuntimeConfiguration {
        let options = GemmaBackendSelectionOptions(
            isSimulator: isSimulator, preferCPUForVision: preferCPUForVision, cacheDir: cacheDir
        )
        return resolve(modelPath: modelPath, options: options)
    }

    /// Resolves runtime configuration from structured backend selection options.
    public static func resolve(
        modelPath: String, options: GemmaBackendSelectionOptions
    ) -> GemmaRuntimeConfiguration {
        if options.isSimulator || options.forceCPUBackend {
            return GemmaRuntimeConfiguration(
                modelPath: modelPath, backend: .cpu, visionBackend: .cpu, audioBackend: .cpu,
                maxNumTokens: options.maxNumTokens, cacheDir: options.cacheDir,
                enableThinking: options.enableThinking
            )
        }
        return GemmaRuntimeConfiguration(
            modelPath: modelPath, backend: .gpu,
            visionBackend: options.preferCPUForVision ? .cpu : .gpu, audioBackend: .cpu,
            maxNumTokens: options.maxNumTokens, cacheDir: options.cacheDir,
            enableThinking: options.enableThinking
        )
    }
}

/// Device RAM and simulator capability probe with memory guard recommendations.
public struct GemmaDeviceCapabilities: Equatable, Sendable {
    public static let minimumRecommendedRAMBytes: UInt64 = 6 * 1024 * 1024 * 1024

    public let physicalMemoryBytes: UInt64
    public let isSimulator: Bool

    public init(physicalMemoryBytes: UInt64, isSimulator: Bool) {
        self.physicalMemoryBytes = physicalMemoryBytes
        self.isSimulator = isSimulator
    }

    public var physicalMemoryGB: Double { Double(physicalMemoryBytes) / Double(1024 * 1024 * 1024) }
    public var isBelowRecommendedRAM: Bool { physicalMemoryBytes < Self.minimumRecommendedRAMBytes }

    public var ramWarningMessage: String? {
        guard isBelowRecommendedRAM else { return nil }
        let formattedGB = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), physicalMemoryGB)
        return "This device has \(formattedGB) GB of memory. Orbitoa works best with at least 6.0 GB."
    }

    public static var current: GemmaDeviceCapabilities {
        #if targetEnvironment(simulator)
        let runningInSimulator = true
        #else
        let runningInSimulator = false
        #endif
        return GemmaDeviceCapabilities(
            physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory, isSimulator: runningInSimulator
        )
    }
}

/// Ordered multimodal content unit sent to the inference runtime.
public enum GemmaMessagePart: Equatable, Sendable {
    case image(Data)
    case audio(Data)
    case text(String)
}

/// Multimodal user turn enforcing `[image..., audio..., text]` ordering.
public struct GemmaMultimodalRequest: Equatable, Sendable {
    public let text: String
    public let images: [Data]
    public let audioClips: [GemmaAudioClip]
    public let defaultMediaPrompt: String

    public init(
        text: String = "", images: [Data] = [], audioClips: [GemmaAudioClip] = [],
        defaultMediaPrompt: String =
            "Analiza este contenido y organiza las tareas usando las herramientas disponibles."
    ) {
        self.text = text
        self.images = images
        self.audioClips = audioClips
        self.defaultMediaPrompt = defaultMediaPrompt
    }

    /// Produces parts strictly ordered as images, then audio clips, then user text (or default prompt if media-only).
    public func orderedParts() -> [GemmaMessagePart] {
        let imageParts = images.filter { !$0.isEmpty }.map { GemmaMessagePart.image($0) }
        let audioParts = audioClips.filter { !$0.wavData.isEmpty }.map { GemmaMessagePart.audio($0.wavData) }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if imageParts.isEmpty && audioParts.isEmpty && trimmedText.isEmpty { return [] }

        var parts: [GemmaMessagePart] = []
        parts.reserveCapacity(imageParts.count + audioParts.count + 1)
        parts.append(contentsOf: imageParts)
        parts.append(contentsOf: audioParts)
        parts.append(.text(trimmedText.isEmpty ? defaultMediaPrompt : trimmedText))
        return parts
    }
}

/// Response metadata returned by `GemmaPlannerEngine` after a turn completes.
public struct GemmaInferenceResponse: Equatable, Sendable {
    public let replyText: String
    public let usedCPUFallbackForVision: Bool
    public let usedCPUBackendFallback: Bool
    public let wasInterruptedByMemoryWarning: Bool
    public let createdTasks: [GemmaCreatedTaskResult]
    public let proposedPlans: [GemmaProposedActionPlan]
    public let usedThinkingMode: Bool

    public init(
        replyText: String, usedCPUFallbackForVision: Bool = false,
        usedCPUBackendFallback: Bool = false, wasInterruptedByMemoryWarning: Bool = false,
        createdTasks: [GemmaCreatedTaskResult] = [],
        proposedPlans: [GemmaProposedActionPlan] = [],
        usedThinkingMode: Bool = false
    ) {
        self.replyText = replyText
        self.usedCPUFallbackForVision = usedCPUFallbackForVision
        self.usedCPUBackendFallback = usedCPUBackendFallback
        self.wasInterruptedByMemoryWarning = wasInterruptedByMemoryWarning
        self.createdTasks = createdTasks
        self.proposedPlans = proposedPlans
        self.usedThinkingMode = usedThinkingMode
    }

    /// Detects blank or raw tool-call/JSON replies that should be replaced with clean user confirmation.
    public static func isDegradedReply(_ text: String) -> Bool {
        let trimmed = GemmaThoughtSanitizer.stripThoughtBlocks(from: text)
        if trimmed.isEmpty { return true }
        let lowered = trimmed.lowercased()
        let rawPrefixes = [
            "{", "[", "```json", "<tool_call", "<|call:", "call:default_api",
            "call:create_task", "call:add_subtasks_to_task", "call:list_today_tasks", "call:create_action_plan"
        ]
        return rawPrefixes.contains { lowered.hasPrefix($0) }
    }

    /// Builds a concise preview confirmation message for structured plans awaiting user approval.
    public static func planPreviewConfirmationText(for plans: [GemmaProposedActionPlan]) -> String {
        guard let first = plans.first else { return "Orbitoa prepared a structured plan for your review." }
        let taskCount = plans.reduce(0) { $0 + $1.tasks.count }
        let subCount = plans.reduce(0) { $0 + $1.totalSubtaskCount }
        return "Organicé \"\(first.planTitle)\" en \(taskCount) tareas principales y \(subCount) subtareas. "
            + "Revísalo abajo y confirma cuando quieras agregarlo."
    }

    /// Builds a concise, positive confirmation message listing tasks persisted during the turn.
    public static func positiveConfirmationText(for tasks: [GemmaCreatedTaskResult]) -> String {
        guard let first = tasks.first else { return "Orbitoa updated your tasks." }
        if tasks.count == 1 {
            return "Orbitoa added \(first.emoji) \"\(first.title)\" to your plan."
        }
        let titles = tasks.prefix(3).map { "\"\($0.title)\"" }.joined(separator: ", ")
        let extra = tasks.count > 3 ? " and \(tasks.count - 3) more" : ""
        return "Orbitoa added \(tasks.count) tasks to your plan: \(titles)\(extra)."
    }

    /// Builds a short positive status banner label for persisted tasks.
    public static func positiveStatusSummary(for tasks: [GemmaCreatedTaskResult]) -> String {
        guard let first = tasks.first else { return "Orbitoa updated your plan" }
        if tasks.count == 1 { return "Added \"\(first.title)\"" }
        return "Added \(tasks.count) tasks to your plan"
    }
}

/// Validates local model files before engine initialization and clears truncated or corrupted files.
public enum GemmaModelFileValidator: Sendable {
    public static let defaultMinimumValidBytes: Int64 = 100_000_000
    public static let supportedExtensions: Set<String> = ["litertlm", "task", "bin"]
    private static let invalidHeaderPrefixes = ["<!doctype", "<html", "<?xml", "{\"error\""]

    /// Verifies `modelURL` points to a readable, valid model artifact, deleting corrupted files.
    public static func validatedCanonicalPath(
        for modelURL: URL, minimumBytes: Int64 = defaultMinimumValidBytes, fileManager: FileManager = .default
    ) throws -> String {
        guard modelURL.isFileURL else {
            throw GemmaPlannerEngineError.modelFileMissing(modelURL.absoluteString)
        }
        let canonicalURL = modelURL.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: canonicalURL.path, isDirectory: &isDir), !isDir.boolValue else {
            throw GemmaPlannerEngineError.modelFileMissing(modelURL.path)
        }
        let ext = canonicalURL.pathExtension.lowercased()
        let attributes = try? fileManager.attributesOfItem(atPath: canonicalURL.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let hasValidExt = supportedExtensions.contains(ext)
        let isReadable = fileManager.isReadableFile(atPath: canonicalURL.path)
        if !hasValidExt || !isReadable || fileSize <= 0 || fileSize < max(1, minimumBytes) || hasInvalidHeader(at: canonicalURL) {
            try? fileManager.removeItem(at: canonicalURL)
            throw GemmaPlannerEngineError.modelFileCorrupted(canonicalURL.path)
        }
        return canonicalURL.path
    }

    private static func hasInvalidHeader(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? handle.close() }
        guard let prefix = try? handle.read(upToCount: 64), !prefix.isEmpty else { return true }
        guard let text = String(data: prefix, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        return invalidHeaderPrefixes.contains { text.hasPrefix($0) }
    }
}

/// Errors thrown by `GemmaPlannerEngine` during model validation, setup, or inference.
public enum GemmaPlannerEngineError: Error, LocalizedError, Equatable, Sendable {
    case modelFileMissing(String)
    case modelFileCorrupted(String)
    case emptyRequest
    case runtimeUnavailable
    case initializationFailed(String)
    case inferenceFailed(String)

    public var errorDescription: String? {
        switch self {
        case .modelFileMissing:
            return "Orbitoa needs to finish setup before waking up. Tap Download above to get started."
        case .modelFileCorrupted:
            return "Orbitoa's local files were incomplete and have been cleared. Please download again."
        case .emptyRequest:
            return "Share a note, photo, or voice memo so Orbitoa can help organize your day."
        case .runtimeUnavailable:
            return "Orbitoa isn't available on this device right now."
        case .initializationFailed:
            return "Orbitoa couldn't wake up. Please try again."
        case .inferenceFailed:
            return "Orbitoa couldn't finish that thought. Please try again."
        }
    }
}

/// Structured diagnostic logger extracting status codes and backend context for engine failures.
public enum OrbitoaEngineDiagnostics: Sendable {
    #if canImport(os)
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.orbitoa.app", category: "OrbitoaEngine"
    )
    #endif

    /// Extracts a numeric status code from `"status <number>"` text or falls back to non-zero `NSError.code`.
    public static func extractStatusCode(from error: Error) -> Int? {
        for text in [error.localizedDescription, String(describing: error)] {
            if let status = parseStatusCode(in: text) { return status }
        }
        let nsErrorCode = (error as NSError).code
        return nsErrorCode != 0 ? nsErrorCode : nil
    }

    /// Logs technical engine failure metadata via `os.Logger` for device diagnostics.
    public static func logEngineFailure(
        stage: String, configuration: GemmaRuntimeConfiguration?, error: Error
    ) {
        let statusText = extractStatusCode(from: error).map { String($0) } ?? "none"
        let backend = configuration?.backend.rawValue ?? "none"
        let vision = configuration?.visionBackend.rawValue ?? "none"
        let audio = configuration?.audioBackend.rawValue ?? "none"
        let maxTokens = configuration.map { String($0.maxNumTokens) } ?? "none"
        let cacheDir = configuration?.cacheDir ?? "none"
        let details =
            "stage=\(stage) status=\(statusText) backend=\(backend) vision=\(vision) "
            + "audio=\(audio) maxNumTokens=\(maxTokens) cacheDir=\(cacheDir) "
            + "localized=\(error.localizedDescription) raw=\(String(describing: error))"
        #if canImport(os)
        logger.error("OrbitoaEngine failure: \(details, privacy: .public)")
        #else
        _ = details
        #endif
    }

    private static func parseStatusCode(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\bstatus\s*[:=]?\s*(-?\d+)"#) else {
            return nil
        }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[valueRange])
    }
}
