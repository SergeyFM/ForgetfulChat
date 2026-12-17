// ChatDetailView.swift — focused transcript/composer UI for one in-memory chat.
import AppKit
import Combine
import ForgetfulChat
import SwiftUI

/// Transcript, provider/model selection and in-memory composer for one chat.
@MainActor
struct ChatDetailView: View {
    @ObservedObject var shell: AppShellModel
    @ObservedObject var audioController: AudioController
    let chatID: UUID
    let openSettings: () -> Void
    @State private var showClearConfirmation = false
    @StateObject private var thoughtDisclosure = ThoughtDisclosureStore()
    @State private var transcriptFollow = TranscriptAutoFollowState()
    @State private var exportError: String?
    @State private var thinkingError: String?
    @State private var isSavingThinking = false
    @State private var pendingFollow: Task<Void, Never>?
    @State private var measuredBottomY: CGFloat = .greatestFiniteMagnitude
    @State private var measuredViewportHeight: CGFloat = 0
    @State private var measuredContentHeight: CGFloat = 0
    @State private var transcriptRowHeights: [UUID: CGFloat] = [:]
    @State private var transcriptLayoutRevisions: [UUID: UInt64] = [:]
    @State private var preferredComposerHeight: Double = 110

    /// Displays messages, blocks Send until a configured chat-capable model is selected, and leaves drafts in RAM.
    var body: some View {
        let _ = shell.viewGeneration
        if let chat = shell.chatsStore.chats.first(where: { $0.id == chatID }) {
            let settings = shell.settingsStore.current
            let committedSettings = shell.settingsStore.committed
            let provider = committedSettings.providers.first(where: { $0.id == chat.providerID })
            let eligibleModels = provider.map { chatEligibleModels(in: $0) } ?? []
            let canSend = chatSelectionValid(chat, in: settings)
            let providerMissing = chat.providerID.map { providerID in
                !committedSettings.providers.contains(where: { $0.id == providerID })
            } ?? false
            let needsSelectionAttention = providerMissing ||
                shell.chatSelectionNeedsAttention(chat, in: settings) ||
                shell.chatSelectionNeedsAttention(chat, in: committedSettings)
            let hasActiveOperation = shell.chatsStore.activeOperations[chatID] != nil
            GeometryReader { layout in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(chat.title).font(.title2.weight(.semibold))
                        Spacer()
                        Button {
                            if settings.confirmBeforeDeleting { showClearConfirmation = true }
                            else { clearChat() }
                        } label: { Image(systemName: "eraser") }
                        .reliableHelp("Clear Chat")
                        .accessibilityLabel("Clear Chat")
                        .accessibilityIdentifier("chat-clear-button")
                        Button {
                            performExport { try await shell.saveCoordinator.exportChat(chat) }
                        } label: { Image(systemName: "square.and.arrow.up") }
                        .reliableHelp("Export Chat")
                        .accessibilityLabel("Export Chat")
                        .accessibilityIdentifier("chat-export-button")
                    }
                    HStack(spacing: 10) {
                        providerPicker(chat: chat, settings: committedSettings)
                        modelPicker(chat: chat, models: eligibleModels)
                        Button { shell.openSettings(for: chat) } label: { Image(systemName: "gearshape") }
                            .disabled(!chatSelectionValid(chat, in: committedSettings))
                            .accessibilityLabel("Selected model settings")
                            .reliableHelp("Edit selected model settings")
                    }
                    .font(.callout)
                    HStack(spacing: 10) {
                        imageProviderPicker(chat: chat, settings: committedSettings)
                        if let image = shell.chatsStore.selectedImageProvider(chatID: chatID) {
                            ChatImageGenerationControls(provider: image) { value, guidance in
                                defer { shell.refresh() }
                                try await shell.settingsStore.persistImageGenerationValue(value, guidance: guidance, providerID: image.id)
                            }
                            .id(image.id.uuidString + image.extraJSON)
                            .disabled(shell.settingsStore.draft != nil || shell.settingsStore.isSavingSettings)
                        }
                    }
                    .font(.callout)
                    HStack(spacing: 10) {
                        audioProviderPicker(kind: .stt, chatID: chatID, settings: committedSettings)
                        audioProviderPicker(kind: .tts, chatID: chatID, settings: committedSettings)
                        Toggle("Speak thoughts", isOn: Binding(
                            get: { audioController.voiceModeThoughtVoicingEnabled(chatID: chatID) },
                            set: { enabled in Task { await shell.saveSpeakThoughts(enabled, chatID: chatID) } }
                        ))
                        .disabled(shell.settingsStore.draft != nil || shell.settingsStore.isSavingSettings)
                        .toggleStyle(.checkbox)
                        .reliableHelp("Include assistant thoughts when speaking a whole answer or during Voice Mode. Saved across chats and app launches.")
                        .accessibilityIdentifier("audio-voice-thoughts-toggle")
                    }
                    .font(.callout)
                    if needsSelectionAttention {
                        HStack {
                            Label(
                                providerMissing
                                    ? "Provider no longer exists — choose a provider"
                                    : "Choose a chat-capable provider and model to continue.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .foregroundStyle(.orange)
                            .font(.callout)
                            Spacer()
                            Button("Open Settings", action: openSettings).reliableHelp("Settings")
                        }
                        .accessibilityIdentifier("chat-selection-notice")
                    }
                }
                .padding(10)
                Divider()
                let transcriptRevision = revision(for: chat.messages)
                ScrollViewReader { proxy in
                    GeometryReader { viewport in
                        ScrollView {
                            // Keep the transcript as the flexible region so the composer and divider stay at the bottom.
                            VStack(alignment: .leading, spacing: 10) {
                                VStack(alignment: .leading, spacing: 10) {
                                    if chat.messages.isEmpty {
                                        VStack(spacing: 6) {
                                            Image(systemName: "bubble.left")
                                            Text("Send a message to start")
                                                .font(.callout)
                                        }
                                        .foregroundStyle(.tertiary)
                                        .frame(maxWidth: .infinity, minHeight: max(0, viewport.size.height - 20), alignment: .center)
                                        .accessibilityIdentifier("chat-empty-transcript")
                                    } else {
                                        ForEach(chat.transcriptMessages) { message in
                                            messageBubble(message, latestAssistantID: chat.messages.last(where: { $0.role == .assistant })?.id,
                                                          settings: settings, isBusy: hasActiveOperation)
                                                .background {
                                                    GeometryReader { row in
                                                        Color.clear.preference(
                                                            key: ChatScrollRowHeightPreferenceKey.self,
                                                            value: [message.id: row.size.height]
                                                        )
                                                    }
                                                }
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, ChatScrollAnchor.verticalInset)
                                .frame(maxWidth: .infinity)
                                if !chat.messages.isEmpty {
                                    Color.clear
                                        .frame(height: 1)
                                        .background(GeometryReader { bottom in
                                            Color.clear.preference(
                                                key: ChatScrollBottomPreferenceKey.self,
                                                value: bottom.frame(in: .named("chatTranscript")).maxY
                                            )
                                        })
                                        .id(ChatScrollAnchor.latest)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .background {
                                GeometryReader { content in
                                    Color.clear.preference(
                                        key: ChatScrollContentHeightPreferenceKey.self,
                                        value: content.size.height
                                    )
                                }
                            }
                        }
                        .scrollIndicators(chat.messages.isEmpty ? .hidden : .automatic)
                        .accessibilityIdentifier("chat-transcript-scroll")
                        .coordinateSpace(name: "chatTranscript")
                        .onPreferenceChange(ChatScrollBottomPreferenceKey.self) { bottomY in
                            recordScrollPosition(bottomY: bottomY, viewportHeight: viewport.size.height)
                        }
                        .onPreferenceChange(ChatScrollContentHeightPreferenceKey.self) { height in
                            guard height != measuredContentHeight else { return }
                            measuredContentHeight = height
                            recordScrollGeometry(isScrollPositionUpdate: false)
                        }
                        .onPreferenceChange(ChatScrollRowHeightPreferenceKey.self) { heights in
                            guard heights != transcriptRowHeights else { return }
                            transcriptRowHeights = heights
                            followLatestIfAppropriate(using: proxy)
                        }
                        .onChange(of: transcriptLayoutRevisions) { _, _ in
                            followLatestIfAppropriate(using: proxy)
                        }
                        .onChange(of: transcriptRevision) { _, _ in
                            thoughtDisclosure.synchronize(messages: chat.messages, hideByDefault: shell.settingsStore.appearanceValues.hideThoughtsByDefault)
                            ImagePreviewController.shared.update(images: chat.messages.flatMap { message in
                                message.parts.compactMap { part in
                                    if case .image(let image) = part { return image }
                                    return nil
                                }
                            }, chatID: chatID)
                        }
                        .onChange(of: shell.settingsStore.appearanceValues.hideThoughtsByDefault) { _, hide in
                            thoughtDisclosure.synchronize(messages: chat.messages, hideByDefault: hide)
                        }
                        .background(TranscriptScrollObserver { event in
                            observeScroll(event, using: proxy)
                        })
                        .onAppear {
                            thoughtDisclosure.synchronize(messages: chat.messages, hideByDefault: shell.settingsStore.appearanceValues.hideThoughtsByDefault)
                            DispatchQueue.main.async {
                                proxy.scrollTo(ChatScrollAnchor.latest, anchor: .bottom)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if !transcriptFollow.isFollowing {
                                Button {
                                    jumpToLatest(using: proxy)
                                } label: {
                                    Label("Jump to Latest", systemImage: "arrow.down")
                                }
                                .buttonStyle(.borderedProminent)
                                .reliableHelp("Jump to Latest")
                                .accessibilityIdentifier("chat-jump-to-latest")
                                .padding(16)
                            }
                        }
                    }
                }
                ComposerDivider(preferredHeight: $preferredComposerHeight,
                                availableHeight: Double(layout.size.height), onCommit: saveComposerHeight)
                VStack(alignment: .leading, spacing: 8) {
                    SelectedTextEditor(text: draftBinding(chatID: chatID), actions: textActions(chatName: chat.title),
                                       promptHistory: chat.messages.filter { $0.role == .user && !$0.answerText.isEmpty }.map(\.answerText),
                                       promptHistoryEnabled: shell.settingsStore.current.promptHistoryEnabled,
                                       focusOnOpen: chat.messages.isEmpty,
                                       onFilesDropped: { urls in
                                           Task { @MainActor in
                                               _ = await shell.chatsStore.attach(chatID: chatID, urls: urls)
                                               shell.refresh()
                                           }
                                       }) {
                        guard shell.composerReturnDisposition(chatID: chatID, hasMarkedText: false, shiftIsDown: false) == .send else { return false }
                        _ = shell.send(chatID: chatID)
                        return true
                    }
                    .id(chatID)
                    .frame(height: composerHeightForViewport(preferredComposerHeight, availableHeight: Double(layout.size.height)))
                    .accessibilityIdentifier("chat-composer")
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    attachmentDraftRows(chat: chat)
                    if let thinkingError { Text(thinkingError).font(.caption).foregroundStyle(.red) }
                    HStack(spacing: 10) {
                        ChatStatusBar(statistics: shell.chatsStore.requestStatistics[chatID],
                                      queued: shell.chatsStore.queuedRequestCount(chatID: chatID),
                                      tokenCharactersPerToken: settings.tokenCharactersPerToken)
                            // Keep the actions at their natural width; status indicators can scroll in the remaining space.
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            .layoutPriority(-1)
                        thinkingPicker(chat: chat, provider: provider)
                        if hasActiveOperation {
                            Button("Stop") { _ = shell.stopChat(chatID: chatID) }.reliableHelp("Stop Generation")
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("chat-stop-button")
                        }
                        Button("Send") { _ = shell.send(chatID: chatID) }.reliableHelp("Send")
                            .buttonStyle(.borderedProminent)
                            .disabled(!canSend || (chat.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && chat.draft.attachments.isEmpty))
                    }
                    audioControls(chat: chat)
                    if let exportError {
                        Text(exportError).font(.callout).foregroundStyle(.red)
                    }
                    if let sendError = shell.sendError(chatID: chatID) {
                        Label(sendError, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("send-error-\(chatID.uuidString)")
                    }
                    if let memoryBudgetMessage = shell.chatsStore.memoryBudgetMessage {
                        Label(memoryBudgetMessage, systemImage: "memorychip")
                            .font(.callout)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("memory-budget-message")
                    }
                }
                .padding(10)
            }
            .onAppear { preferredComposerHeight = shell.settingsStore.current.composerHeight }
            .onExitCommand { handleEscape() }
            .onDisappear { pendingFollow?.cancel(); pendingFollow = nil }
            .confirmationDialog("Clear Chat?", isPresented: $showClearConfirmation) {
                Button("Clear and Start New Chat", role: .destructive) { clearChat() }
                Button("Cancel", role: .cancel) {}
            }
            }
        } else {
            WelcomeView(onNewChat: { shell.openNewChat() })
        }
    }

    /// Builds one concrete message row outside the transcript's nested ViewBuilder.
    private func messageBubble(_ message: Message, latestAssistantID: UUID?, settings: AppSettings, isBusy: Bool) -> MessageBubble {
        let chatTitle = shell.chatsStore.chats.first(where: { $0.id == chatID })?.title ?? "Chat"
        return MessageBubble(
            message: message,
            providers: settings.providers,
            imageProviders: settings.allImageProviders,
            thoughtDisclosure: thoughtDisclosure,
            appearance: shell.settingsStore.appearanceValues,
            isLatestAssistant: message.id == latestAssistantID,
            isBusy: isBusy,
            onRetry: { _ = shell.retryChat(chatID: chatID) },
            onRegenerate: { _ = shell.regenerateChat(chatID: chatID, messageID: message.id) },
            onRegenerateWithCurrentSettings: { _ = shell.regenerateChat(chatID: chatID, messageID: message.id, useCurrentSettings: true) },
            onReviewSettings: openSettings,
            onCancelQueued: { _ = shell.chatsStore.cancelQueuedMessage(chatID: chatID, messageID: message.id); shell.refresh() },
            onSaveImage: { part in try await shell.saveCoordinator.save(part, chatName: chatTitle) },
            onSaveFile: { card, source, permitsHTTP, endpoint in
                try await shell.saveCoordinator.save(card, sourceText: source,
                    permitsInsecureHTTP: permitsHTTP, originatingEndpoint: endpoint, chatName: chatTitle)
            },
            onOpenURL: { url in NSWorkspace.shared.open(url) },
            textActions: textActions(chatName: chatTitle, message: message),
            onGenerateImage: { prompt in _ = shell.generateImage(chatID: chatID, prompt: prompt) },
            canGenerateImage: shell.chatsStore.selectedImageProvider(chatID: chatID) != nil,
            onShowImage: { partIndex, _ in openImageGallery(messageID: message.id, partIndex: partIndex) },
            onSpeakBlock: { _ in _ = shell.speakAnswer(chatID: chatID, messageID: message.id) },
            isSpeechActive: audioController.isSpeakingMessage(chatID: chatID, messageID: message.id),
            isSpeechPaused: audioController.isSpeechPaused,
            onPauseSpeech: { audioController.toggleSpeechPause(chatID: chatID, messageID: message.id) },
            onStopSpeech: { shell.stopAudio(chatID: chatID) },
            onTranscriptLayoutChange: { changedMessageID, revision in
                guard transcriptLayoutRevisions[changedMessageID] != revision else { return }
                transcriptLayoutRevisions[changedMessageID] = revision
            }
        )
    }

    /// Shows each audio profile with its model and resolves the saved default visibly without making a session override.
    private func audioProviderPicker(kind: AudioProviderKind, chatID: UUID, settings: AppSettings) -> some View {
        let providers = settings.audioProviders.filter { $0.kind == kind }
        let label = kind == .tts ? "Speech" : "Dictation"
        let resolved = audioController.selectedProvider(kind: kind, chatID: chatID, settings: settings)
        let saved = kind == .tts ? settings.resolvedTTSProvider : settings.resolvedSTTProvider
        return Picker(label, selection: Binding<UUID?>(
            get: {
                let selected = audioController.overrideProviderID(kind: kind, chatID: chatID)
                return selected == saved?.id ? nil : selected
            },
            set: { audioController.setProvider(id: $0, kind: kind, chatID: chatID, settings: settings) }
        )) {
            Text(providers.isEmpty ? "No \(label.lowercased()) providers or models configured"
                 : saved.map { "\($0.name) — \($0.modelID)" } ?? "Choose provider and model")
                .tag(Optional<UUID>.none)
            ForEach(providers.filter { $0.id != saved?.id }) { provider in
                Text("\(provider.name) — \(provider.modelID)").tag(Optional(provider.id))
            }
        }
        .frame(maxWidth: 330)
        .disabled(providers.isEmpty)
        .reliableHelp(resolved.map { "\($0.name) — \($0.modelID)" } ?? "No configured \(label.lowercased()) provider and model")
        .accessibilityIdentifier(kind == .tts ? "audio-tts-provider-picker" : "audio-stt-provider-picker")
    }

    /// Shows saved discovered voices beside speech controls; the choice applies only to future speech in this chat.
    @ViewBuilder
    private func chatVoicePicker(chatID: UUID) -> some View {
        let settings = shell.settingsStore.committed
        if let id = audioController.selectedProviderID(kind: .tts, chatID: chatID, settings: settings),
           let provider = settings.audioProviders.first(where: { $0.id == id && $0.kind == .tts }) {
            Picker("Voice", selection: Binding<String?>(
                get: { audioController.overrideVoice(chatID: chatID, provider: provider) },
                set: { audioController.setVoice($0, chatID: chatID, provider: provider) }
            )) {
                Text(provider.voice.map { "Default (\($0))" }
                     ?? (provider.availableVoices.isEmpty ? "No voices configured · provider default" : "Provider Default"))
                    .tag(Optional<String>.none)
                ForEach(provider.availableVoices, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .frame(maxWidth: 200)
            .reliableHelp("Speech Voice")
            .accessibilityIdentifier("audio-chat-voice-picker")
        } else {
            Picker("Voice", selection: .constant("")) {
                Text("No speech provider or model configured").tag("")
            }
            .disabled(true)
            .frame(maxWidth: 240)
            .accessibilityIdentifier("audio-chat-voice-picker")
        }
    }

    /// Offers only supported levels and saves the explicit selection as this provider/model's default.
    @ViewBuilder
    private func thinkingPicker(chat: Chat, provider: ProviderConfig?) -> some View {
        if let provider, let modelID = chat.modelID {
            let thinking = provider.thinkingSettings(modelID: modelID)
            if !thinking.levels.isEmpty, thinking.format != .unsupported, let chosen = thinking.effectiveLevel {
                Picker("Thinking level", selection: Binding<ThinkingLevel>(
                    get: { chosen },
                    set: { level in
                        isSavingThinking = true
                        thinkingError = nil
                        Task { @MainActor in
                            defer { isSavingThinking = false; shell.refresh() }
                            do { try await shell.settingsStore.persistThinkingLevel(level, providerID: provider.id, modelID: modelID) }
                            catch { thinkingError = "Thinking default could not be saved: " + error.localizedDescription }
                        }
                    }
                )) {
                    ForEach(thinking.levels, id: \.self) { level in Text(level.label).tag(level) }
                }
                .labelsHidden()
                .accessibilityLabel("Thinking level")
                .fixedSize()
                .disabled(isSavingThinking || shell.settingsStore.draft != nil)
                .reliableHelp("Thinking level. Your choice is saved as the default for this provider and model. Close Settings before changing it here.")
                .accessibilityIdentifier("chat-thinking-picker")
            }
        }
    }

    /// Renders Dictate, Voice Mode, explicit utterance finish, stop and sanitized operation status.
    private func audioControls(chat: Chat) -> some View {
        let status = audioController.status
        let voiceActive = audioController.isVoiceModeActive(chatID: chat.id)
        let recordingVoice = status == .recordingVoiceMode(chat.id)
        let recordingDictate = audioController.isRecordingDictation(chatID: chat.id)
        let requestingDictate = audioController.isRequestingDictation(chatID: chat.id)
        let dictateLabel = recordingDictate ? "Finish Dictate" : (requestingDictate ? "Cancel Dictate" : "Dictate")
        return HStack(spacing: 8) {
            Button {
                shell.toggleDictation(chatID: chat.id)
            } label: {
                Image(systemName: recordingDictate ? "stop.circle" : "mic")
            }
                .buttonStyle(.bordered)
                .disabled(!recordingDictate && !requestingDictate && !audioController.canStartWorkflow)
                .reliableHelp(dictateLabel)
                .accessibilityLabel(dictateLabel)
                .accessibilityIdentifier("audio-dictate-button")
            Button { shell.toggleReadReplies(chatID: chat.id) } label: {
                Image(systemName: shell.readRepliesChatID == chat.id ? "speaker.wave.2.circle.fill" : "speaker.wave.2.circle")
            }
            .buttonStyle(.bordered)
            .reliableHelp(shell.readRepliesChatID == chat.id ? "Stop Reading Replies" : "Read Replies — speak LLM answers without listening")
            .accessibilityLabel(shell.readRepliesChatID == chat.id ? "Stop Reading Replies" : "Read Replies")
            .accessibilityIdentifier("audio-read-replies-button")
            Button { shell.toggleVoiceMode(chatID: chat.id) } label: {
                Image(systemName: voiceActive ? "stop.fill" : "waveform")
            }
                .buttonStyle(.bordered)
                .disabled(!voiceActive && !audioController.canStartWorkflow)
                .reliableHelp(voiceActive ? "Stop Voice Mode" : "Voice Mode")
                .accessibilityLabel(voiceActive ? "Stop Voice Mode" : "Voice Mode")
                .accessibilityIdentifier("audio-voice-mode-button")
            if voiceActive {
                Button { audioController.toggleVoiceMute(chatID: chat.id) } label: {
                    Image(systemName: audioController.isVoiceMuted ? "mic.slash.fill" : "mic.fill")
                }
                .buttonStyle(.bordered)
                .reliableHelp(audioController.isVoiceMuted ? "Unmute Microphone" : "Mute Microphone")
                .accessibilityLabel(audioController.isVoiceMuted ? "Unmute Microphone" : "Mute Microphone")
                .accessibilityIdentifier("audio-mute-button")
                Button { shell.finishAudioUtterance(chatID: chat.id) } label: {
                    Image(systemName: "waveform.badge.mic")
                }
                    .buttonStyle(.bordered)
                    .disabled(!recordingVoice)
                    .reliableHelp("Finish Utterance")
                    .accessibilityLabel("Finish utterance")
                    .accessibilityIdentifier("audio-finish-utterance-button")
            }
            if audioController.canPauseSpeech(chatID: chat.id) {
                Button { audioController.toggleSpeechPause(chatID: chat.id) } label: {
                    Image(systemName: audioController.isSpeechPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.bordered)
                .reliableHelp(audioController.isSpeechPaused ? "Resume Speech" : "Pause Speech")
                .accessibilityLabel(audioController.isSpeechPaused ? "Resume Speech" : "Pause Speech")
                .accessibilityIdentifier("audio-pause-button")
            }
            if audioController.isBusy(chatID: chat.id) && !voiceActive {
                Button { shell.stopAudio(chatID: chat.id) } label: {
                    Image(systemName: "stop.fill")
                }
                    .buttonStyle(.bordered)
                    .reliableHelp("Stop Audio")
                    .accessibilityLabel("Stop Audio")
                    .accessibilityIdentifier("audio-stop-button")
            }
            chatVoicePicker(chatID: chat.id)
            Spacer(minLength: 0)
            if let failure = status.chatID == chat.id ? status.failureMessage : nil {
                Text(failure).font(.callout).foregroundStyle(.red)
                    .accessibilityIdentifier("audio-status-label")
            } else if shell.readRepliesChatID == chat.id && !audioController.isBusy(chatID: chat.id) {
                Text("Read Replies on").font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("audio-status-label")
            } else if let description = audioStatusDescription(status, chatID: chat.id) {
                Text(description).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("audio-status-label")
            }
        }
        .font(.callout)
    }

    /// Maps the active controller state to short visible status text for this chat only.
    private func audioStatusDescription(_ status: AudioControllerStatus, chatID: UUID) -> String? {
        guard status.chatID == chatID else { return nil }
        if audioController.isSpeechPaused { return audioController.isVoiceMuted ? "Speech paused · Microphone muted" : "Speech paused" }
        if audioController.isVoiceMuted { return "Microphone muted" }
        switch status {
        case .idle, .failed: return nil
        case .requestingMicrophone: return "Requesting microphone…"
        case .recordingDictation: return "Listening for dictation…"
        case .recordingVoiceMode: return "Listening…"
        case .mutedVoiceMode: return "Microphone muted"
        case .transcribing: return "Transcribing…"
        case .waitingForAssistant: return "Waiting for reply…"
        case .synthesizing: return "Preparing speech…"
        case .speaking: return "Speaking…"
        }
    }

    /// Builds a bounded-content-change key for follow behavior and thought-state transitions.
    private func revision(for messages: [Message]) -> [TranscriptRevision] {
        messages.map { TranscriptRevision(id: $0.id, terminal: messageStateIsTerminal($0.state),
            thoughtBytes: $0.thoughtText.utf8.count, answerBytes: $0.answerText.utf8.count, parts: $0.parts.count) }
    }

    /// Stores bottom geometry and lets only an explicit downward gesture resume following.
    private func recordScrollPosition(bottomY: CGFloat, viewportHeight: CGFloat) {
        measuredBottomY = bottomY
        measuredViewportHeight = viewportHeight
        recordScrollGeometry(isScrollPositionUpdate: true)
    }

    /// Applies the latest committed geometry without turning proximity into user intent.
    private func recordScrollGeometry(isScrollPositionUpdate: Bool) {
        let geometry = TranscriptScrollGeometry(
            bottomY: measuredBottomY,
            viewportHeight: measuredViewportHeight,
            contentHeight: measuredContentHeight
        )
        var updated = transcriptFollow
        _ = updated.observeGeometry(geometry, isScrollPositionUpdate: isScrollPositionUpdate)
        transcriptFollow = updated
    }

    /// Applies explicit wheel direction and cancels queued following as soon as the reader scrolls up.
    private func observeScroll(_ event: TranscriptScrollEvent, using proxy: ScrollViewProxy) {
        let geometry = TranscriptScrollGeometry(
            bottomY: measuredBottomY,
            viewportHeight: measuredViewportHeight,
            contentHeight: measuredContentHeight
        )
        let wasFollowing = transcriptFollow.isFollowing
        var updated = transcriptFollow
        _ = updated.observe(event, geometry: geometry)
        transcriptFollow = updated
        if wasFollowing && !updated.isFollowing {
            pendingFollow?.cancel()
            pendingFollow = nil
        } else if !wasFollowing && updated.isFollowing {
            followLatestIfAppropriate(using: proxy)
        }
    }

    /// Coalesces committed row heights and Markdown layout revisions into one unanimated scroll while following.
    private func followLatestIfAppropriate(using proxy: ScrollViewProxy?) {
        guard transcriptFollow.isFollowing else { return }
        guard pendingFollow == nil else { return }
        pendingFollow = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
            pendingFollow = nil
            guard transcriptFollow.isFollowing, !Task.isCancelled else { return }
            // Geometry preferences arrive after SwiftUI commits row sizes; auto-follow has no animation queue.
            guard let proxy else { return }
            proxy.scrollTo(ChatScrollAnchor.latest, anchor: .bottom)
        }
    }

    /// Resumes automatic following and moves the transcript to its latest content.
    private func jumpToLatest(using proxy: ScrollViewProxy) {
        var updatedState = transcriptFollow
        updatedState.jumpToLatest()
        transcriptFollow = updatedState
        pendingFollow?.cancel()
        pendingFollow = nil
        // The explicit jump is immediate so streaming follow can never overlap its animation.
        proxy.scrollTo(ChatScrollAnchor.latest, anchor: .bottom)
    }

    /// Prevents Escape from stopping a stream while the first responder is composing marked IME text.
    private func handleEscape() {
        let responder = NSApp.keyWindow?.firstResponder
        guard (responder as? NSTextInputClient)?.hasMarkedText() != true else { return }
        _ = shell.stopChat(chatID: chatID)
    }

    /// Binds provider selection to the chat and chooses that provider's configured model when available.
    private func providerPicker(chat: Chat, settings: AppSettings) -> some View {
        Picker("Provider", selection: Binding<UUID?>(
            get: {
                guard let providerID = chat.providerID,
                      settings.providers.contains(where: { $0.id == providerID }) else { return nil }
                return providerID
            },
            set: { providerID in
                let provider = settings.providers.first { $0.id == providerID }
                let selected = provider?.selectedModelID ?? provider?.models.first?.id
                shell.chatsStore.setSelection(chatID: chatID, providerID: providerID, modelID: selected)
                shell.refresh()
            }
        )) {
            Text(settings.providers.isEmpty ? "No chat providers configured" : "Choose provider").tag(Optional<UUID>.none)
            ForEach(settings.providers) { provider in
                Text(provider.name).tag(Optional(provider.id))
            }
        }
        .frame(width: 190)
        .reliableHelp("Chat provider")
        .accessibilityIdentifier("chat-provider-picker")
    }

    /// Binds selection to eligible models without displaying unreported capability badges.
    private func modelPicker(chat: Chat, models: [ModelEntry]) -> some View {
        Picker("Model", selection: Binding<String>(
            get: {
                guard let modelID = chat.modelID,
                      models.contains(where: { $0.id == modelID }) else { return "" }
                return modelID
            },
            set: { modelID in
                shell.chatsStore.setSelection(chatID: chatID, providerID: chat.providerID, modelID: modelID.isEmpty ? nil : modelID)
                shell.refresh()
            }
        )) {
            Text(models.isEmpty ? "No chat models configured" : "Choose model").tag("")
            ForEach(models) { model in
                Text(model.name)
                .tag(model.id)
            }
        }
        .frame(minWidth: 220, idealWidth: 380, maxWidth: 520)
        .disabled(models.isEmpty)
        .reliableHelp(chat.modelID ?? "Chat model")
        .accessibilityIdentifier("chat-model-picker")
    }

    /// Uses the selected image profile independently of the language-model picker.
    private func imageProviderPicker(chat: Chat, settings: AppSettings) -> some View {
        Picker("Image provider", selection: Binding<UUID?>(
            get: { chat.imageProviderID ?? settings.resolvedDefaultImageProviderID },
            set: { id in shell.chatsStore.setImageProvider(chatID: chatID, providerID: id); shell.refresh() }
        )) {
            if settings.allImageProviders.isEmpty { Text("Configure image provider").tag(Optional<UUID>.none) }
            ForEach(settings.allImageProviders) { provider in
                Text("\(provider.name) — \(provider.modelID.isEmpty ? "Loaded checkpoint" : provider.modelID)").tag(Optional(provider.id))
            }
        }
        .frame(maxWidth: 330)
        .reliableHelp(shell.chatsStore.selectedImageProvider(chatID: chatID).map {
            "\($0.name) — \($0.modelID.isEmpty ? "Loaded checkpoint" : $0.modelID)"
        } ?? "No image provider or model configured")
        .accessibilityIdentifier("chat-image-provider-picker")
    }

    /// Deletes this chat and opens a fresh automatically named conversation.
    private func clearChat() {
        shell.clearChatAndStartNew(chatID)
    }

    /// Routes exact selection speech, Copy, and optional owning-message deletion through explicit user actions.
    private func textActions(chatName: String, message: Message? = nil) -> SelectedTextActions {
        var actions = SelectedTextActions(copy: { shell.pasteboardOwner.copy(string: $0) },
            save: { text in performExport { try await shell.saveCoordinator.saveText(text, chatName: chatName) } },
            generateImage: { _ = shell.generateImage(chatID: chatID, prompt: $0) })
        actions.saveCode = { source, language in
            performExport { try await shell.saveCoordinator.saveText(source, chatName: chatName,
                fileExtension: CodeBlockFile.fileExtension(language: language, source: source)) }
        }
        if let message {
            actions.contextText = message.answerText
            actions.speak = { text in _ = shell.speakSelectedText(text, chatID: chatID, messageID: message.id) }
            if message.role == .assistant {
                actions.speakContext = { _ = shell.speakAnswer(chatID: chatID, messageID: message.id) }
            } else {
                actions.speakContext = { _ = shell.speakSelectedText(message.answerText, chatID: chatID, messageID: message.id) }
            }
            actions.onDelete = {
                ImagePreviewController.shared.dismiss()
                shell.deleteMessage(chatID: chatID, messageID: message.id)
            }
        }
        return actions
    }

    /// Captures the current chat's ordered image references without decoding unrelated images or reading another chat.
    private func openImageGallery(messageID: UUID, partIndex: Int) {
        guard let chat = shell.chatsStore.chats.first(where: { $0.id == chatID }),
              let gallery = chatImageGallery(chat.messages, selectedMessageID: messageID, selectedPartIndex: partIndex) else { return }
        ImagePreviewController.shared.show(images: gallery.images, selectedIndex: gallery.selectedIndex, onSave: { part in
            performExport { try await shell.saveCoordinator.save(part, chatName: chat.title) }
        }, chatID: chatID)
    }

    /// Persists only the explicitly moved input divider; failed writes leave settings and drafts intact.
    private func saveComposerHeight(_ height: Double) {
        Task { @MainActor in
            do { try await shell.settingsStore.persistComposerHeight(height) }
            catch { exportError = "The input height could not be saved. Try moving the divider again." }
            shell.refresh()
        }
    }

    /// Displays export failures locally while treating a canceled destination panel as a no-op.
    private func performExport(_ operation: @escaping @MainActor () async throws -> Void) {
        exportError = nil
        Task { @MainActor in
            do { try await operation() }
            catch is CancellationError { }
            catch let error as AssetSaveError { exportError = error.localizedDescription }
            catch let error as ChatExportError { exportError = error.localizedDescription }
            catch { exportError = "The export could not be saved. No existing file was changed." }
        }
    }

    /// Creates a draft binding that mutates only this chat's composer and refreshes the view.
    private func draftBinding(chatID: UUID) -> Binding<String> {
        Binding(
            get: { shell.chatsStore.chats.first(where: { $0.id == chatID })?.draft.text ?? "" },
            set: { text in
                shell.chatsStore.updateDraft(chatID: chatID) { $0.text = text }
                shell.refresh()
            }
        )
    }

    /// Renders accepted attachment chips and one dismissible, path-free row per rejection.
    @ViewBuilder
    private func attachmentDraftRows(chat: Chat) -> some View {
        if !chat.draft.attachments.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(chat.draft.attachments) { attachment in
                        HStack(spacing: 6) {
                            Image(systemName: "paperclip")
                                .foregroundStyle(.secondary)
                            Text(attachment.fileName)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button {
                                removeAttachment(attachment.id, chatID: chat.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .reliableHelp("Remove Attachment")
                            .accessibilityLabel("Remove attachment: \(attachment.fileName)")
                        }
                        .padding(.leading, 10)
                        .padding(.trailing, 7)
                        .padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("attachment-chips")
        }
        ForEach(chat.draft.rejections) { rejection in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                Text("\(rejection.fileName): \(rejection.reason)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    dismissAttachmentRejection(rejection.id, chatID: chat.id)
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .reliableHelp("Dismiss Error")
                .accessibilityLabel("Dismiss attachment error: \(rejection.fileName)")
            }
            .accessibilityIdentifier("attachment-rejection-\(rejection.id.uuidString)")
        }
    }

    /// Removes only the selected attachment through the store's draft accounting seam.
    private func removeAttachment(_ attachmentID: UUID, chatID: UUID) {
        shell.chatsStore.removeAttachment(attachmentID, chatID: chatID)
        shell.refresh()
    }

    /// Dismisses only the selected rejection and refreshes the app shell.
    private func dismissAttachmentRejection(_ rejectionID: UUID, chatID: UUID) {
        shell.chatsStore.dismissRejection(rejectionID, chatID: chatID)
        shell.refresh()
    }
}


/// A RAM-only image-reference list and exact selected position for one chat's enlarged viewer.
struct ChatImageGallery {
    let images: [ImagePart]
    let selectedIndex: Int
}

/// Flattens visible image parts in transcript order and resolves the exact clicked message/part, even for identical image bytes.
func chatImageGallery(_ messages: [Message], selectedMessageID: UUID, selectedPartIndex: Int) -> ChatImageGallery? {
    var images: [ImagePart] = []
    var selectedIndex: Int?
    for message in messages {
        for (partIndex, part) in message.parts.enumerated() {
            guard case .image(let image) = part else { continue }
            if message.id == selectedMessageID, partIndex == selectedPartIndex { selectedIndex = images.count }
            images.append(image)
        }
    }
    guard let selectedIndex else { return nil }
    return ChatImageGallery(images: images, selectedIndex: selectedIndex)
}
