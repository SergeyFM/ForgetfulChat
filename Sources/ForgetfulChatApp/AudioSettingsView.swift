// AudioSettingsView.swift — draft-backed editor for independent speech and transcription provider profiles.
// It edits connection configuration only; audio samples and recognized text stay in operation memory.
import ForgetfulChat
import SwiftUI

/// Edits one typed audio provider and its independent default within the SettingsStore draft.
@MainActor
struct AudioProviderEditor: View {
    @ObservedObject var shell: AppShellModel
    let providerID: UUID
    let onCopy: () -> Void
    let onDelete: () -> Void
    @State private var timeoutInputs: [String: String] = [:]
    @State private var speedInput: String?
    @State private var sentenceInput: String?
    @State private var silenceInput: String?
    @State private var discoveryTask: Task<Void, Never>?
    @State private var discoveryGeneration = UUID()
    @State private var isDiscovering = false
    @State private var discoveryStatus: String?

    /// Shows provider fields, matching-kind default selection and validation for the selected profile.
    var body: some View {
        let _ = shell.viewGeneration
        GroupBox(provider?.kind == .tts ? "Text-to-Speech Provider" : "Speech-to-Text Provider") {
            if let provider {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Button("Make a Copy", action: onCopy)
                        Button("Delete Provider", role: .destructive, action: onDelete)
                    }
                    Picker(provider.kind == .tts ? "Default TTS provider" : "Default STT provider",
                           selection: defaultProviderBinding()) {
                        Text("First configured profile").tag(Optional<UUID>.none)
                        ForEach(matchingProfiles) { candidate in
                            Text(candidate.name).tag(Optional(candidate.id))
                        }
                    }
                    .accessibilityIdentifier("audio-provider-default-\(provider.kind.rawValue)")
                    Text(provider.kind == .tts
                         ? "When no TTS default is saved, the first TTS profile is used."
                         : "When no STT default is saved, the first STT profile is used.")
                        .font(.caption).foregroundStyle(.secondary)

                    AudioSettingsTextField("Display name", text: audioBinding(\.name, fallback: provider.name))
                    AudioSettingsTextField("Base URL", text: audioBinding(\.baseURL, fallback: ""), prompt: "https://provider.example/v1")
                        .textContentType(.URL)
                    AudioSettingsTextField("Operation path", text: audioBinding(\.path, fallback: provider.path))
                    AudioSettingsTextField("Model ID", text: audioBinding(\.modelID, fallback: ""))

                    if provider.kind == .tts {
                        ttsFields
                    } else {
                        AudioSettingsTextField("Voice Mode silence delay (seconds, 0.5–10)", text: silenceBinding())
                            .accessibilityIdentifier("audio-silence-delay")
                        Text("After you finish speaking, wait this long before sending. Default: 2 seconds. Finish Utterance sends sooner; the 120-second recording limit still applies.")
                            .font(.caption).foregroundStyle(.secondary)
                        AudioSettingsTextField("Language (optional)", text: optionalAudioBinding(\.language))
                            .reliableHelp("Leave blank to let the transcription provider detect the language.")
                    }

                    authenticationFields
                    customHeaderFields(provider)
                    timeoutFields
                    validationIssues(provider)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("This audio profile was removed from the Settings draft.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .onDisappear { discoveryTask?.cancel() }
        .onChange(of: discoveryKey) { _, _ in
            discoveryGeneration = UUID()
            discoveryTask?.cancel()
            isDiscovering = false
            discoveryStatus = nil
        }
    }

    /// Resolves the current SettingsStore draft value without exposing committed credentials to controls.
    private var provider: AudioProviderConfig? {
        shell.settingsStore.audioProviderDraft(id: providerID)
    }

    /// Lists only profiles that can serve the selected operation kind.
    private var matchingProfiles: [AudioProviderConfig] {
        guard let kind = provider?.kind else { return [] }
        return shell.settingsStore.draftSettings.audioProviders.filter { $0.kind == kind }
    }

    /// Edits voice, rate and response encoding only for synthesis profiles.
    private var ttsFields: some View {
        GroupBox("Speech options") {
            VStack(alignment: .leading, spacing: 8) {
                AudioSettingsTextField("Voice (optional)", text: optionalAudioBinding(\.voice), prompt: "Provider default")
                    .reliableHelp("Leave blank to use the provider's default voice.")
                if let current = provider {
                    Picker("Discovered voice", selection: audioBinding(\.voice, fallback: nil)) {
                        Text("Provider default").tag(Optional<String>.none)
                        if let selected = current.voice, !current.availableVoices.contains(selected) {
                            Text("Current: \(selected)").tag(Optional(selected))
                        }
                        ForEach(current.availableVoices, id: \.self) { voice in Text(voice).tag(Optional(voice)) }
                    }.accessibilityIdentifier("audio-voice-picker")
                }
                AudioSettingsTextField("Voice discovery path", text: audioBinding(\.voicesPath, fallback: "audio/voices"))
                Toggle("Include model in voice discovery (oMLX)", isOn: audioBinding(\.voicesIncludeModel, fallback: false))
                    .accessibilityIdentifier("audio-voices-include-model")
                Button(isDiscovering ? "Discovering…" : "Discover Voices", action: discoverVoices)
                    .disabled(isDiscovering || shell.settingsStore.recoveryProblem != nil || !(provider?.validationIssues.isEmpty ?? false))
                    .accessibilityIdentifier("audio-discover-voices")
                if let discoveryStatus { Text(discoveryStatus).font(.caption).foregroundStyle(.secondary) }
                Text("Explicit GET only. Providers without a voice-list endpoint can use the manual voice field. Discovery keeps your current voice selected. Changing the model or endpoint clears old voices; discover again for the new model.")
                    .font(.caption).foregroundStyle(.secondary)
                AudioSettingsTextField("Sentences per speech request (1–8)", text: sentenceBinding())
                    .accessibilityIdentifier("audio-sentences-per-chunk")
                Text("Default 2. Combining sentences reduces request gaps; larger groups may delay live speech. Voice Mode and live Speak start with the first sentence.")
                    .font(.caption).foregroundStyle(.secondary)
                AudioSettingsTextField("Speech speed (0.25–4×)", text: speedBinding())
                    .accessibilityLabel("Speech speed")
                    .accessibilityIdentifier("audio-speech-speed")
                Text("1.0× is normal speed; 1.01× is 1% faster. Lower values are slower and higher values are faster.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Response format", selection: audioBinding(\.responseFormat, fallback: "mp3")) {
                    ForEach(["mp3", "wav", "aac", "flac"], id: \.self) { format in
                        Text(format.uppercased()).tag(format)
                    }
                }
                .accessibilityIdentifier("audio-provider-response-format")
            }
        }
    }

    /// Excludes returned choices from request identity so adopting a list does not invalidate itself.
    private var discoveryKey: AudioProviderConfig? {
        var current = provider
        current?.availableVoices = []
        return current
    }

    /// Fetches voices into the draft without selecting a replacement or applying stale results after edits.
    private func discoverVoices() {
        guard let captured = provider else { return }
        let generation = UUID()
        discoveryGeneration = generation
        isDiscovering = true
        discoveryStatus = nil
        discoveryTask = Task {
            do {
                let voices = try await shell.requestCoordinator.discoverAudioVoices(provider: captured)
                try Task.checkCancellation()
                guard generation == discoveryGeneration, var current = provider, discoveryKey == {
                    var key = captured; key.availableVoices = []; return key
                }() else { return }
                current.availableVoices = voices
                shell.settingsStore.updateAudioProvider(current)
                discoveryStatus = voices.isEmpty ? "No voices returned; your selection is unchanged." : "Found \(voices.count) voices; your selection is unchanged."
                shell.refresh()
            } catch {
                if generation == discoveryGeneration && !Task.isCancelled {
                    discoveryStatus = "Voice discovery failed: \(error.localizedDescription) Manual voice selection is still available."
                }
            }
            if generation == discoveryGeneration { isDiscovering = false }
        }
    }

    /// Edits standard provider authentication while keeping secret input masked.
    private var authenticationFields: some View {
        GroupBox("Authentication") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Authentication", selection: audioBinding(\.auth.mode, fallback: .none)) {
                    Text("None").tag(AuthMode.none)
                    Text("Bearer token").tag(AuthMode.bearer)
                    Text("Custom header").tag(AuthMode.header)
                }
                if provider?.auth.mode == .header {
                    AudioSettingsTextField("Authentication header name", text: audioBinding(\.auth.headerName, fallback: "Authorization"))
                    SecureField("Authentication header value", text: audioBinding(\.auth.secret, fallback: ""))
                        .accessibilityLabel("Authentication header value")
                } else if provider?.auth.mode == .bearer {
                    SecureField("Bearer token", text: audioBinding(\.auth.secret, fallback: ""))
                        .accessibilityLabel("Bearer token")
                }
            }
        }
    }

    /// Renders ordered custom headers with secret-like values masked by default.
    private func customHeaderFields(_ current: AudioProviderConfig) -> some View {
        GroupBox("Custom headers") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(current.customHeaders) { header in
                    AudioCustomHeaderRow(header: header, authHeaderName: current.auth.headerName,
                        onChange: updateHeader, onRemove: { removeHeader(id: header.id) })
                }
                Button(action: addHeader) { Label("Add Header", systemImage: "plus") }
            }
        }
    }

    /// Edits the existing connection deadlines through bounded integer controls.
    private var timeoutFields: some View {
        GroupBox("Timeouts") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("First byte timeout (seconds)", text: timeoutBinding("first-byte", keyPath: \.firstByteTimeoutSeconds))
                TextField("Idle timeout (seconds)", text: timeoutBinding("idle", keyPath: \.idleTimeoutSeconds))
                TextField("Total timeout (seconds)", text: timeoutBinding("total", keyPath: \.totalTimeoutSeconds))
            }
        }
    }

    /// Shows safe validation messages for the selected profile without displaying credential values.
    private func validationIssues(_ current: AudioProviderConfig) -> some View {
        Group {
            if !current.validationIssues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(current.validationIssues.enumerated()), id: \.offset) { item in
                        Label(item.element, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
                .font(.caption)
                .accessibilityIdentifier("audio-provider-validation-issues")
            }
        }
    }

    /// Binds one audio-provider field to the current draft and refreshes the app's settings projection.
    private func audioBinding<Value>(_ keyPath: WritableKeyPath<AudioProviderConfig, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { provider?[keyPath: keyPath] ?? fallback },
            set: { value in
                guard var current = provider else { return }
                let previous = current
                current[keyPath: keyPath] = value
                // Voice identifiers belong to one model at one endpoint; rediscovery is explicit.
                if current.modelID != previous.modelID || current.baseURL != previous.baseURL {
                    current.availableVoices = []
                    current.voice = nil
                }
                shell.settingsStore.updateAudioProvider(current)
                shell.refresh()
            }
        )
    }

    /// Keeps invalid timeout text visible and marks the profile invalid instead of silently retaining the previous number.
    private func timeoutBinding(_ key: String, keyPath: WritableKeyPath<AudioProviderConfig, Int>) -> Binding<String> {
        Binding(
            get: { timeoutInputs[key] ?? String(provider?[keyPath: keyPath] ?? 0) },
            set: { rawValue in
                timeoutInputs[key] = rawValue
                guard var current = provider else { return }
                current[keyPath: keyPath] = Int(rawValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                shell.settingsStore.updateAudioProvider(current)
                shell.refresh()
            }
        )
    }

    /// Preserves partial numeric input and rejects out-of-range sentence groups on Save.
    private func sentenceBinding() -> Binding<String> {
        Binding(get: { sentenceInput ?? String(provider?.sentencesPerChunk ?? 2) }, set: { text in
            sentenceInput = text
            guard var current = provider else { return }
            current.sentencesPerChunk = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            shell.settingsStore.updateAudioProvider(current)
            shell.refresh()
        })
    }

    /// Retains unfinished input and lets shared validation reject invalid listening delays on Save.
    private func silenceBinding() -> Binding<String> {
        Binding(get: { silenceInput ?? String(provider?.voiceSilenceSeconds ?? 2) }, set: { text in
            silenceInput = text
            guard var current = provider else { return }
            current.voiceSilenceSeconds = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .nan
            shell.settingsStore.updateAudioProvider(current)
            shell.refresh()
        })
    }

    /// Keeps invalid speech-rate text visible and marks the profile invalid until a finite number is entered.
    private func speedBinding() -> Binding<String> {
        Binding(
            get: { speedInput ?? String(provider?.speed ?? 1) },
            set: { rawValue in
                speedInput = rawValue
                guard var current = provider else { return }
                let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                current.speed = Double(normalized) ?? .nan
                shell.settingsStore.updateAudioProvider(current)
                shell.refresh()
            }
        )
    }

    /// Binds optional voice/language values as editable strings and converts blank input to nil.
    private func optionalAudioBinding(_ keyPath: WritableKeyPath<AudioProviderConfig, String?>) -> Binding<String> {
        Binding(
            get: { provider?[keyPath: keyPath] ?? "" },
            set: { value in
                guard var current = provider else { return }
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                current[keyPath: keyPath] = trimmed.isEmpty ? nil : value
                shell.settingsStore.updateAudioProvider(current)
                shell.refresh()
            }
        )
    }

    /// Resolves the independent saved default for the selected audio kind and keeps it in the draft.
    private func defaultProviderBinding() -> Binding<UUID?> {
        Binding(
            get: {
                switch provider?.kind {
                case .some(.tts): return shell.settingsStore.draftSettings.defaultTTSProviderID
                case .some(.stt): return shell.settingsStore.draftSettings.defaultSTTProviderID
                case nil: return nil
                }
            },
            set: { id in
                switch provider?.kind {
                case .some(.tts): shell.settingsStore.setDefaultTTSProvider(id: id)
                case .some(.stt): shell.settingsStore.setDefaultSTTProvider(id: id)
                case nil: break
                }
                shell.refresh()
            }
        )
    }

    /// Replaces one custom header in the selected profile while preserving its position and sensitivity flag.
    private func updateHeader(_ updated: CustomHeader) {
        guard var current = provider,
              let index = current.customHeaders.firstIndex(where: { $0.id == updated.id }) else { return }
        current.customHeaders[index] = updated
        shell.settingsStore.updateAudioProvider(current)
        shell.refresh()
    }

    /// Adds an empty ordered header row to the selected draft profile.
    private func addHeader() {
        guard var current = provider else { return }
        current.customHeaders.append(CustomHeader())
        shell.settingsStore.updateAudioProvider(current)
        shell.refresh()
    }

    /// Removes a custom header by its stable row identity.
    private func removeHeader(id: UUID) {
        guard var current = provider else { return }
        current.customHeaders.removeAll { $0.id == id }
        shell.settingsStore.updateAudioProvider(current)
        shell.refresh()
    }
}

