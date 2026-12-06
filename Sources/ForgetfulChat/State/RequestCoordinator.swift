// RequestCoordinator.swift — owns one bounded provider attempt between the store and transports.
// It consumes captured request snapshots only; mutable settings are never read during an attempt.
import Foundation

#if FORGETFULCHAT_SMOKE_TRACE
/// Emits timing and byte counts only in the opt-in synthetic GUI diagnostic build.
func recordSmokeTrace(_ stage: String, count: Int = 0) {
    guard ProcessInfo.processInfo.environment["FORGETFULCHAT_SMOKE_TRACE"] == "1" else { return }
    let milliseconds = Int(ProcessInfo.processInfo.systemUptime * 1000)
    FileHandle.standardError.write(Data("FC_SMOKE \(milliseconds) \(stage) \(count)\n".utf8))
}
#endif

/// Bounded remote file bytes returned only for an explicit Save action.
/// Its shared-budget reservation remains active until `releaseAssetForSave` is called.
public struct SaveAssetResult: Sendable {
    /// Downloaded bytes for the user-approved destination.
    public let bytes: Data
    /// Server-provided MIME type, when available.
    public let contentType: String?
    /// Final URL after the bounded same-origin redirect policy.
    public let finalURL: URL
    fileprivate let reservation: Reservation
}

/// Safe user-facing failure from an explicit remote file fetch.
public struct SaveAssetError: Error, Sendable {
    /// Sanitized notice that omits private URL components, headers and response content.
    public let notice: ErrorNotice

    /// Creates a typed save error for a sanitized internal notice.
    fileprivate init(notice: ErrorNotice) {
        self.notice = notice
    }
}

/// Bridges MainActor cancellation to a stream handle that is installed by the off-main consumer.
/// The lock closes the race where Stop arrives before `StreamTransport.start` returns its handle.
private final class AttemptCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: (any StreamHandle)?
    private var cancelled = false

    /// Installs the active stream and immediately cancels it if Stop already won the race.
    func install(_ handle: any StreamHandle) {
        lock.lock()
        self.handle = handle
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel { handle.cancel() }
    }

    /// Records Stop and cancels any currently installed stream exactly once.
    func cancel() {
        lock.lock()
        cancelled = true
        let handle = self.handle
        lock.unlock()
        handle?.cancel()
    }

    /// Drops the stream reference after the consumer has completed its request.
    func clear() {
        lock.lock()
        handle = nil
        lock.unlock()
    }
}

/// MainActor engine for chat SSE, image-generation and model-discovery attempts.
/// Chat and image attempts use OperationEngine callbacks; model discovery returns an explicit result.
/// Each consumer task owns its parser, extractor, buffers and terminal decision locally; only
/// observer callbacks hop back to MainActor. Images are decoded off-main and delivered as saveable parts.
@MainActor
public final class RequestCoordinator: OperationEngine {
    /// One per-chat attempt's task and the bridge used to cancel its off-main stream consumer.
    private struct ActiveAttempt {
        let opToken: UUID
        let task: Task<Void, Never>
        let cancellation: AttemptCancellation
    }

    /// The single terminal outcome returned by one consumer task.
    private struct AttemptResult {
        let outcome: OperationOutcome
        /// Reservation remains active through decoded-image delivery and retained-state reconciliation.
        var reservation: Reservation? = nil
        /// Predecoded, saveable image delivered directly to the store without decoding on MainActor.
        var decodedImage: ImagePart? = nil
        /// Complete bounded tool JSON, withheld until the final MainActor cancellation and identity check.
        var imageToolArguments: String? = nil
    }

    private let transport: any StreamTransport
    private let assetTransfer: (any AssetTransfer)?
    private let budget: MemoryBudget
    private var attempts: [UUID: ActiveAttempt] = [:]

    /// Creates the engine with explicit transport, optional external-asset transfer, and shared budget.
    public init(
        transport: any StreamTransport = EphemeralStreamTransport(),
        assetTransfer: (any AssetTransfer)? = EphemeralAssetTransfer(),
        budget: MemoryBudget = MemoryBudget()
    ) {
        self.transport = transport
        self.assetTransfer = assetTransfer
        self.budget = budget
    }

