import Foundation
#if canImport(UIKit)
import UIKit
#endif

#if canImport(LiteRTLM)
@preconcurrency import LiteRTLM
#endif

/// Abstraction over `LiteRTLM` engine & conversation lifecycle for deterministic unit testing.
public protocol GemmaInferenceRuntime: Sendable {
    func initialize(configuration: GemmaRuntimeConfiguration, systemPrompt: String) async throws
    func send(parts: [GemmaMessagePart]) async throws -> String
    func resetConversation(systemPrompt: String) async throws
    func reconfigureConversation(systemPrompt: String, enableThinking: Bool) async throws
    func close() async
}

public extension GemmaInferenceRuntime {
    func reconfigureConversation(systemPrompt: String, enableThinking: Bool) async throws {
        try await resetConversation(systemPrompt: systemPrompt)
    }
}

#if canImport(LiteRTLM)
/// Production actor runtime backed directly by `LiteRTLM.Engine` and `LiteRTLM.Conversation`.
public actor LiveLiteRTLMRuntime: GemmaInferenceRuntime {
    private var engine: Engine?
    private var conversation: Conversation?
    private var activeConfiguration: GemmaRuntimeConfiguration?

    public init() {}

    public func initialize(configuration: GemmaRuntimeConfiguration, systemPrompt: String) async throws {
        await close()
        do {
            let engineConfig = try EngineConfig(
                modelPath: configuration.modelPath, backend: Self.makeBackend(configuration.backend),
                visionBackend: Self.makeBackend(configuration.visionBackend),
                audioBackend: Self.makeBackend(configuration.audioBackend),
                maxNumTokens: configuration.maxNumTokens, cacheDir: configuration.cacheDir
            )
            let newEngine = Engine(engineConfig: engineConfig)
            try await newEngine.initialize()
            let conv = try await makeConversation(with: newEngine, configuration: configuration, systemPrompt: systemPrompt)
            self.engine = newEngine; self.conversation = conv; self.activeConfiguration = configuration
        } catch {
            await close()
            OrbitoaEngineDiagnostics.logEngineFailure(stage: "initialize", configuration: configuration, error: error)
            throw error
        }
    }

    public func send(parts: [GemmaMessagePart]) async throws -> String {
        guard let conversation else { throw GemmaPlannerEngineError.runtimeUnavailable }
        let contents: [Content] = parts.map { part in
            switch part {
            case .image(let data): return .imageData(data)
            case .audio(let data): return .audioData(data)
            case .text(let value): return .text(value)
            }
        }
        return try await conversation.sendMessage(Message(contents: contents, role: .user)).toString
    }

    public func resetConversation(systemPrompt: String) async throws {
        guard let engine, let activeConfiguration else { throw GemmaPlannerEngineError.runtimeUnavailable }
        self.conversation = nil
        self.conversation = try await makeConversation(
            with: engine, configuration: activeConfiguration, systemPrompt: systemPrompt
        )
    }

    public func reconfigureConversation(systemPrompt: String, enableThinking: Bool) async throws {
        guard let engine, let activeConfiguration else { throw GemmaPlannerEngineError.runtimeUnavailable }
        let updated = GemmaRuntimeConfiguration(
            modelPath: activeConfiguration.modelPath, backend: activeConfiguration.backend,
            visionBackend: activeConfiguration.visionBackend, audioBackend: activeConfiguration.audioBackend,
            maxNumTokens: activeConfiguration.maxNumTokens, cacheDir: activeConfiguration.cacheDir,
            enableThinking: enableThinking
        )
        self.conversation = nil
        self.conversation = try await makeConversation(
            with: engine, configuration: updated, systemPrompt: systemPrompt
        )
        self.activeConfiguration = updated
    }

    public func close() async { conversation = nil; engine = nil; activeConfiguration = nil }
    private static func makeBackend(_ kind: GemmaBackendKind) -> Backend { kind == .gpu ? .gpu : .cpu() }

    private func makeConversation(
        with engine: Engine, configuration: GemmaRuntimeConfiguration, systemPrompt: String
    ) async throws -> Conversation {
        let config = ConversationConfig(
            systemMessage: Message(systemPrompt, role: .system), tools: GemmaToolCatalog.makeTools(),
            thinkingConfig: ThinkingConfig(enableThinking: configuration.enableThinking), automaticToolCalling: true
        )
        return try await engine.createConversation(with: config)
    }
}
#endif

