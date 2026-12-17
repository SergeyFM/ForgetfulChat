// TranscriptViews.swift — native rendering, disclosures and markdown controls for chat messages.
import AppKit
import Combine
import ForgetfulChat
import SwiftUI
import ImageIO

/// Rotates a small pure-SwiftUI response indicator without AppKit progress-view layout.
/// AppKit-hosted `NSProgressIndicator` can re-enter SwiftUI layout and fail in constraint updates.
private struct WaitingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Uses a date-driven animation schedule so no view state mutates during layout.
    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(Color.secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(rotationDegrees(at: context.date)))
                .frame(width: 14, height: 14)
        }
    }

    /// Maps the animation date to one revolution every 0.9 seconds, or a fixed angle for reduced motion.
    private func rotationDegrees(at date: Date) -> Double {
        guard !reduceMotion else { return 0 }
        let cyclePosition = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9)
        return cyclePosition / 0.9 * 360
    }
}

/// Snapshot key for one terminal answer's detached companion-file parse.
private struct FileCardParsingRequest: Equatable, Sendable {
    let messageID: UUID
    let answer: String
    let isTerminal: Bool
}

/// Removes the platform disclosure's large vertical insets while retaining an accessible explicit toggle.
private struct CompactThoughtDisclosureStyle: DisclosureGroupStyle {
    /// Places the thought label and content two points apart without an automatic disclosure animation.
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { configuration.isExpanded.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                    configuration.label
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .reliableHelp(configuration.isExpanded ? "Collapse thoughts" : "Expand thoughts")
            .accessibilityLabel("Thought")
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded { configuration.content.padding(.leading, 14) }
        }
    }
}

/// Renders one user or assistant turn with role-specific layout and ephemeral disclosures.
struct MessageBubble: View {
    let message: Message
    let providers: [ProviderConfig]
    let imageProviders: [ImageProviderConfig]
    @ObservedObject var thoughtDisclosure: ThoughtDisclosureStore
    let appearance: SettingsStore.AppearanceDraft
    let isLatestAssistant: Bool
    let isBusy: Bool
    let onRetry: () -> Void
    let onRegenerate: () -> Void
    let onRegenerateWithCurrentSettings: () -> Void
    let onReviewSettings: () -> Void
    var onCancelQueued: () -> Void = {}
    let onSaveImage: (ImagePart) async throws -> Void
    let onSaveFile: (FileCard, FileCardSource, Bool, URL?) async throws -> Void
    let onOpenURL: (URL) -> Void
    let textActions: SelectedTextActions
    let onGenerateImage: (String) -> Void
    let canGenerateImage: Bool
    /// Opens the exact message-part position within its owning chat gallery when supplied.
    var onShowImage: ((Int, ImagePart) -> Void)? = nil
    /// Starts whole-answer speech through the owning-message callback after an explicit user action.
    let onSpeakBlock: (String) -> Void
    /// Displays message-scoped pause/resume and stop while reading or Voice Mode owns this reply.
    var isSpeechActive = false
    var isSpeechPaused = false
    var onPauseSpeech: () -> Void = {}
    var onStopSpeech: () -> Void = {}
    /// Reports stream-driven answer layout revisions so the chat can update its scroll anchor.
    var onTranscriptLayoutChange: ((UUID, UInt64) -> Void)? = nil
    @State private var parsedFileCards: [FileCard] = []
    @State private var parsedFileCardsGeneration = UUID()