    /// Starts one attempt using only its captured snapshot; duplicate per-chat starts fail safely.
    public func start(handle: OperationHandle, observer: any OperationObserver) {
        guard attempts[handle.chatID] == nil else {
            observer.didFinish(handle: handle, outcome: .failed(Self.notice(
                "This chat already has an active request. Stop it before starting another.",
                kind: .transport("operation-already-active")
            )))
            return
        }

        let cancellation = AttemptCancellation()
        let transport = self.transport
        let assetTransfer = self.assetTransfer
        let budget = self.budget
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            let result = await Self.execute(
                handle: handle,
                observer: observer,
                transport: transport,
                assetTransfer: assetTransfer,
                budget: budget,
                cancellation: cancellation
            )
            await self?.finish(handle: handle, observer: observer, result: result)
        }
        attempts[handle.chatID] = ActiveAttempt(opToken: handle.opToken, task: task, cancellation: cancellation)
    }

    /// Uses the same ephemeral transport and budget for an explicitly requested voice-list GET.
    public func discoverAudioVoices(provider: AudioProviderConfig) async throws -> [String] {
        try await AudioProviderClient(transport: transport, budget: budget).discoverVoices(provider: provider)
    }

    /// Cancels the active attempt for a chat, including cancellation before stream-handle installation.
    public func cancel(chatID: UUID) {
        guard let attempt = attempts[chatID] else { return }
        attempt.cancellation.cancel()
        attempt.task.cancel()
    }

    /// Fetches one safe external file for explicit Save and holds its shared-budget reservation in the result.
    /// Release the returned result after saving, canceling the save, or discarding its bytes.
    public func fetchAssetForSave(
        url: URL,
        maxBytes: Int,
        originatingEndpoint: URL? = nil
    ) async throws -> SaveAssetResult {
        guard maxBytes > 0, maxBytes <= Limits.fileCardDownloadMaxBytes else {
            throw BudgetError.overReservation
        }
        guard FileSuffixes.isAllowed(url.path),
              Self.isValidSaveAssetURL(url, originatingEndpoint: originatingEndpoint) else {
            throw SaveAssetError(notice: Self.notice("The file URL does not meet the external asset security policy.", kind: .transport("invalid-asset-url")))
        }
        guard let assetTransfer else {
            throw SaveAssetError(notice: Self.notice("External file fetching is unavailable for this session.", kind: .transport("asset-transfer-unavailable")))
        }

        let reservation = try await budget.reserveFileDownload(bytes: Int64(maxBytes))
        do {
            try Task.checkCancellation()
            let result = try await assetTransfer.fetch(AssetRequest(
                url: url,
                maxBytes: maxBytes,
                timeout: Double(Limits.defaultChatTotalTimeout),
                maxRedirects: Limits.maxSameOriginAssetRedirects
            ))
            try Task.checkCancellation()
            guard result.bytes.count <= maxBytes else {
                throw SaveAssetError(notice: Self.notice("The remote file exceeded its download size limit.", kind: .transport("asset-too-large")))
            }
            return SaveAssetResult(
                bytes: result.bytes,
                contentType: result.contentType,
                finalURL: result.finalURL,
                reservation: reservation
            )
        } catch {
            await budget.release(reservation)
            if let saveError = error as? SaveAssetError { throw saveError }
            if Task.isCancelled { throw CancellationError() }
            throw SaveAssetError(notice: Self.mapSaveAssetError(error))
        }
    }

    /// Releases the shared-budget reservation kept by a successful explicit Save fetch.
    public func releaseAssetForSave(_ result: SaveAssetResult) async {
        await budget.release(result.reservation)
    }

    /// Discovers models through the current transport, reserving the bounded response ceiling until termination.
    /// The reservation is released once on success, transport or parse failure, cancellation, and timeout.
    public func discoverModels(provider: ProviderConfig) async throws -> ModelDiscoveryResult {
        let transport = self.transport
        let budget = self.budget
        try Task.checkCancellation()

        // Discovery's 4 MiB wire cap fits the shared response category; reserve the full cap before transport starts.
        let reservation = try await budget.reserve(
            kind: .chatResponse,
            bytes: Int64(Limits.discoveryBodyMaxBytes)
        )
        do {
            // Cancellation during the budget actor hop must release admission without starting network work.
            try Task.checkCancellation()
            let result = try await ModelDiscovery(transport: transport).discover(provider: provider)
            try Task.checkCancellation()
            await budget.release(reservation)
            return result
        } catch {
            await budget.release(reservation)
            throw error
        }
    }

    /// Delivers one terminal callback after removing ownership; a Stop before this MainActor hop wins and drops any image payload.
    private func finish(handle: OperationHandle, observer: any OperationObserver, result: AttemptResult) async {
        if let active = attempts[handle.chatID], active.opToken == handle.opToken {
            attempts.removeValue(forKey: handle.chatID)
            let outcome = active.task.isCancelled ? OperationOutcome.stopped : result.outcome
            #if FORGETFULCHAT_SMOKE_TRACE
            if handle.kind == .chat {
                switch outcome {
                case .completed, .completedImage: recordSmokeTrace("chat.completed")
                case .stopped: recordSmokeTrace("chat.stopped")
                case .failed: recordSmokeTrace("chat.failed")
                }
            }
            #endif
            if case .stopped = outcome {
                observer.didFinish(handle: handle, outcome: outcome)
            } else if let image = result.decodedImage,
                      case .completedImage(let originalBytes) = result.outcome {
                observer.didFinishDecodedImage(handle: handle, image: image, originalBytes: originalBytes)
            } else {
                if let arguments = result.imageToolArguments,
                   case .completed(finishReason: "tool_calls") = outcome {
                    observer.didReceiveImageToolCall(handle: handle, arguments: arguments)
                }
                observer.didFinish(handle: handle, outcome: outcome)
            }
        }
        if let reservation = result.reservation {
            await budget.release(reservation)
        }
    }

    /// Performs admission, transport and parsing off MainActor, then returns a single terminal result.
    private static func execute(
        handle: OperationHandle,
        observer: any OperationObserver,
        transport: any StreamTransport,
        assetTransfer: (any AssetTransfer)?,
        budget: MemoryBudget,
        cancellation: AttemptCancellation
    ) async -> AttemptResult {
        guard !Task.isCancelled else { return AttemptResult(outcome: .stopped) }

        // Reserve before encoding the captured request body or starting transport; the request itself is capped at 10 MiB.
        // Chat reserves the complete bounded SSE ceiling. Images first reserve bounded byte buffers;
        // actual pixel storage is admitted from uncached metadata immediately before decoding.
        let requestPeak = Int64(Limits.requestBodyMaxBytes)
        let operationPeak: Int64
        if handle.kind == .chat {
            let (peak, overflow) = Int64(Limits.chatSSEBodyMaxBytes).addingReportingOverflow(requestPeak)
            guard !overflow else { return AttemptResult(outcome: .failed(Self.notice(
                "The request could not reserve safe session memory.", kind: .transport("memory-budget-exceeded")
            ))) }
            operationPeak = peak
        } else {
            // At worst, the JSON response, decoded source asset, decoded pixels, converted save payload,
            // and encoded request coexist while ImageIO materializes a GIF/HEIF result.
            let (sourceAndPixels, sourceOverflow) = Int64(Limits.imageResponseMaxBytes)
                .addingReportingOverflow(Int64(Limits.perAssetMaxBytes))
            let (withSavePayload, saveOverflow) = sourceAndPixels.addingReportingOverflow(Int64(Limits.perAssetMaxBytes))
            let (fixedPeak, peakOverflow) = withSavePayload.addingReportingOverflow(requestPeak)
            guard !sourceOverflow, !saveOverflow, !peakOverflow else {
                return AttemptResult(outcome: .failed(Self.notice(
                    "The image request could not reserve safe session memory.", kind: .transport("memory-budget-exceeded")
                )))
            }
            // Pixel memory is admitted from actual source metadata immediately before decode.
            // Do not let a pending image monopolize capacity needed by concurrent speech.
            operationPeak = fixedPeak
        }
        let reservation: Reservation
        do {
            reservation = try await budget.reserveOperationPeak(bytes: operationPeak)
        } catch {
            if Task.isCancelled {
                return AttemptResult(outcome: .stopped)
            }
            return AttemptResult(outcome: .failed(Self.notice(
                "There is not enough session memory for this request. Free memory by removing retained content and try again.",
                kind: .transport("memory-budget-exceeded")
            )))
        }
        if Task.isCancelled {
            return AttemptResult(outcome: .stopped, reservation: reservation)
        }

        let request: StreamRequest
        do {
            request = try makeRequest(for: handle)
        } catch {
            return AttemptResult(outcome: .failed(Self.notice(
                "The captured request could not be prepared. Review the selected provider and retry.",
                kind: .transport("invalid-request")
            )), reservation: reservation)
        }

        // Cancellation during the actor hop must release admission without starting any network work.
        let result: AttemptResult
        if Task.isCancelled {
            result = AttemptResult(outcome: .stopped, reservation: reservation)
        } else {
            let consumed = await consume(
                handle: handle,
                request: request,
                observer: observer,
                transport: transport,
                assetTransfer: assetTransfer,
                budget: budget,
                cancellation: cancellation
            )
            if Task.isCancelled {
                result = AttemptResult(outcome: .stopped, reservation: reservation)
            } else if let image = consumed.decodedImage,
                      case .completedImage(let originalBytes) = consumed.outcome {
                let (sourceBytes, sourceOverflow) = Int64(exactly: originalBytes.count)
                    .map { ($0, false) } ?? (0, true)
                let (convertedBytes, convertedOverflow) = Int64(exactly: image.data.count)
                    .map { ($0, false) } ?? (0, true)
                let (transferBytes, transferOverflow) = sourceBytes.addingReportingOverflow(convertedBytes)
                if sourceOverflow || convertedOverflow || transferOverflow || transferBytes <= 0 {
                    result = AttemptResult(outcome: .failed(Self.notice(
                        "The generated image could not be admitted to session memory.",
                        kind: .transport("memory-budget-exceeded")
                    )), reservation: reservation)
                } else {
                    do {
                        // consume() has returned, so JSON, ImageIO pixel and conversion scratch buffers are gone.
                        // Shrink atomically while source and saveable bytes remain live through store reconciliation.
                        let transferReservation = try await budget.shrinkOperationPeak(reservation, to: transferBytes)
                        result = AttemptResult(
                            outcome: consumed.outcome,
                            reservation: transferReservation,
                            decodedImage: image
                        )
                    } catch {
                        result = AttemptResult(outcome: .failed(Self.notice(
                            "The generated image could not be admitted to session memory.",
                            kind: .transport("memory-budget-exceeded")
                        )), reservation: reservation)
                    }
                }
            } else {
                result = AttemptResult(outcome: consumed.outcome, reservation: reservation,
                                       imageToolArguments: consumed.imageToolArguments)
            }
        }
        return result
    }

    /// Resolves a snapshot URL and encodes its already-resolved body before any transport is started.
    private static func makeRequest(for handle: OperationHandle) throws -> StreamRequest {
        let snapshot = handle.snapshot
        let url = try resolveOperation(base: snapshot.baseURL, relative: snapshot.operationPath)
        let body = try JsonHelpers.data(from: .object(snapshot.body))
        guard body.count <= Limits.requestBodyMaxBytes else { throw RequestBuildError.bodyTooLarge(body.count) }
        let isChat = handle.kind == .chat
        return StreamRequest(
            url: url,
            method: "POST",
            headers: snapshot.headers,
            body: body,
            firstByteTimeout: snapshot.timeouts.firstByte,
            idleTimeout: snapshot.timeouts.idle,
            totalTimeout: snapshot.timeouts.total,
            maxBodyBytes: isChat ? Limits.chatSSEBodyMaxBytes : Limits.imageResponseMaxBytes,
            redirectPolicy: .reject
        )
    }

    /// Consumes a bounded stream and maps EOF, provider terminals, Stop and failures to one outcome.
    private static func consume(
        handle: OperationHandle,
        request: StreamRequest,
        observer: any OperationObserver,
        transport: any StreamTransport,
        assetTransfer: (any AssetTransfer)?,
        budget: MemoryBudget,
        cancellation: AttemptCancellation
    ) async -> AttemptResult {
        guard !Task.isCancelled else { return AttemptResult(outcome: .stopped) }
        let stream = transport.start(request)
        cancellation.install(stream)
        defer { cancellation.clear(); stream.cancel() }

        var parser = SseParser()
        let extractor = ThoughtExtractor(profile: handle.snapshot.thoughtProfile)
        var responseData = Data()
        var responseByteCount = 0
        var answerByteCount = 0
        var sawSuccessfulHeaders = false
        var responseStatus: Int?
        var sawDone = false
        var finishReason: String?
        var failure: OperationOutcome?
        let advertisesImageTool = ImageToolCallAccumulator.isAdvertised(in: handle.snapshot.body)
        var imageToolCall = ImageToolCallAccumulator()

        do {
            for try await event in stream.events {
                if Task.isCancelled {
                    if handle.kind == .chat {
                        let tail = extractor.finish()
                        _ = await append(tail, answerBytes: &answerByteCount, handle: handle, observer: observer)
                    }
                    return AttemptResult(outcome: .stopped)
                }
                switch event {
                case .headers(let status, _):
                    #if FORGETFULCHAT_SMOKE_TRACE
                    if handle.kind == .chat { recordSmokeTrace("chat.headers", count: status) }
                    #endif
                    responseStatus = status
                    guard (200...299).contains(status) else { continue }
                    guard !sawSuccessfulHeaders else { continue }
                    sawSuccessfulHeaders = true
                    // didBeginStreaming is emitted exactly once, and only after successful HTTP response headers.
                    await MainActor.run { observer.didBeginStreaming(handle: handle) }
                case .bytes(let data):
                    #if FORGETFULCHAT_SMOKE_TRACE
                    if handle.kind == .chat { recordSmokeTrace("chat.bytes", count: data.count) }
                    #endif
                    guard sawSuccessfulHeaders else {
                        failure = .failed(Self.notice(
                            "The provider response arrived before valid HTTP headers.",
                            kind: .transport("invalid-response-order")
                        ))
                        break
                    }
                    if handle.kind == .chat {
                        for token in parser.feed(data) {
                            switch token {
                            case .comment:
                                continue
                            case .done:
                                sawDone = true
                            case .oversizeEvent:
                                failure = .failed(Self.notice(
                                    "A provider event exceeded the 1 MiB event limit. Reduce provider output and retry.",
                                    kind: .transport("event-too-large")
                                ))
                            case .invalidUTF8:
                                failure = .failed(Self.notice(
                                    "The provider stream contained invalid UTF-8 and was stopped.",
                                    kind: .transport("invalid-utf8")
                                ))
                            case .event(let payload):
                                switch SseChunkDecoder.decode(payload) {
                                case .malformed:
                                    failure = .failed(Self.notice(
                                        "The provider sent a malformed streaming event. Check its Chat Completions SSE response.",
                                        kind: .transport("malformed-stream")
                                    ))
                                case .providerError:
                                    failure = .failed(Self.notice(
                                        "The provider reported an error in its streaming response. Review provider settings and retry.",
                                        kind: .transport("provider-stream-error")
                                    ))
                                case .ok(let chunk) where !chunk.isKeepalive:
                                    for choice in chunk.choices where choice.index == 0 {
                                        let output = extractor.feed(delta: choice.delta)
                                        let appended = await append(output, answerBytes: &answerByteCount, handle: handle, observer: observer)
                                        if appended { failure = .failed(Self.notice(
                                            "The answer exceeded the 8 MiB text limit. The received partial answer was retained.",
                                            kind: .transport("answer-too-large")
                                        )) }
                                        let hasToolData = choice.delta["tool_calls"] != nil || choice.delta["function_call"] != nil || choice.finishReason == "tool_calls"
                                        if hasToolData && !advertisesImageTool {
                                            failure = .failed(Self.notice(
                                                "This model requested unsupported tool/function calling. Disable tools or choose a model that returns plain text.",
                                                kind: .transport("unsupported-tools")
                                            ))
                                        } else if hasToolData {
                                            do {
                                                guard choice.delta["function_call"] == nil else { throw ImageToolCallError.invalid }
                                                if let calls = choice.delta["tool_calls"] {
                                                    // A tool fragment after an earlier finish marker is not a complete valid stream.
                                                    guard finishReason == nil else { throw ImageToolCallError.invalid }
                                                    try imageToolCall.append(calls)
                                                }
                                            } catch {
                                                failure = .failed(Self.notice(
                                                    "The model returned an invalid or oversized image tool call. Review the image instructions and try again.",
                                                    kind: .transport("invalid-image-tool-call")
                                                ))
                                            }
                                        }
                                        if let reason = choice.finishReason {
                                            if imageToolCall.hasCall, let previous = finishReason, previous != reason {
                                                failure = .failed(Self.notice(
                                                    "The model returned conflicting image tool completion markers. Try the request again.",
                                                    kind: .transport("invalid-image-tool-call")
                                                ))
                                            }
                                            finishReason = reason
                                        }
                                    }
                                case .ok:
                                    break
                                }
                            }
                            if failure != nil { break }
                        }
                    } else {
                        let (newCount, overflow) = responseByteCount.addingReportingOverflow(data.count)
                        guard !overflow, newCount <= Limits.imageResponseMaxBytes else {
                            responseByteCount = overflow ? Int.max : newCount
                            failure = .failed(Self.notice(
                                "The image provider response exceeded the 48 MiB response limit.",
                                kind: .transport("image-response-too-large")
                            ))
                            break
                        }
                        responseByteCount = newCount
                        responseData.append(data)
                    }
                case .eof:
                    #if FORGETFULCHAT_SMOKE_TRACE
                    if handle.kind == .chat { recordSmokeTrace("chat.eof") }
                    #endif
                    if handle.kind == .chat {
                        for token in parser.endOfStream() {
                            if token == .invalidUTF8 {
                                failure = .failed(Self.notice(
                                    "The provider stream ended with invalid UTF-8.",
                                    kind: .transport("invalid-utf8")
                                ))
                            }
                        }
                    }
                    break
                }
                if failure != nil { break }
                if sawDone { break }
                if case .eof = event { break }
            }
        } catch {
            if Task.isCancelled || Self.isCancelled(error) {
                if handle.kind == .chat {
                    let tail = extractor.finish()
                    _ = await append(tail, answerBytes: &answerByteCount, handle: handle, observer: observer)
                }
                return AttemptResult(outcome: .stopped)
            }
            failure = .failed(Self.mapTransportError(error, snapshot: handle.snapshot))
        }

        if Task.isCancelled {
            if handle.kind == .chat {
                let tail = extractor.finish()
                _ = await append(tail, answerBytes: &answerByteCount, handle: handle, observer: observer)
            }
            return AttemptResult(outcome: .stopped)
        }
        if let failure {
            if handle.kind == .chat {
                let tail = extractor.finish()
                _ = await append(tail, answerBytes: &answerByteCount, handle: handle, observer: observer)
            }
            return AttemptResult(outcome: failure)
        }
        guard sawSuccessfulHeaders else {
            let notice = responseStatus.map { Self.httpNotice(status: $0, body: Data(), snapshot: handle.snapshot) }
                ?? Self.notice("The provider connection ended before a successful response began.", kind: .transport("invalid-response"))
            return AttemptResult(outcome: .failed(notice))
        }

        if handle.kind == .image {
            do {
                let bytes = try await decodeImageResponse(responseData, snapshot: handle.snapshot, assetTransfer: assetTransfer)
                try Task.checkCancellation()
                let pixelCount = try ImageDecoding.decodedPixelCount(bytes)
                let pixels: Reservation
                do { pixels = try await budget.reserveOperationPeak(bytes: Int64(pixelCount) * 4) }
                catch {
                    return AttemptResult(outcome: .failed(Self.notice(
                        "There is not enough session memory to decode this image. Wait for other tasks, request a smaller image, or raise Session memory limit in Settings.",
                        kind: .transport("memory-budget-exceeded")
                    )))
                }
                let decoded: DecodedImage
                do {
                    try Task.checkCancellation()
                    decoded = try ImageDecoding.decode(bytes, maxPixels: pixelCount)
                    // ImageIO pixel storage is local to decode; only encoded save bytes leave it.
                    await budget.release(pixels)
                } catch {
                    await budget.release(pixels)
                    throw error
                }
                try Task.checkCancellation()
                let image = ImagePart(
                    data: decoded.data,
                    mimeType: decoded.mimeType,
                    fileExtension: decoded.fileExtension,
                    pixelWidth: decoded.pixelWidth,
                    pixelHeight: decoded.pixelHeight
                )
                // Image APIs have no streaming finish reason; successful decode synthesizes `stop` in the typed outcome contract.
                return AttemptResult(outcome: .completedImage(bytes), decodedImage: image)
            } catch {
                if Task.isCancelled || Self.isCancelled(error) {
                    return AttemptResult(outcome: .stopped)
                }
                return AttemptResult(outcome: .failed(Self.mapImageError(error)))
            }
        }

        let tail = extractor.finish()
        let crossedLimit = await append(tail, answerBytes: &answerByteCount, handle: handle, observer: observer)
        if crossedLimit {
            return AttemptResult(outcome: .failed(Self.notice(
                "The answer exceeded the 8 MiB text limit. The received partial answer was retained.",
                kind: .transport("answer-too-large")
            )))
        }
        if imageToolCall.hasCall || finishReason == "tool_calls" {
            do {
                let arguments = try imageToolCall.completedArguments(finishReason: finishReason)
                return AttemptResult(outcome: .completed(finishReason: "tool_calls"), imageToolArguments: arguments)
            } catch {
                return AttemptResult(outcome: .failed(Self.notice(
                    "The model returned an incomplete or invalid image tool call. Review the image instructions and try again.",
                    kind: .transport("invalid-image-tool-call")
                )))
            }
        }
        if let finishReason {
            guard ["stop", "length", "content_filter"].contains(finishReason) else {
                return AttemptResult(outcome: .failed(Self.notice(
                    "The provider returned an unsupported finish reason. Review the model's streaming format.",
                    kind: .transport("unsupported-finish-reason")
                )))
            }
            return AttemptResult(outcome: .completed(finishReason: finishReason))
        }
        if sawDone {
            // A valid [DONE] is sufficient; synthesize stop only when the provider omitted finish_reason.
            return AttemptResult(outcome: .completed(finishReason: "stop"))
        }
        return AttemptResult(outcome: .failed(Self.notice(
            "The provider stream ended without a completion marker. Check the endpoint's SSE response and retry.",
            kind: .transport("interrupted-stream")
        )))
    }

    /// Enforces the decoded answer cap while retaining the scalar-aligned partial output required on failure.
    private static func append(
        _ output: ThoughtExtractor.Outcome,
        answerBytes: inout Int,
        handle: OperationHandle,
        observer: any OperationObserver
    ) async -> Bool {
        var answer = output.answer
        var exceeded = false
        if let text = answer {
            let (total, overflow) = answerBytes.addingReportingOverflow(text.utf8.count)
            if overflow || total > Limits.answerTextMaxBytes {
                let remaining = max(0, Limits.answerTextMaxBytes - answerBytes)
                answer = utf8Prefix(text, maxBytes: remaining)
                answerBytes = Limits.answerTextMaxBytes
                exceeded = true
            } else {
                answerBytes = total
            }
        }
        if output.thought?.isEmpty == false || answer?.isEmpty == false {
            await MainActor.run {
                #if FORGETFULCHAT_SMOKE_TRACE
                recordSmokeTrace("chat.append", count: answer?.utf8.count ?? 0)
                #endif
                observer.didAppend(handle: handle, thought: output.thought, answer: answer)
            }
        }
        return exceeded
    }

    /// Returns a scalar-aligned prefix that fits a UTF-8 byte allowance.
    private static func utf8Prefix(_ value: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        var result = String.UnicodeScalarView()
        var count = 0
        for scalar in value.unicodeScalars {
            let size = scalar.utf8.count
            guard count <= maxBytes - size else { break }
            result.append(scalar)
            count += size
        }
        return String(result)
    }

    /// Parses the first image result with separate wire-response and asset caps, then fetches only a policy-valid URL.
    /// The caller validates and decodes these bytes off MainActor before terminal delivery.
    private static func decodeImageResponse(
        _ data: Data,
        snapshot: RequestSnapshot,
        assetTransfer: (any AssetTransfer)?
    ) async throws -> Data {
        guard data.count <= Limits.imageResponseMaxBytes,
              let root = try JsonHelpers.decodeObject(data: data, maxDepth: 16) else {
            throw ImageResponseFailure.invalidEnvelope
        }
        if snapshot.imageAPIFormat == .mflux {
            guard root["type"] == .string("image"), case .string(let encoded)? = root["data"] else {
                throw ImageResponseFailure.invalidEnvelope
            }
            do { return try JsonHelpers.base64Decode(encoded, maxBytes: Limits.perAssetMaxBytes) }
            catch { throw ImageResponseFailure.invalidBase64 }
        }
        if snapshot.imageAPIFormat == .stableDiffusion {
            guard case .array(let items)? = root["images"],
                  case .string(let encoded)? = items.first else { throw ImageResponseFailure.invalidEnvelope }
            do { return try JsonHelpers.base64Decode(encoded, maxBytes: Limits.perAssetMaxBytes) }
            catch { throw ImageResponseFailure.invalidBase64 }
        }
        guard case .array(let items)? = root["data"],
              case .object(let image)? = items.first else { throw ImageResponseFailure.invalidEnvelope }
        if case .string(let encoded)? = image["b64_json"] {
            do { return try JsonHelpers.base64Decode(encoded, maxBytes: Limits.perAssetMaxBytes) }
            catch { throw ImageResponseFailure.invalidBase64 }
        }
        guard case .string(let address)? = image["url"],
              let transfer = assetTransfer else { throw ImageResponseFailure.assetUnavailable }
        guard let url = validatedAssetURL(address, snapshot: snapshot) else {
            throw ImageResponseFailure.invalidAssetURL
        }
        let result = try await transfer.fetch(AssetRequest(
            url: url,
            maxBytes: Limits.perAssetMaxBytes,
            timeout: snapshot.timeouts.total,
            maxRedirects: Limits.maxSameOriginAssetRedirects
        ))
        guard result.bytes.count <= Limits.perAssetMaxBytes else { throw ImageResponseFailure.assetTooLarge }
        return result.bytes
    }

    /// Rejects unsupported schemes, userinfo, HTTPS downgrade and HTTP not authorized by the captured endpoint.
    private static func validatedAssetURL(_ raw: String, snapshot: RequestSnapshot) -> URL? {
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.port.map({ (1...65_535).contains($0) }) ?? true,
              components.fragment == nil,
              let url = components.url else { return nil }
        let endpointScheme = snapshot.baseURL.scheme?.lowercased()
        if endpointScheme == "https" {
            guard scheme == "https" else { return nil }
        } else if scheme == "http" {
            let assetHost = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let endpointHost = snapshot.baseURL.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) ?? ""
            let assetIsLoopback = Self.isLoopback(assetHost)
            let endpointIsLoopback = Self.isLoopback(endpointHost)
            guard assetIsLoopback || (!endpointIsLoopback && endpointScheme == "http") else { return nil }
        } else if scheme != "https" {
            return nil
        }
        return url
    }

    /// Accepts safe HTTP(S) file URLs using the captured endpoint scheme; the legacy opt-in argument is ignored.
    public nonisolated static func isValidSaveAssetURL(
        _ url: URL, originatingEndpoint: URL?, permitsInsecureHTTP: Bool = true
    ) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.port.map({ (1...65_535).contains($0) }) ?? true,
              components.fragment == nil,
              scheme == "http" || scheme == "https" else { return false }
        let assetHost = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if let originatingEndpoint, originatingEndpoint.scheme?.lowercased() == "https" {
            return scheme == "https"
        }
        if scheme == "https" { return true }
        if isLoopback(assetHost) { return true }
        guard let originatingEndpoint,
              originatingEndpoint.scheme?.lowercased() == "http",
              let endpointHost = originatingEndpoint.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) else {
            return false
        }
        return !isLoopback(endpointHost)
    }

    /// Recognizes only loopback hosts for the explicit local-HTTP exception.
    private nonisolated static func isLoopback(_ host: String) -> Bool {
        host == "localhost" || host == "::1" || {
            let octets = host.split(separator: ".", omittingEmptySubsequences: false)
            return octets.count == 4 && octets.first == "127" && octets.allSatisfy { UInt8($0) != nil }
        }()
    }

    /// Maps arbitrary external-file failures to stable notices without exposing URLs, headers or response bodies.
    private static func mapSaveAssetError(_ error: any Error) -> ErrorNotice {
        guard let transport = error as? TransportError else {
            return notice("The remote file could not be fetched. Check the connection and retry.", kind: .transport("asset-fetch-failed"))
        }
        switch transport {
        case .http(let status, _):
            return notice("The remote file server returned HTTP \(status).", kind: .http(status, nil))
        case .bodyTooLarge:
            return notice("The remote file exceeded its download size limit.", kind: .transport("asset-too-large"))
        case .redirectRejected:
            return notice("The remote file redirected outside its permitted origin.", kind: .transport("asset-redirect-rejected"))
        case .firstByteTimeout, .idleTimeout, .totalTimeout:
            return notice("The remote file could not be fetched before its time limit.", kind: .transport("asset-fetch-timeout"))
        case .cancelled:
            return notice("The remote file fetch was cancelled.", kind: .transport("cancelled"))
        case .connection:
            return notice("The remote file could not be fetched. Check the connection and retry.", kind: .transport("asset-fetch-failed"))
        }
    }

    /// Maps an arbitrary transport-boundary error without assuming its concrete type.
    private static func mapTransportError(_ error: any Error, snapshot: RequestSnapshot) -> ErrorNotice {
        guard let transport = error as? TransportError else {
            return notice("The request failed because of a transport error. Check the connection and retry.", kind: .transport("request-failed"))
        }
        switch transport {
        case .firstByteTimeout:
            return notice("The provider did not respond before the first-byte deadline. Check the endpoint and retry.", kind: .timeout(.firstByte))
        case .idleTimeout:
            return notice("The provider stream was idle too long. Check the connection and retry.", kind: .timeout(.idle))
        case .totalTimeout:
            return notice("The request exceeded its total time limit. Retry or use a provider with a longer timeout.", kind: .timeout(.total))
        case .connection:
            return notice("The provider could not be reached. Check the endpoint and network connection.", kind: .transport("connection-failed"))
        case .http(let status, let body):
            return httpNotice(status: status, body: body, snapshot: snapshot)
        case .redirectRejected:
            return notice("The provider redirected a request that cannot be replayed safely. Edit the endpoint URL.", kind: .transport("redirect-rejected"))
        case .bodyTooLarge:
            return notice("The provider response exceeded its configured byte limit.", kind: .transport("response-too-large"))
        case .cancelled:
            return notice("The request was cancelled.", kind: .transport("cancelled"))
        }
    }

    /// Maps external-asset failures to stable labels without exposing signed URLs or arbitrary errors.
    private static func mapImageError(_ error: any Error) -> ErrorNotice {
        if let decodeError = error as? ImageDecodeError {
            return notice(decodeError.localizedDescription, kind: .transport("image-decode"))
        }
        if let failure = error as? ImageResponseFailure {
            switch failure {
            case .invalidEnvelope:
                return notice("The image provider returned an invalid JSON response. Check its image-generation endpoint.", kind: .transport("invalid-image-response"))
            case .invalidBase64:
                return notice("The image provider returned invalid or oversized base64 data.", kind: .transport("invalid-image-data"))
            case .assetUnavailable:
                return notice("The image provider returned a URL, but external asset fetching is unavailable.", kind: .transport("asset-transfer-unavailable"))
            case .invalidAssetURL:
                return notice("The image provider returned a URL that violates the external-asset security policy.", kind: .transport("invalid-asset-url"))
            case .assetTooLarge:
                return notice("The generated image exceeded the 32 MiB asset limit.", kind: .transport("asset-too-large"))
            }
        }
        if let transport = error as? TransportError {
            switch transport {
            case .totalTimeout, .firstByteTimeout, .idleTimeout:
                return notice("The generated image could not be fetched before its time limit.", kind: .transport("asset-fetch-timeout"))
            case .bodyTooLarge:
                return notice("The generated image exceeded the 32 MiB asset limit.", kind: .transport("asset-too-large"))
            case .http(let status, _):
                return notice("The external image server returned HTTP \(status). Check the provider's returned URL and retry.", kind: .http(status, nil))
            case .redirectRejected:
                return notice("The external image URL redirected outside its permitted origin.", kind: .transport("asset-redirect-rejected"))
            case .cancelled:
                return notice("The generated image fetch was cancelled.", kind: .transport("cancelled"))
            case .connection:
                return notice("The generated image could not be fetched. Check the connection and retry.", kind: .transport("asset-fetch-failed"))
            }
        }
        return notice("The generated image could not be fetched. Check the connection and retry.", kind: .transport("asset-fetch-failed"))
    }

    /// Extracts and sanitizes a bounded HTTP error without echoing captured secrets or request text.
    private static func httpNotice(status: Int, body: Data, snapshot: RequestSnapshot) -> ErrorNotice {
        let raw = JsonHelpers.extractErrorMessage(from: body) ?? ""
        var safe = raw.replacingOccurrences(of: #"<[^>]*>"#, with: " ", options: .regularExpression)
        let protected = sensitiveValues(in: snapshot).sorted { $0.count > $1.count }
        for value in protected {
            safe = safe.replacingOccurrences(of: value, with: "[redacted]")
        }
        // Provider error text may echo a signed external URL; preserve the path but discard its query.
        safe = safe.replacingOccurrences(
            of: #"(?i)(https?://[^\s/?#]+(?:/[^\s?#]*)?)\?[^\s\x22'<>)}\]]*"#,
            with: "$1?[redacted]",
            options: .regularExpression
        )
        safe = String(String.UnicodeScalarView(safe.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) || $0 == "\n" || $0 == "\t"
        })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if safe.isEmpty { safe = "The provider returned an error." }
        let prefix = "HTTP \(status): "
        let maximumDetail = max(0, Limits.errorDisplayMaxChars - prefix.count)
        if safe.count > maximumDetail { safe = String(safe.prefix(maximumDetail)) }
        return ErrorNotice(message: prefix + safe, kind: .http(status, safe))
    }

    /// Collects possible auth values and exact prompt/message strings from the captured snapshot.
    private static func sensitiveValues(in snapshot: RequestSnapshot) -> [String] {
        var values: [String] = snapshot.headers.compactMap { entry -> String? in
            let (key, value) = entry
            let lower = key.lowercased()
            guard !["content-type", "accept"].contains(lower) else { return nil }
            if lower == "authorization", value.lowercased().hasPrefix("bearer ") {
                return String(value.dropFirst("Bearer ".count))
            }
            return value
        }
        if let configuration = snapshot.providerConfiguration {
            if !configuration.auth.secret.isEmpty { values.append(configuration.auth.secret) }
            values += configuration.customHeaders.filter(\.sensitive).map(\.value).filter { !$0.isEmpty }
        }
        if case .array(let messages)? = snapshot.body["messages"] {
            for message in messages {
                guard case .object(let fields) = message else { continue }
                if case .string(let content)? = fields["content"] { values.append(content) }
                if case .array(let parts)? = fields["content"] {
                    for part in parts {
                        if case .object(let contentFields) = part,
                           case .string(let text)? = contentFields["text"] { values.append(text) }
                    }
                }
            }
        }
        if case .string(let prompt)? = snapshot.body["prompt"] { values.append(prompt) }
        return Array(Set(values.filter { !$0.isEmpty }))
    }

    /// Returns whether an arbitrary error is the known transport cancellation signal.
    private static func isCancelled(_ error: any Error) -> Bool {
        guard let transport = error as? TransportError else { return false }
        if case .cancelled = transport { return true }
        return false
    }

    /// Constructs an already-sanitized, bounded notice for local stable failures.
    private static func notice(_ message: String, kind: ErrorNotice.Kind) -> ErrorNotice {
        ErrorNotice(message: String(message.prefix(Limits.errorDisplayMaxChars)), kind: kind)
    }

    /// Failure categories for image-envelope parsing, bounded base64 and external-asset policy checks.
    private enum ImageResponseFailure: Error {
        case invalidEnvelope
        case invalidBase64
        case assetUnavailable
        case invalidAssetURL
        case assetTooLarge
    }
}