private final class MemoryWarningObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var token: NSObjectProtocol?

    init() {}

    func startObserving(_ onWarning: @escaping @Sendable () -> Void) {
        #if canImport(UIKit)
        let created = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { _ in onWarning() }
        let previous = lock.withLock { let existing = token; token = created; return existing }
        if let previous { NotificationCenter.default.removeObserver(previous) }
        #else
        _ = onWarning
        #endif
    }

    func invalidate() {
        let removed = lock.withLock { let existing = token; token = nil; return existing }
        if let removed { NotificationCenter.default.removeObserver(removed) }
    }

    deinit { invalidate() }
}

/// Off-main-actor inference orchestrator managing model validation, fallback, tool binding, and RAM guards.
public actor GemmaPlannerEngine {
    public let deviceCapabilities: GemmaDeviceCapabilities
    public private(set) var isSessionLoaded = false
    public private(set) var didFallbackToCPUVision = false
    public private(set) var didFallbackToCPUBackend = false
    public private(set) var memoryWarningCount = 0

    private let runtime: (any GemmaInferenceRuntime)?
    private let taskToolRegistry: GemmaTaskToolRegistry
    private let systemPrompt: String
    private let memoryObserver: MemoryWarningObserverBox?
    private let minimumModelBytes: Int64
    private let cacheDirectoryOverride: String?
    private var loadedModelPath: String?
    private var activeConfiguration: GemmaRuntimeConfiguration?
    private var activeThinkingMode = false
    private var interruptedDuringActiveTurn = false
    private var memoryWindow = GemmaConversationMemoryWindow()

    public init(
        runtime: (any GemmaInferenceRuntime)? = nil, capabilities: GemmaDeviceCapabilities = .current,
        taskToolRegistry: GemmaTaskToolRegistry = .shared, observeMemoryWarnings: Bool = true,
        minimumModelBytes: Int64 = GemmaModelFileValidator.defaultMinimumValidBytes, cacheDirectoryOverride: String? = nil
    ) {
        if let runtime {
            self.runtime = runtime
        } else {
            #if canImport(LiteRTLM)
            self.runtime = LiveLiteRTLMRuntime()
            #else
            self.runtime = nil
            #endif
        }
        self.deviceCapabilities = capabilities
        self.taskToolRegistry = taskToolRegistry
        self.systemPrompt = GemmaPlannerPromptBuilder.systemPrompt
        self.memoryObserver = observeMemoryWarnings ? MemoryWarningObserverBox() : nil
        self.minimumModelBytes = minimumModelBytes
        self.cacheDirectoryOverride = cacheDirectoryOverride
        memoryObserver?.startObserving { [weak self] in Task { await self?.handleMemoryWarning() } }
    }

    deinit { memoryObserver?.invalidate() }

    /// Initializes the inference engine for `modelURL`, falling back to CPU vision and full CPU on failure.
    public func prepare(modelURL: URL) async throws {
        try Task.checkCancellation()
        let canonicalPath = try GemmaModelFileValidator.validatedCanonicalPath(for: modelURL, minimumBytes: minimumModelBytes)
        guard let runtime else { throw GemmaPlannerEngineError.runtimeUnavailable }
        if isSessionLoaded && loadedModelPath == canonicalPath { return }
        if isSessionLoaded { await releaseSession() }

        var lastError: Error?
        for configuration in candidateConfigurations(for: canonicalPath) {
            try Task.checkCancellation()
            do {
                try await runtime.initialize(configuration: configuration, systemPrompt: systemPrompt)
                markLoaded(path: canonicalPath, configuration: configuration)
                return
            } catch is CancellationError {
                clearLoadedState()
                throw CancellationError()
            } catch {
                OrbitoaEngineDiagnostics.logEngineFailure(stage: "prepare", configuration: configuration, error: error)
                lastError = error
            }
        }
        clearLoadedState()
        throw GemmaPlannerEngineError.initializationFailed(lastError?.localizedDescription ?? "Initialization failed")
    }

    /// Sends a multimodal request through `runtime` while binding `taskStore` to `taskToolRegistry`.
    public func send(
        _ request: GemmaMultimodalRequest,
        modelURL: URL,
        taskStore: any GemmaTaskStoreServing,
        enableThinking: Bool = false
    ) async throws -> GemmaInferenceResponse {
        try Task.checkCancellation()
        let parts = request.orderedParts()
        guard !parts.isEmpty else { throw GemmaPlannerEngineError.emptyRequest }
        let canonicalPath = try GemmaModelFileValidator.validatedCanonicalPath(for: modelURL, minimumBytes: minimumModelBytes)
        if !isSessionLoaded || loadedModelPath != canonicalPath { try await prepare(modelURL: modelURL) }
        guard let runtime else { throw GemmaPlannerEngineError.runtimeUnavailable }

        let basePrompt = enableThinking ? GemmaPlannerPromptBuilder.strategicThinkingPrompt : systemPrompt
        let contextualPrompt = memoryWindow.augmentedSystemPrompt(basePrompt: basePrompt)
        if activeThinkingMode != enableThinking {
            try await runtime.reconfigureConversation(systemPrompt: contextualPrompt, enableThinking: enableThinking)
            activeThinkingMode = enableThinking
        }

        interruptedDuringActiveTurn = false
        let validAudioClips = request.audioClips.filter { !$0.wavData.isEmpty }
        let baselineCreated = await taskStore.recordedCreatedTasks().count
        let baselinePlans = await taskStore.recordedProposedPlans().count
        let rawReplyText: String
        do {
            rawReplyText = try await taskToolRegistry.withHandler(taskStore) {
                try Task.checkCancellation()
                if validAudioClips.count <= 1 { return try await runtime.send(parts: parts) }
                return try await Self.sendChunkedAudioRequest(
                    request, validAudioClips: validAudioClips, runtime: runtime,
                    systemPrompt: contextualPrompt, enableThinking: enableThinking
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let newlyCreated = Array((await taskStore.recordedCreatedTasks()).dropFirst(baselineCreated))
            let newPlans = Array((await taskStore.recordedProposedPlans()).dropFirst(baselinePlans))
            if !newlyCreated.isEmpty || !newPlans.isEmpty {
                OrbitoaEngineDiagnostics.logEngineFailure(
                    stage: "send_post_tool_recovered", configuration: activeConfiguration, error: error
                )
                let recovered = makeResponse(
                    rawReply: "", newlyCreated: newlyCreated, newPlans: newPlans, usedThinking: enableThinking
                )
                memoryWindow.recordTurn(userText: request.text, assistantReply: recovered.replyText)
                return recovered
            }
            OrbitoaEngineDiagnostics.logEngineFailure(stage: "send", configuration: activeConfiguration, error: error)
            if let engineError = error as? GemmaPlannerEngineError { throw engineError }
            throw GemmaPlannerEngineError.inferenceFailed(error.localizedDescription)
        }

        let newlyCreated = Array((await taskStore.recordedCreatedTasks()).dropFirst(baselineCreated))
        let newPlans = Array((await taskStore.recordedProposedPlans()).dropFirst(baselinePlans))
        let response = makeResponse(
            rawReply: rawReplyText, newlyCreated: newlyCreated, newPlans: newPlans, usedThinking: enableThinking
        )
        memoryWindow.recordTurn(userText: request.text, assistantReply: response.replyText)
        return response
    }

    private func makeResponse(
        rawReply: String,
        newlyCreated: [GemmaCreatedTaskResult],
        newPlans: [GemmaProposedActionPlan],
        usedThinking: Bool
    ) -> GemmaInferenceResponse {
        let sanitized = GemmaThoughtSanitizer.stripThoughtBlocks(from: rawReply)
        let finalReply: String
        if !newPlans.isEmpty && GemmaInferenceResponse.isDegradedReply(sanitized) {
            finalReply = GemmaInferenceResponse.planPreviewConfirmationText(for: newPlans)
        } else if !newlyCreated.isEmpty && GemmaInferenceResponse.isDegradedReply(sanitized) {
            finalReply = GemmaInferenceResponse.positiveConfirmationText(for: newlyCreated)
        } else {
            finalReply = sanitized.isEmpty ? rawReply : sanitized
        }
        return GemmaInferenceResponse(
            replyText: finalReply, usedCPUFallbackForVision: didFallbackToCPUVision,
            usedCPUBackendFallback: didFallbackToCPUBackend,
            wasInterruptedByMemoryWarning: interruptedDuringActiveTurn,
            createdTasks: newlyCreated, proposedPlans: newPlans, usedThinkingMode: usedThinking
        )
    }

    /// Resets conversation history while keeping the underlying loaded model ready.
    public func resetConversation() async throws {
        guard let runtime, isSessionLoaded else { throw GemmaPlannerEngineError.runtimeUnavailable }
        memoryWindow.clear()
        do {
            try await runtime.resetConversation(systemPrompt: systemPrompt)
            activeThinkingMode = false
        } catch let engineError as GemmaPlannerEngineError {
            OrbitoaEngineDiagnostics.logEngineFailure(
                stage: "resetConversation", configuration: activeConfiguration, error: engineError
            )
            await releaseSession()
            throw engineError
        } catch {
            OrbitoaEngineDiagnostics.logEngineFailure(
                stage: "resetConversation", configuration: activeConfiguration, error: error
            )
            await releaseSession()
            throw GemmaPlannerEngineError.inferenceFailed(error.localizedDescription)
        }
    }

    /// Releases native runtime handles so memory can be reclaimed cleanly.
    public func releaseSession() async {
        await runtime?.close()
        memoryWindow.clear()
        isSessionLoaded = false
        loadedModelPath = nil
        activeConfiguration = nil
    }

    /// Responds to iOS low-memory warnings by incrementing count and releasing the runtime session.
    public func handleMemoryWarning() async {
        memoryWarningCount += 1
        interruptedDuringActiveTurn = true
        await releaseSession()
    }

    private func candidateConfigurations(for canonicalPath: String) -> [GemmaRuntimeConfiguration] {
        let specs: [(preferCPUVision: Bool, forceCPU: Bool)] = deviceCapabilities.isSimulator
            ? [(true, true)] : [(false, false), (true, false), (true, true)]
        return specs.map { spec in
            let options = GemmaBackendSelectionOptions(
                isSimulator: deviceCapabilities.isSimulator, preferCPUForVision: spec.preferCPUVision,
                forceCPUBackend: spec.forceCPU, maxNumTokens: GemmaRuntimeConfiguration.maximumSafeNumTokens,
                cacheDir: cacheDirectoryOverride
            )
            return GemmaRuntimeConfiguration.resolve(modelPath: canonicalPath, options: options)
        }
    }

    private static func sendChunkedAudioRequest(
        _ request: GemmaMultimodalRequest, validAudioClips: [GemmaAudioClip],
        runtime: any GemmaInferenceRuntime, systemPrompt: String, enableThinking: Bool
    ) async throws -> String {
        let total = validAudioClips.count
        var accumulatedContext: [String] = []
        accumulatedContext.reserveCapacity(max(0, total - 1))
        for index in 0 ..< (total - 1) {
            try Task.checkCancellation()
            let prompt = "Audio part \(index + 1) of \(total): list EVERY task, deliverable, "
                + "subtask, milestone, and timing detail mentioned as concise bullet points without omitting items."
            let chunkReply = try await runtime.send(parts: [.audio(validAudioClips[index].wavData), .text(prompt)])
            let trimmed = GemmaThoughtSanitizer.stripThoughtBlocks(from: chunkReply)
            if !trimmed.isEmpty { accumulatedContext.append(trimmed) }
            do {
                try await runtime.reconfigureConversation(systemPrompt: systemPrompt, enableThinking: enableThinking)
            } catch {
                OrbitoaEngineDiagnostics.logEngineFailure(stage: "chunkReset", configuration: nil, error: error)
            }
        }

        try Task.checkCancellation()
        let lastClip = validAudioClips[total - 1]
        let imageParts = request.images.filter { !$0.isEmpty }.map { GemmaMessagePart.image($0) }
        let trimmedUserText = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let basePrompt = trimmedUserText.isEmpty ? request.defaultMediaPrompt : trimmedUserText
        let finalPrompt = accumulatedContext.isEmpty
            ? basePrompt
            : "Earlier audio context:\n\(accumulatedContext.joined(separator: "\n"))\n\n\(basePrompt)"

        var finalParts: [GemmaMessagePart] = []
        finalParts.reserveCapacity(imageParts.count + 2)
        finalParts.append(contentsOf: imageParts)
        finalParts.append(.audio(lastClip.wavData))
        finalParts.append(.text(finalPrompt))
        return try await runtime.send(parts: finalParts)
    }

    private func markLoaded(path: String, configuration: GemmaRuntimeConfiguration) {
        isSessionLoaded = true
        loadedModelPath = path
        activeConfiguration = configuration
        activeThinkingMode = configuration.enableThinking
        didFallbackToCPUVision = !deviceCapabilities.isSimulator && configuration.visionBackend == .cpu
        didFallbackToCPUBackend = !deviceCapabilities.isSimulator && configuration.backend == .cpu
    }

    private func clearLoadedState() {
        isSessionLoaded = false
        didFallbackToCPUVision = false
        didFallbackToCPUBackend = false
        loadedModelPath = nil
        activeConfiguration = nil
    }
}