    /// Places user turns at the trailing edge and renders assistant parts as native blocks.
    var body: some View {
        let answer = message.answerText
        let thought = message.thoughtText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isUser = message.role == .user
        let fileCardRequest = FileCardParsingRequest(
            messageID: message.id,
            answer: answer,
            isTerminal: messageStateIsTerminal(message.state)
        )
        HStack(alignment: .top, spacing: 0) {
            if isUser { Spacer(minLength: 24) }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 3) {
                if isUser {
                    HStack(spacing: 8) {
                        Text(imagePromptAttribution).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        if message.state == .queued {
                            Text("Queued").font(.caption).foregroundStyle(.secondary)
                            Button(action: onCancelQueued) { Image(systemName: "trash") }.buttonStyle(.borderless).font(.caption)
                                .reliableHelp("Delete Queued Prompt")
                                .accessibilityLabel("Delete queued prompt")
                                .accessibilityIdentifier(deleteMessageAccessibilityIdentifier(message.id))
                        } else {
                            Button { textActions.onDelete?() } label: { Image(systemName: "trash") }
                                .reliableHelp("Delete Message")
                                .buttonStyle(.link).font(.caption)
                                .accessibilityLabel("Delete message")
                                .accessibilityIdentifier(deleteMessageAccessibilityIdentifier(message.id))
                        }
                    }
                } else {
                    assistantAttribution
                }
                if isUser {
                    if !answer.isEmpty || message.photos.isEmpty {
                        SelectedTextView(text: answer, font: nativeAppearanceFont(appearance.messageFont, size: appearance.messageFontSize), actions: textActions)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(8)
                            .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                    }
                    ForEach(message.photos) { photo in
                        SentPhotoView(photo: photo)
                    }
                    if let notice = message.error { SanitizedErrorView(notice: notice, actions: textActions) }
                } else {
                    if thoughtDisclosureIsAvailable(hasThought: !thought.isEmpty) {
                        DisclosureGroup(isExpanded: Binding(
                                get: { thoughtDisclosure.isExpanded(for: message.id) },
                                set: { thoughtDisclosure.setExpanded($0, for: message.id) }
                            )) {
                                SelectedTextView(text: thought,
                                                 font: nativeAppearanceFont(appearance.messageFont, size: appearance.messageFontSize),
                                                 color: .secondaryLabelColor, actions: textActions.targetingThoughtSpeech(thought))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } label: {
                                Label("Thought", systemImage: "brain")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .disclosureGroupStyle(CompactThoughtDisclosureStyle())
                            .accessibilityLabel("Thought")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !answer.isEmpty {
                        MarkdownAnswerView(
                            source: transcriptAnswerForDisplay(answer),
                            messageID: message.id,
                            isTerminal: messageStateIsTerminal(message.state),
                            nativeFont: nativeAppearanceFont(appearance.messageFont, size: appearance.messageFontSize),
                            nativeCodeFont: nativeAppearanceFont(appearance.codeFont, size: appearance.codeFontSize),
                            actions: textActions,
                            onLayoutRevision: onTranscriptLayoutChange
                        )
                    } else if messageStateIsSending(message.state) && message.thoughtText.isEmpty {
                        WaitingIndicator()
                            .accessibilityLabel("Waiting for response")
                    }
                    ForEach(parsedFileCards) { card in
                        FileCardRow(
                            card: card,
                            sourceText: FileCardSource { [message] in message.answerText },
                            permitsInsecureHTTP: message.permitsInsecureAssetHTTP,
                            originatingEndpoint: message.providerBaseURL,
                            onSave: onSaveFile,
                            onOpenURL: onOpenURL
                        )
                    }
                    ForEach(Array(message.parts.enumerated()), id: \.offset) { entry in
                        MessageAuxiliaryPartView(part: entry.element, onSaveImage: onSaveImage, actions: textActions,
                            onShowImage: { image in
                                if let onShowImage { onShowImage(entry.offset, image) }
                                else if let nativeImage = NSImage(data: image.data) { ImagePreviewController.shared.show(nativeImage) }
                            })
                    }
                    if let prompt = message.candidatePrompt {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("Generation prompt").font(.caption)
                                Button { textActions.copy(prompt) } label: { Image(systemName: "doc.on.doc") }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Copy generation prompt")
                                    .reliableHelp("Copy generation prompt")
                            }
                            Text(verbatim: prompt)
                                .font(.callout.weight(.regular))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("candidate-generation-prompt")
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1).fill(.quaternary).frame(width: 2)
                        }
                        .padding(.vertical, 6)
                    }
                    HStack(spacing: 12) {
                        Button { textActions.copy(answer) } label: { Image(systemName: "doc.on.doc") }
                            .reliableHelp("Copy reply").accessibilityLabel("Copy reply").disabled(answer.isEmpty)
                        Button { onSpeakBlock(answer) } label: { Image(systemName: "speaker.wave.2") }
                            .reliableHelp("Speak answer").accessibilityLabel("Speak answer")
                            .accessibilityIdentifier(answerSpeakerAccessibilityIdentifier(message.id))
                            .disabled(transcriptAnswerForDisplay(answer).isEmpty && message.thoughtText.isEmpty)
                        if isSpeechActive {
                            Button(action: onPauseSpeech) { Image(systemName: isSpeechPaused ? "play.fill" : "pause.fill") }
                                .reliableHelp(isSpeechPaused ? "Resume Speech" : "Pause Speech")
                                .accessibilityLabel(isSpeechPaused ? "Resume Speech" : "Pause Speech")
                                .accessibilityIdentifier("audio-pause-message-\(message.id.uuidString)")
                            Button(action: onStopSpeech) { Image(systemName: "stop.fill") }
                                .reliableHelp("Stop Speech").accessibilityLabel("Stop Speech")
                                .accessibilityIdentifier("audio-stop-message-\(message.id.uuidString)")
                        }
                        Button(action: onRegenerate) { Image(systemName: "arrow.clockwise") }
                            .reliableHelp("Regenerate reply").accessibilityLabel("Regenerate reply")
                            .disabled(isBusy || message.requestSnapshot == nil)
                        Button { onGenerateImage(answer) } label: { Image(systemName: "photo.badge.plus") }
                            .reliableHelp("Generate Image").accessibilityLabel("Generate image from this reply")
                            .disabled(!canGenerateImage || answer.isEmpty)
                        Button { textActions.onDelete?() } label: { Image(systemName: "trash") }
                                .reliableHelp("Delete Message")
                            .accessibilityLabel("Delete message")
                            .accessibilityIdentifier(deleteMessageAccessibilityIdentifier(message.id))
                        if isLatestAssistant, !isBusy {
                            if message.requestSnapshot != nil, message.error?.isRetryable == true {
                                Button("Retry", action: onRetry)
                                    .reliableHelp("Retry Request")
                                    .accessibilityLabel("Retry request; this may incur a charge")
                            }
                            if message.error != nil, message.requestSnapshot == nil {
                                Text("To restart, attach the photo and send the request again.")
                            } else if message.error != nil {
                                Button("Use Current Settings", action: onRegenerateWithCurrentSettings).reliableHelp("Retry with Current Settings")
                            }
                            if message.error != nil, message.error?.isRetryable != true {
                                Button("Review Settings", action: onReviewSettings).reliableHelp("Review Settings")
                            }
                        }
                    }
                    .font(.callout).buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            .font(appearanceFont(appearance.messageFont, size: appearance.messageFontSize))
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: fileCardRequest) {
            await parseFileCards(for: fileCardRequest)
        }
    }