/// Displays an audio-provider text field with a label that remains visible after entry.
private struct AudioSettingsTextField: View {
    let title: String
    @Binding var text: String
    let prompt: String?

    /// Creates one labelled field for a non-secret audio-provider setting.
    init(_ title: String, text: Binding<String>, prompt: String? = nil) {
        self.title = title
        self._text = text
        self.prompt = prompt
    }

    /// Renders the persistent label, editable value and optional prompt.
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: $text, prompt: prompt.map { Text($0) })
                .accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Edits a single audio custom header and preserves its sensitivity metadata.
private struct AudioCustomHeaderRow: View {
    let header: CustomHeader
    let authHeaderName: String
    let onChange: (CustomHeader) -> Void
    let onRemove: () -> Void

    /// Renders the header name/value, sensitivity control and removal affordance.
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            TextField("Header name", text: nameBinding())
                .accessibilityLabel("Header name")
            Group {
                if shouldMaskValue {
                    SecureField("Header value", text: binding(\.value))
                        .accessibilityLabel("Header value")
                } else {
                    TextField("Header value", text: binding(\.value))
                        .accessibilityLabel("Header value")
                }
            }
            Toggle("Sensitive", isOn: sensitivityBinding())
                .labelsHidden()
                .disabled(isSensitiveName)
                .reliableHelp("Mask this header value in the editor.")
            Button(action: onRemove) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .reliableHelp("Remove header")
                .accessibilityLabel("Remove header")
        }
    }

    /// Binds one header field and returns an updated value to the owning profile editor.
    private func binding<Value>(_ keyPath: WritableKeyPath<CustomHeader, Value>) -> Binding<Value> {
        Binding(
            get: { header[keyPath: keyPath] },
            set: { value in
                var updated = header
                updated[keyPath: keyPath] = value
                onChange(updated)
            }
        )
    }

    /// Masks values selected as sensitive or recognized as authentication-like by name.
    private var shouldMaskValue: Bool { header.sensitive || isSensitiveName }

    /// Detects names that must remain masked even when the user flag is cleared.
    private var isSensitiveName: Bool {
        CustomHeader.isSensitive(header.name, authHeaderName: authHeaderName)
    }

    /// Binds the name and promotes a header to sensitive when its name requires masking.
    private func nameBinding() -> Binding<String> {
        Binding(
            get: { header.name },
            set: { value in
                var updated = header
                updated.name = value
                if CustomHeader.isSensitive(value, authHeaderName: authHeaderName) {
                    updated.sensitive = true
                }
                onChange(updated)
            }
        )
    }

    /// Keeps automatic secret masking enabled while allowing users to opt other headers into masking.
    private func sensitivityBinding() -> Binding<Bool> {
        Binding(
            get: { shouldMaskValue },
            set: { value in
                var updated = header
                updated.sensitive = value
                onChange(updated)
            }
        )
    }
}