    /// Parses sendable answer text off the main actor and commits only the latest task result.
    private func parseFileCards(for request: FileCardParsingRequest) async {
        let generation = UUID()
        parsedFileCardsGeneration = generation
        guard request.isTerminal, !request.answer.isEmpty else {
            parsedFileCards = []
            return
        }
        let parsingTask = Task.detached(priority: .utility) { FileCardParser.parse(request.answer) }
        let cards = await withTaskCancellationHandler {
            await parsingTask.value
        } onCancel: {
            parsingTask.cancel()
        }
        guard !Task.isCancelled, parsedFileCardsGeneration == generation else { return }
        parsedFileCards = cards
    }

    /// Shows the provider and model captured for this specific assistant request.
    private var assistantAttribution: some View {
        HStack(spacing: 8) {
            Text("Assistant")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let snapshot = message.requestSnapshot {
                let providerName = imageProviders.first(where: { $0.id == snapshot.providerID })?.name
                    ?? providers.first(where: { $0.id == snapshot.providerID })?.name
                Text(providerName.map { "\($0) · \(snapshot.modelID)" } ?? snapshot.modelID)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel(providerName.map {
                        "Provider \($0), model \(snapshot.modelID)"
                    } ?? "Model \(snapshot.modelID)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Distinguishes image prompts from LLM messages and names their captured destination.
    private var imagePromptAttribution: String {
        guard let snapshot = message.requestSnapshot else {
            return message.generatedImagePrompt == nil ? "You" : "You → Image model"
        }
        let image = message.operationKind == .image
        let name = image ? (imageProviders.first { $0.id == snapshot.providerID }?.name ?? "Image model")
            : (providers.first { $0.id == snapshot.providerID }?.name ?? "LLM")
        let model = snapshot.modelID.isEmpty ? "" : " · \(snapshot.modelID)"
        return "You → \(image ? "Image model" : "LLM"): \(name)\(model)"
    }
}

/// Trims answer-edge line breaks and trailing display whitespace without changing retained transcript text or code indentation.
func transcriptAnswerForDisplay(_ answer: String) -> String {
    var display = answer.trimmingCharacters(in: .newlines)
    while display.last?.isWhitespace == true { display.removeLast() }
    return display
}

/// Returns the stable accessibility identifier used by one whole-answer speech action.
func answerSpeakerAccessibilityIdentifier(_ messageID: UUID) -> String {
    "audio-speak-answer-\(messageID.uuidString)"
}

/// Returns the stable accessibility identifier used by a transcript message's Delete action.
func deleteMessageAccessibilityIdentifier(_ messageID: UUID) -> String {
    "delete-message-\(messageID.uuidString)"
}

/// Retains per-message manual disclosure choices while applying the persisted initial visibility preference.
@MainActor
final class ThoughtDisclosureStore: ObservableObject {
    @Published private var expandedMessages: [UUID: Bool] = [:]
    private var manuallyOverridden = Set<UUID>()
    private var hidesByDefault = false

    /// Returns whether the identified thought panel is open, including its current default.
    func isExpanded(for messageID: UUID) -> Bool {
        expandedMessages[messageID] ?? !hidesByDefault
    }

    /// Initializes new thought panels and updates unmodified panels when the default preference changes.
    func synchronize(messages: [Message], hideByDefault: Bool = false) {
        let liveIDs = Set(messages.map(\.id))
        let preferenceChanged = hidesByDefault != hideByDefault
        hidesByDefault = hideByDefault
        if expandedMessages.keys.contains(where: { !liveIDs.contains($0) }) {
            expandedMessages = expandedMessages.filter { liveIDs.contains($0.key) }
        }
        manuallyOverridden.formIntersection(liveIDs)
        for message in messages {
            if expandedMessages[message.id] == nil || (preferenceChanged && !manuallyOverridden.contains(message.id)) {
                expandedMessages[message.id] = !hideByDefault && !message.thoughtText.isEmpty
            } else if !hideByDefault, !message.thoughtText.isEmpty, !manuallyOverridden.contains(message.id),
                      expandedMessages[message.id] != true {
                expandedMessages[message.id] = true
            }
        }
    }

    /// Retains an explicit user choice until that message leaves the transcript.
    func setExpanded(_ isExpanded: Bool, for messageID: UUID) {
        manuallyOverridden.insert(messageID)
        expandedMessages[messageID] = isExpanded
    }
}

/// Renders a parsed answer as native text, table and code-fence blocks.
private struct MarkdownAnswerView: View {
    let source: String
    let messageID: UUID
    let isTerminal: Bool
    let nativeFont: NSFont
    let nativeCodeFont: NSFont
    let actions: SelectedTextActions
    let onLayoutRevision: ((UUID, UInt64) -> Void)?
    @State private var presentation: TranscriptMarkdownPresentation

    /// Initializes the stable block model from the first available answer snapshot.
    init(source: String, messageID: UUID, isTerminal: Bool, nativeFont: NSFont,
         nativeCodeFont: NSFont, actions: SelectedTextActions,
         onLayoutRevision: ((UUID, UInt64) -> Void)?) {
        self.source = source
        self.messageID = messageID
        self.isTerminal = isTerminal
        self.nativeFont = nativeFont
        self.nativeCodeFont = nativeCodeFont
        self.actions = actions
        self.onLayoutRevision = onLayoutRevision
        _presentation = State(initialValue: TranscriptMarkdownPresentation(source: source, isTerminal: isTerminal))
    }

    /// Renders completed Markdown blocks beside one incrementally updated plain-text tail.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(presentation.displayBlocks.enumerated()), id: \.offset) { entry in
                MarkdownBlockView(block: entry.element, nativeFont: nativeFont,
                                  nativeCodeFont: nativeCodeFont, actions: actions)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .onAppear { onLayoutRevision?(messageID, presentation.layoutRevision) }
        .onChange(of: source) { _, _ in updatePresentation() }
        .onChange(of: isTerminal) { _, _ in updatePresentation() }
        .onChange(of: presentation.layoutRevision) { _, revision in
            onLayoutRevision?(messageID, revision)
        }
    }

    /// Commits the newest answer suffix while preserving already completed block identities.
    private func updatePresentation() {
        var updated = presentation
        if updated.update(source: source, isTerminal: isTerminal) { presentation = updated }
    }
}

/// Adapts one core Markdown block to native SwiftUI text, grid or copyable code.
private struct MarkdownBlockView: View {
    @State private var tableWidth: CGFloat = 600
    let block: MarkdownBlock
    let nativeFont: NSFont
    let nativeCodeFont: NSFont
    let actions: SelectedTextActions

    /// Preserves the parser's block types and delegates inline styling to the core renderer.
    @ViewBuilder var body: some View {
        switch block {
        case .heading:
            textBlock(block)
                .font(.headline.weight(.semibold))
        case .paragraph:
            textBlock(block)
        case .quote:
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(.quaternary).frame(width: 3)
                textBlock(block).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
        case .list:
            textBlock(block)
        case .table(let headerRow, let rows, let alignments):
            tableView(headerRow: headerRow, rows: rows, alignments: alignments)
        case .codeFence(let language, let text):
            CodeFenceView(language: language, source: text, nativeFont: nativeCodeFont, actions: actions)
        case .plainText:
            textBlock(block)
        }
    }

    /// Renders one supported block as selectable native text.
    private func textBlock(_ block: MarkdownBlock) -> some View {
        renderedText(block).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Builds native attributed text with safe inline Markdown while keeping selection actions under app control.
    private func renderedText(_ block: MarkdownBlock) -> SelectedTextView {
        let source: String
        var font = nativeFont
        var color = NSColor.labelColor
        switch block {
        case .heading(_, let text):
            source = text
            font = NSFont.systemFont(ofSize: nativeFont.pointSize + 2, weight: .semibold)
        case .paragraph(let text), .plainText(let text): source = text
        case .quote(let text): source = text; color = .secondaryLabelColor
        case .list(let items): source = listText(items)
        default: source = ""
        }
        let attributed = selectedMarkdownText(source, font: font, color: color)
        return SelectedTextView(text: attributed.string, font: font, color: color,
                                attributedText: attributed, actions: actions)
    }

    /// Flattens the parser's bounded nested lists with visible indentation and original markers.
    private func listText(_ items: [MarkdownListItem], depth: Int = 0) -> String {
        items.map { item in
            let line = String(repeating: "  ", count: depth) + item.marker + " " + item.text
            let children = listText(item.children, depth: depth + 1)
            return children.isEmpty ? line : line + "\n" + children
        }.joined(separator: "\n")
    }

    /// Builds a horizontally scrollable native grid with aligned and emphasized table headers.
    private func tableView(
        headerRow: [String],
        rows: [[String]],
        alignments: [MarkdownTableAlignment]
    ) -> some View {
        let columnCount = max(headerRow.count, rows.map(\.count).max() ?? 0)
        let widths = compactTableWidths(headerRow: headerRow, rows: rows, font: nativeFont, available: tableWidth)
        return ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    ForEach(0..<columnCount, id: \.self) { column in
                        let text = column < headerRow.count ? headerRow[column] : ""
                        tableCell(text, column: column, alignments: alignments, isHeader: true).frame(width: widths[column])
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { rowEntry in
                    GridRow {
                        ForEach(0..<columnCount, id: \.self) { column in
                            let text = column < rowEntry.element.count ? rowEntry.element[column] : ""
                            tableCell(text, column: column, alignments: alignments, isHeader: false).frame(width: widths[column])
                        }
                    }
                }
            }
            .padding(8)
        }
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Markdown table")
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { if $0 > 0 { tableWidth = $0 } }
    }

    /// Aligns a table cell to its declared column while styling header cells distinctly.
    private func tableCell(
        _ source: String,
        column: Int,
        alignments: [MarkdownTableAlignment],
        isHeader: Bool
    ) -> some View {
        let alignment = column < alignments.count ? alignments[column] : .left
        let font = isHeader ? NSFont.systemFont(ofSize: nativeFont.pointSize, weight: .semibold) : nativeFont
        let attributed = selectedMarkdownText(source, font: font)
        return SelectedTextView(text: attributed.string, font: font, attributedText: attributed, actions: actions)
            .frame(maxWidth: .infinity, alignment: cellAlignment(alignment))
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(isHeader ? Color.secondary.opacity(0.12) : Color.clear)
    }

    /// Maps the parser's alignment enum to its native SwiftUI grid alignment.
    private func cellAlignment(_ alignment: MarkdownTableAlignment) -> Alignment {
        switch alignment {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        }
    }
}

/// Displays a fenced code block and copies its exact source only after an explicit button action.
private struct CodeFenceView: View {
    let language: String?
    let source: String
    let nativeFont: NSFont
    let actions: SelectedTextActions
    @Environment(\.pasteboardOwner) private var pasteboardOwner

    /// Labels a code fence, keeps long lines scrollable and exposes a keyboard-accessible Copy button.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language.flatMap { $0.isEmpty ? nil : $0 } ?? "Code")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                if let saveCode = actions.saveCode {
                    Button { saveCode(source, language) } label: { Label("Save", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.borderless).reliableHelp("Save code block")
                }
                Button(action: copyCode) {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderless)
                .accessibilityLabel("Copy code")
                .reliableHelp("Copy code block")
            }
            ScrollView(.horizontal) {
                SelectedTextView(text: source, font: nativeFont, actions: actions)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Places the complete code-fence source on the system pasteboard after an explicit user action.
    private func copyCode() {
        pasteboardOwner.copy(string: source)
    }
}

/// Displays a bounded thumbnail below the sender's text, with original name and sent dimensions.
private struct SentPhotoView: View {
    let photo: Attachment
    @State private var thumbnail: NSImage?

    /// Enlarges the sanitized RAM copy only on click. No source path is needed after ingestion.
    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if let thumbnail {
                Button {
                    if let bytes = photo.photoData, let full = NSImage(data: bytes) {
                        ImagePreviewController.shared.show(full)
                    }
                } label: {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 320, maxHeight: 280, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open attached photo " + photo.fileName)
                .reliableHelp("Open enlarged photo")
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
            Text(verbatim: photo.photoCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityIdentifier("sent-photo-caption")
        }
        .padding(.vertical, 4)
        .task(id: photo.id) {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 640, kCGImageSourceCreateThumbnailWithTransform: true]
            guard let bytes = photo.photoData, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
            thumbnail = NSImage(cgImage: image, size: .zero)
        }
    }
}

/// Renders a generated image preview with RAM-only enlargement and an explicit context-menu Save action.
private struct GeneratedImageView: View {
    let imagePart: ImagePart
    let onSave: (ImagePart) async throws -> Void
    let onShowImage: (ImagePart) -> Void
    @State private var image: NSImage?
    @State private var saveStatus: String?

    /// Shows the validated in-memory image and offers a destination panel only after Save is clicked.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image {
                Button { onShowImage(imagePart) } label: {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 500, maxHeight: 500)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .reliableHelp("Open enlarged image")
                .accessibilityLabel("Generated image")
                .accessibilityHint("Open enlarged image")
            } else {
                Label("Generated image", systemImage: "photo")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Generated image preview")
            }

            if let saveStatus { Text(saveStatus).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
        .contextMenu {
            Button("Save Image…") { saveImage() }
                .accessibilityIdentifier("save-generated-image")
        }
        .task(id: imagePart.data.count) { image = NSImage(data: imagePart.data) }
    }

    /// Opens a native save panel through the explicit-save coordinator and reports only its outcome.
    private func saveImage() {
        Task {
            do {
                try await onSave(imagePart)
                saveStatus = "Image saved."
            } catch is CancellationError {
                saveStatus = nil
            } catch {
                saveStatus = error.localizedDescription
            }
        }
    }
}

/// Displays an answer-derived file without fetching remote bytes until Save or opening a browser until clicked.
private struct FileCardRow: View {
    let card: FileCard
    let sourceText: FileCardSource
    let permitsInsecureHTTP: Bool
    let originatingEndpoint: URL?
    let onSave: (FileCard, FileCardSource, Bool, URL?) async throws -> Void
    let onOpenURL: (URL) -> Void
    @State private var isSaving = false
    @State private var saveStatus: String?

    /// Renders only safe metadata and explicit per-card actions.
    @ViewBuilder var body: some View {
        switch card.kind {
        case .invalid(let reason):
            Label("\(card.fileName): \(reason)", systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.red)
        case .inlineSource(_, _, _):
            cardControls(size: Int(clamping: card.sizeBytes ?? 0), remoteURL: nil)
        case .remote(let url):
            cardControls(size: nil, remoteURL: url)
        }
    }

    /// Adds a Save panel action and an explicitly labeled browser handoff when the URL policy permits it.
    private func cardControls(size: Int?, remoteURL: URL?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(card.fileName, systemImage: "doc")
                    .lineLimit(1).truncationMode(.middle)
                if let size { Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).font(.caption).foregroundStyle(.secondary) }
                else { Text("URL — fetch only on Save").font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 4)
                Button(isSaving ? "Saving…" : "Save…") { saveFile() }
                    .disabled(isSaving || !maySave(remoteURL))
                    .accessibilityLabel("Save \(card.fileName)")
            }
            if let remoteURL {
                Text("Save downloads this file into bounded memory first. Opening hands the URL to your browser, which may retain it.")
                    .font(.caption).foregroundStyle(.secondary)
                if !maySave(remoteURL) {
                    Text("This file URL is blocked by the provider's HTTP policy.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if maySave(remoteURL) {
                    Button("Open in Browser") { onOpenURL(remoteURL) }
                        .accessibilityLabel("Open \(card.fileName) in browser; the browser may retain it")
                }
            }
            if let saveStatus { Text(saveStatus).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(10)
        .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Fetches remote content only from the Save click and keeps errors adjacent to the card.
    private func saveFile() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await onSave(card, sourceText, permitsInsecureHTTP, originatingEndpoint)
                saveStatus = "Saved."
            } catch is CancellationError {
                saveStatus = nil
            } catch {
                saveStatus = error.localizedDescription
            }
        }
    }

    /// Applies the shared asset policy, including local HTTP and HTTPS downgrade restrictions.
    private func maySave(_ remoteURL: URL?) -> Bool {
        guard let remoteURL else { return true }
        return RequestCoordinator.isValidSaveAssetURL(
            remoteURL, originatingEndpoint: originatingEndpoint,
            permitsInsecureHTTP: permitsInsecureHTTP
        )
    }
}

/// Displays sanitized request failures and partial-generation limit notices as selectable transcript parts.
private struct SanitizedErrorView: View {
    let notice: ErrorNotice
    let actions: SelectedTextActions

    /// Keeps a sanitized failure distinct from answer Markdown and does not echo request content.
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(notice.isOutputLimitNotice ? "Generation limit reached" : "Request failed",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
            SelectedTextView(text: notice.message, font: .systemFont(ofSize: 13),
                             color: notice.isOutputLimitNotice ? .systemOrange : .systemRed, actions: actions)
        }
        .foregroundStyle(notice.isOutputLimitNotice ? Color.orange : .red)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((notice.isOutputLimitNotice ? Color.orange : .red).opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

/// Renders image and sanitized error parts without duplicating thought or answer text.
private struct MessageAuxiliaryPartView: View {
    let part: MessagePart
    let onSaveImage: (ImagePart) async throws -> Void
    let actions: SelectedTextActions
    let onShowImage: (ImagePart) -> Void

    /// Selects the minimal native treatment for non-text message parts.
    @ViewBuilder var body: some View {
        switch part {
        case .image(let image):
            GeneratedImageView(imagePart: image, onSave: onSaveImage, onShowImage: onShowImage)
        case .error(let notice):
            SanitizedErrorView(notice: notice, actions: actions)
        case .thought, .answer:
            EmptyView()
        }
    }
}

/// Keeps thought content visible by default for both streaming and completed messages.
func thoughtDisclosureShouldInitiallyExpand(state: MessageState, hasThought: Bool, hideByDefault: Bool = false) -> Bool {
    hasThought && !hideByDefault
}

/// Reports whether a thought panel exists to render for an assistant turn.
func thoughtDisclosureIsAvailable(hasThought: Bool) -> Bool {
    hasThought
}

/// Describes whether a terminal thought should use the optional hidden default, unless manually overridden.
func thoughtDisclosureShouldAutoCollapse(state: MessageState, hasManualOverride: Bool, hideByDefault: Bool = false) -> Bool {
    hideByDefault && !hasManualOverride && messageStateIsTerminal(state)
}

/// Identifies lifecycle states that can no longer append request output.
func messageStateIsTerminal(_ state: MessageState) -> Bool {
    switch state {
    case .sending, .queued: false
    case .completed, .stopped, .failed: true
    }
}

/// Identifies the in-flight state used to show and auto-open thought content.
func messageStateIsSending(_ state: MessageState) -> Bool {
    if case .sending = state { return true }
    return false
}

/// Shrinks column widths toward readable numeric minima; cells wrap text and truly oversized tables retain scrolling.
func compactTableWidths(headerRow: [String], rows: [[String]], font: NSFont, available: CGFloat) -> [CGFloat] {
    let count = max(headerRow.count, rows.map(\.count).max() ?? 0)
    guard count > 0 else { return [] }
    var preferred: [CGFloat] = []
    var minimum: [CGFloat] = []
    for column in 0..<count {
        let cells = [headerRow] + rows
        let values = cells.map { column < $0.count ? $0[column] : "" }
        let measure: (String) -> CGFloat = { ( $0 as NSString).size(withAttributes: [.font: font]).width + 16 }
        preferred.append(min(300, max(32, values.map(measure).max() ?? 32)))
        minimum.append(max(32, values.filter { Double($0) != nil }.map(measure).max() ?? 32))
    }
    let space = max(0, available - 16 - CGFloat(count - 1) * 4)
    let wanted = preferred.reduce(0, +)
    let floor = minimum.reduce(0, +)
    guard wanted > space, wanted > floor else { return preferred }
    let ratio = max(0, min(1, (space - floor) / (wanted - floor)))
    return zip(minimum, preferred).map { $0 + ($1 - $0) * ratio }
}
