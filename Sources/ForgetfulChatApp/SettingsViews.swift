// SettingsViews.swift — provider/default selection, visible system prompts, appearance and explicit settings transactions.
import AppKit
import Combine
import ForgetfulChat
import SwiftUI


/// Displays a persistent field label so populated provider values remain identifiable.
private struct NamedSettingsTextField: View {
    let title: String
    @Binding var text: String
    let axis: Axis
    let prompt: String?

    /// Associates the editable string, optional prompt, and multiline direction with a visible label.
    init(_ title: String, text: Binding<String>, axis: Axis = .horizontal, prompt: String? = nil) {
        self.title = title
        self._text = text
        self.axis = axis
        self.prompt = prompt
    }

    /// Keeps the label visible above the input instead of relying on disappearing placeholder text.
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: $text, prompt: prompt.map { Text($0) }, axis: axis).accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Labels a masked credential input without exposing its stored value.
private struct NamedSettingsSecureField: View {
    let title: String
    @Binding var text: String

    /// Binds the masked credential to a persistent visible label.
    init(_ title: String, text: Binding<String>) {
        self.title = title
        self._text = text
    }

    /// Renders a normal secure field with its label retained when the value is populated.
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            SecureField(title, text: $text).accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shows only the redacted synthetic request, never chat history or provider response text.
private struct ProviderTestPreviewView: View {
    let preview: ProviderConnectionPreview
    let identifier: String

    /// Keeps the endpoint and bounded request body together below their explicit preview action.
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Synthetic request preview").font(.headline)
            Text(preview.url).font(.caption.monospaced()).textSelection(.enabled)
            Text(preview.payload).font(.caption.monospaced()).textSelection(.enabled).lineLimit(12)
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityIdentifier(identifier)
    }
}

/// A stable list selection for a chat, image-generation or audio provider.
enum SettingsProviderSelection: Hashable {
    case chat(UUID)
    case image(UUID)
    case audio(UUID)
}

/// Finds an unused copy suffix without changing the source profile name.
func providerCopyName(_ name: String, existing: [String]) -> String {
    let names = Set(existing)
    var number = 1
    while names.contains("\(name)_copy\(number)") { number += 1 }
    return "\(name)_copy\(number)"
}

/// User-facing provider types offered by the Settings provider controls.
enum SettingsProviderKind {
    case localChat
    case stableDiffusion
    case zImageTurbo
    case chat
    case image
    case tts
    case stt
}

/// Adds one profile to the Settings draft; preset choices reuse matches, while new audio kinds remain independent of defaults.
@MainActor
func addSettingsProvider(_ kind: SettingsProviderKind, to store: SettingsStore) -> SettingsProviderSelection {
    store.beginDraft()
    switch kind {
    case .localChat:
        let preset = LocalProviderPresets.chat
        if let existing = store.draftSettings.providers.first(where: {
            $0.id == preset.id || $0.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == preset.baseURL
        }) {
            return .chat(existing.id)
        }
        store.updateDraft { $0.providers.append(preset) }
        return .chat(preset.id)
    case .stableDiffusion:
        let preset = LocalProviderPresets.image
        if let existing = store.draftSettings.allImageProviders.first(where: {
            $0.id == preset.id || ($0.apiFormat == .stableDiffusion &&
                $0.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == preset.baseURL)
        }) { return .image(existing.id) }
        store.addImageProvider(preset)
        return .image(preset.id)
    case .zImageTurbo:
        let preset = LocalProviderPresets.zImage
        let existing = store.draftSettings.allImageProviders.first(where: {
            $0.id == preset.id || $0.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == preset.baseURL
        })
        let providerID = existing?.id ?? preset.id
        if existing == nil { store.addImageProvider(preset) }
        store.updateDraft { $0.defaultImageProviderID = providerID }
        return .image(providerID)
    case .chat:
        let provider = ProviderConfig(name: "New OpenAI-compatible provider")
        // No blank model: that would invalidate the draft and disable model discovery.
        store.updateDraft { $0.providers.append(provider) }
        return .chat(provider.id)
    case .image:
        let provider = ImageProviderConfig()
        store.addImageProvider(provider)
        return .image(provider.id)
    case .tts:
        let provider = AudioProviderConfig(kind: .tts)
        store.addAudioProvider(provider)
        return .audio(provider.id)
    case .stt:
        let provider = AudioProviderConfig(kind: .stt)
        store.addAudioProvider(provider)
        return .audio(provider.id)
    }
}

/// Draft-backed settings editor with a shared provider list, isolated details and explicit Save/Cancel.

@MainActor
struct SettingsView: View {
    @ObservedObject var shell: AppShellModel
    let onCancel: () -> Void
    @State private var section = "Providers"
    @State private var selectedProvider: SettingsProviderSelection?
    @State private var pendingDeletion: SettingsProviderSelection?
    @State private var renamingProvider: SettingsProviderSelection?
    @State private var providerNameDraft = ""
    @State private var showDisconnectConfirmation = false
    @State private var confirmedDisconnectIDs: Set<UUID> = []
    @State private var showImageTestConfirmation = false
    @State private var imageTestStatus: String?
    @State private var imageTestPreview: ProviderConnectionPreview?
    @State private var isTestingImage = false
    @State private var imageTestTask: Task<Void, Never>?
    @State private var imageTestGeneration = UUID()
    @State private var saveError: String?
    @State private var isSaving = false

    /// Shows a persisted-schema draft, with live appearance preview and explicit network buttons.
    var body: some View {
        let _ = shell.viewGeneration
        let settings = shell.settingsStore.draftSettings
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Settings").font(.largeTitle.weight(.semibold))
                Spacer()
                if section == "Providers" {
                    Button("Add LLM Provider") { addProvider(.chat) }
                        .disabled(isSaving || shell.settingsStore.recoveryProblem != nil)
                    Button("Add Image Provider") { addProvider(.image) }
                        .disabled(isSaving || shell.settingsStore.recoveryProblem != nil)
                    Button("Add TTS Provider") { addProvider(.tts) }
                        .disabled(isSaving || shell.settingsStore.recoveryProblem != nil)
                    Button("Add STT Provider") { addProvider(.stt) }
                        .disabled(isSaving || shell.settingsStore.recoveryProblem != nil)
                }
            }
            SettingsAudioActivity(controller: shell.audioController, onStop: { shell.stopAudio(chatID: $0) })
            if shell.settingsStore.recoveryProblem != nil {
                Label("Saved settings could not be loaded. Repair the settings file and reopen the app to continue.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("settings-recovery-notice")
            }
            if !shell.settingsStore.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(shell.settingsStore.issues, id: \.self) { issue in Text(issue).foregroundStyle(.red) }
                }
                .font(.callout)
                .accessibilityIdentifier("settings-validation-issues")
            }
            Picker("Settings section", selection: $section) {
                Text("Providers").tag("Providers")
                Text("System Prompts").tag("System Prompts")
                Text("Appearance & Behavior").tag("Appearance & Behavior")
            }
            .pickerStyle(.segmented)
            sectionContent(settings: settings)
                .disabled(isSaving)
            HStack {
                Button("Clear Settings", action: clearSettings)
                    .reliableHelp("Clear Settings")
                    .accessibilityIdentifier("settings-clear")
                    .disabled(isSaving || shell.settingsStore.recoveryProblem != nil)
                Button("Import Settings…", action: importSettings)
                    .accessibilityIdentifier("settings-import")
                    .disabled(isSaving || shell.settingsStore.recoveryProblem != nil)
                Button("Export Settings…", action: exportSettings).disabled(isSaving)
                    .accessibilityIdentifier("settings-export")
                Spacer()
                Button("Cancel") {
                    shell.settingsStore.cancelDraft()
                    confirmedDisconnectIDs.removeAll()
                    shell.refresh()
                    onCancel()
                }
                .disabled(isSaving)
                Button(isSaving ? "Saving…" : "Save", action: saveSettings)
                    .buttonStyle(.borderedProminent)
                    .disabled(isSaving || !shell.settingsStore.hasUnsavedChanges || shell.settingsStore.recoveryProblem != nil || !shell.settingsStore.issues.isEmpty)
            }
            Text("Clear and Import change the draft. Click Save to apply; Cancel discards them.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .disclosureGroupStyle(WholeRowDisclosureStyle())
        .onAppear {
            shell.settingsStore.beginDraft()
            if let destination = shell.modelDestination { selectedProvider = .chat(destination.provider) }
            selectFirstProviderIfNeeded()
            shell.refresh()
        }
        .alert("Could Not Save Settings", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: { Text(saveError ?? "The settings file could not be saved.") }
        .confirmationDialog("Delete Provider?", isPresented: $showDisconnectConfirmation, titleVisibility: .visible) {
            Button("Delete Provider", role: .destructive) {
                if let pendingDeletion { deleteProvider(pendingDeletion) }
                pendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("The provider will be removed when you save Settings. Chats or audio actions using it will need a valid provider selection.")
        }
        .alert("Rename Provider", isPresented: Binding(get: { renamingProvider != nil }, set: { if !$0 { renamingProvider = nil } })) {
            TextField("Provider name", text: $providerNameDraft)
            Button("Cancel", role: .cancel) { renamingProvider = nil }
            Button("Rename") { renameProvider() }.disabled(providerNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Generate Test Image?", isPresented: $showImageTestConfirmation, titleVisibility: .visible) {
            Button("Generate Test Image") {
                runImageTest()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This sends the preview's synthetic prompt and parameters to the selected image provider, with a fresh seed when supported. The request may incur a charge; the generated image is discarded after the test.")
        }
        .onChange(of: selectedImageProvider) { _, _ in
            imageTestGeneration = UUID()
            imageTestTask?.cancel()
            isTestingImage = false
            imageTestPreview = nil
            imageTestStatus = nil
        }
        .onDisappear { imageTestTask?.cancel() }
    }

    /// Keeps the provider list visible while scrolling only the selected provider's fields.
    @ViewBuilder
    private func sectionContent(settings: AppSettings) -> some View {
        if section == "Providers" {
            HStack(alignment: .top, spacing: 10) {
                List {
                    Section("LLM Providers") {
                        ForEach(settings.providers) { provider in
                            providerSelectionRow(.chat(provider.id), name: provider.name.isEmpty ? "Unnamed provider" : provider.name,
                                subtitle: "OpenAI-compatible chat", defaultLabel: nil,
                                identifier: "settings-provider-\(provider.id)")
                        }
                    }
                    Section("Image Generation Providers") {
                        ForEach(settings.allImageProviders) { provider in
                            providerSelectionRow(.image(provider.id), name: provider.name.isEmpty ? "Image provider" : provider.name,
                                subtitle: provider.apiFormat == .stableDiffusion ? "Stable Diffusion image generation" : "Image generation",
                                defaultLabel: provider.id == settings.resolvedDefaultImageProviderID ? "Default for image generation" : nil,
                                identifier: "settings-image-provider-\(provider.id)")
                        }
                    }
                    Section("Audio Providers") {
                        ForEach(settings.audioProviders) { provider in
                            providerSelectionRow(.audio(provider.id), name: provider.name.isEmpty ? "Audio provider" : provider.name,
                                subtitle: provider.kind == .tts ? "Text to speech" : "Speech to text",
                                defaultLabel: isEffectiveDefault(provider, settings: settings) ? (provider.kind == .tts ? "Default for speech" : "Default for transcription") : nil,
                                identifier: "settings-audio-provider-\(provider.id)")
                        }
                    }
                }
                .listStyle(.sidebar)
                .frame(minWidth: 210, idealWidth: 240, maxWidth: 280)
                .accessibilityIdentifier("settings-provider-list")
                Divider()
                ScrollView {
                    Group {
                        switch selectedProvider {
                        case .chat(let id):
                            VStack(alignment: .leading) {
                                Button("Make a Copy") { copyProvider(.chat(id)) }
                                ProviderEditorRow(shell: shell, providerID: id) { requestDelete(id) }
                            }
                                .id(id)
                        case .image(let id):
                            imageSettings.id(id)
                        case .audio(let id):
                            AudioProviderEditor(shell: shell, providerID: id,
                                onCopy: { copyProvider(.audio(id)) },
                                onDelete: { requestProviderDeletion(.audio(id)) })
                            .id(id)
                        case nil:
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Add a provider to get started").font(.headline)
                                Text("Add a chat, image, text-to-speech or speech-to-text provider to get started.")
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding()
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if section == "System Prompts" {
            ScrollView { systemPromptSettings.padding(.vertical, 4) }
        } else {
            ScrollView { appearanceSettings.padding(.vertical, 4) }
        }
    }

    /// Selects the detail editor explicitly; adjacent rename/delete buttons never intercept the row's click target.
    private func providerSelectionRow(_ selection: SettingsProviderSelection, name: String, subtitle: String,
                                      defaultLabel: String?, identifier: String) -> some View {
        HStack(spacing: 8) {
            Button {
                selectedProvider = selection
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).lineLimit(2)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    if let defaultLabel { Text(defaultLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open provider settings: " + name)
            .accessibilityIdentifier(identifier)
            providerRowActions(selection, name: name)
        }
        .padding(6)
        .background(selectedProvider == selection ? Color.accentColor.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6))
    }

    /// Repairs a removed or absent selection without changing the provider draft.
    private func selectFirstProviderIfNeeded() {
        let settings = shell.settingsStore.draftSettings
        switch selectedProvider {
        case .chat(let id) where settings.providers.contains(where: { $0.id == id }): return
        case .image(let id) where settings.allImageProviders.contains(where: { $0.id == id }): return
        case .audio(let id) where settings.audioProviders.contains(where: { $0.id == id }): return
        default:
            selectedProvider = settings.providers.first.map { .chat($0.id) }
                ?? settings.allImageProviders.first.map { .image($0.id) }
                ?? settings.audioProviders.first.map { .audio($0.id) }
        }
    }

    /// Resolves the image profile selected in the shared list without changing the default profile.
    private var selectedImageProvider: ImageProviderConfig? {
        guard case .image(let id) = selectedProvider else { return nil }
        return shell.settingsStore.imageProviderDraft(id: id)
    }

    /// Reports the effective per-kind default, including the first-profile fallback when no explicit ID is saved.
    private func isEffectiveDefault(_ provider: AudioProviderConfig, settings: AppSettings) -> Bool {
        switch provider.kind {
        case .tts: return settings.resolvedTTSProvider?.id == provider.id
        case .stt: return settings.resolvedSTTProvider?.id == provider.id
        }
    }

    /// Edits the selected image profile and gates its test behind an explicit billable-request confirmation.
    private var imageSettings: some View {
        GroupBox("Image Provider") {
            VStack(alignment: .leading, spacing: 10) {
                if selectedImageProvider == nil {
                    Text("Choose an image provider from the list. Image requests never include chat history or attachments.")
                        .foregroundStyle(.secondary)
                    Button("Add Image Provider") {
                        addProvider(.image)
                    }
                    .disabled(shell.settingsStore.recoveryProblem != nil)
                } else {
                    imageDefaultToggle
                    imageTestControls
                    NamedSettingsTextField("Display name", text: imageBinding(\.name, fallback: "Image provider"))
                    NamedSettingsTextField("Base URL", text: imageBinding(\.baseURL, fallback: ""))
                        .textContentType(.URL)
                    Picker("Image API", selection: imageAPIFormatBinding()) {
                        Text("OpenAI-compatible images").tag(ImageAPIFormat.openAI)
                        Text("Stable Diffusion WebUI").tag(ImageAPIFormat.stableDiffusion)
                        Text("mfluxible native").tag(ImageAPIFormat.mflux)
                    }
                    NamedSettingsTextField("Image operation path", text: imageBinding(\.imagePath, fallback: "images/generations"))
                    NamedSettingsTextField("Image model ID", text: imageBinding(\.modelID, fallback: ""))
                        .disabled(selectedImageProvider?.apiFormat == .stableDiffusion)
                    NamedSettingsTextField("Default image resolution", text: imageDefaultSizeBinding(), prompt: "Provider default")
                        .reliableHelp("Enter WIDTHxHEIGHT, or leave blank or enter 0 for Provider default")
                    NamedSettingsTextField("Width and height increment (px)", text: imageResolutionStepBinding())
                        .reliableHelp("Requested dimensions must be multiples of this value; blank or invalid values use 1")
                    NamedSettingsTextField("Maximum resolution", text: imageBinding(\.maximumResolution, fallback: "3840x2160"))
                        .reliableHelp("Maximum request size as WIDTHxHEIGHT, for example 1024x768")
                    Picker("Response format", selection: imageBinding(\.responseFormat, fallback: .b64json)) {
                            Text("b64_json").tag(ImageResponseFormat.b64json)
                            Text("URL").tag(ImageResponseFormat.url)
                            Text("Omit").tag(ImageResponseFormat.omit)
                        }
                        .disabled(selectedImageProvider?.apiFormat != .openAI)
                    Picker("Authentication", selection: imageBinding(\.auth.mode, fallback: .none)) {
                        Text("None").tag(AuthMode.none)
                        Text("Bearer token").tag(AuthMode.bearer)
                        Text("Custom header").tag(AuthMode.header)
                    }
                    if selectedImageProvider?.auth.mode == .header {
                        NamedSettingsTextField("Header name", text: imageBinding(\.auth.headerName, fallback: "Authorization"))
                    }
                    NamedSettingsSecureField("Token / secret", text: imageBinding(\.auth.secret, fallback: ""))
                    GroupBox("Headers & Timeouts") {
                        VStack(alignment: .leading) {
                            if let provider = selectedImageProvider {
                                ForEach(provider.customHeaders) { header in
                                    HStack {
                                        NamedSettingsTextField("Header name", text: imageHeaderBinding(header.id, keyPath: \.name))
                                        NamedSettingsSecureField("Header value", text: imageHeaderBinding(header.id, keyPath: \.value))
                                        Button("Remove") {
                                            var updated = provider
                                            updated.customHeaders.removeAll { $0.id == header.id }
                                            shell.settingsStore.updateImageProvider(updated)
                                            shell.refresh()
                                        }
                                    }
                                }
                                Button("Add Header") {
                                    var updated = provider
                                    updated.customHeaders.append(CustomHeader())
                                    shell.settingsStore.updateImageProvider(updated)
                                    shell.refresh()
                                }
                            }
                            NamedSettingsTextField("First byte (seconds)", text: imageIntegerBinding(\.firstByteTimeoutSeconds))
                            NamedSettingsTextField("Idle (seconds)", text: imageIntegerBinding(\.idleTimeoutSeconds))
                            NamedSettingsTextField("Total (seconds)", text: imageIntegerBinding(\.totalTimeoutSeconds))
                        }
                    }
                    if let image = selectedImageProvider {
                        ImageGenerationSettingsEditor(provider: Binding(
                            get: { selectedImageProvider ?? image },
                            set: { updated in shell.settingsStore.updateImageProvider(updated); shell.refresh() }
                        ))
                        .id(image.id)
                    }
                    NamedSettingsTextField("Additional JSON parameters", text: imageBinding(\.extraJSON, fallback: ""), axis: .vertical)
                        .lineLimit(2...5)
                    Button("Remove Image Provider", role: .destructive) {
                        if let id = selectedImageProvider?.id { requestProviderDeletion(.image(id)) }
                    }
                    if let selectedProvider {
                        Button("Make a Copy") { copyProvider(selectedProvider) }
                    }

                }
            }
            .textFieldStyle(.roundedBorder)
        }
    }

    /// Edits one header in the selected image profile without replacing unrelated fields.
    private func imageHeaderBinding(_ id: UUID, keyPath: WritableKeyPath<CustomHeader, String>) -> Binding<String> {
        Binding(get: { selectedImageProvider?.customHeaders.first { $0.id == id }?[keyPath: keyPath] ?? "" }, set: { value in
            guard var provider = selectedImageProvider,
                  let index = provider.customHeaders.firstIndex(where: { $0.id == id }) else { return }
            provider.customHeaders[index][keyPath: keyPath] = value
            shell.settingsStore.updateImageProvider(provider)
            shell.refresh()
        })
    }

    /// Uses the shared numeric validation surface for image-provider deadlines.
    private func imageIntegerBinding(_ keyPath: WritableKeyPath<ImageProviderConfig, Int>) -> Binding<String> {
        Binding(get: { String(selectedImageProvider?[keyPath: keyPath] ?? 0) }, set: { value in
            guard var provider = selectedImageProvider, let number = Int(value) else { return }
            provider[keyPath: keyPath] = number
            shell.settingsStore.updateImageProvider(provider)
            shell.refresh()
        })
    }

    /// Marks one image profile as the exclusive fallback when a chat has no inherited image choice.
    private var imageDefaultToggle: some View {
        let providerID = selectedImageProvider?.id
        let isDefault = providerID != nil && providerID == shell.settingsStore.draftSettings.resolvedDefaultImageProviderID
        return Toggle("Default for image generation", isOn: Binding(
            get: { providerID != nil && providerID == shell.settingsStore.draftSettings.resolvedDefaultImageProviderID },
            set: { selected in
                guard selected, let providerID else { return }
                shell.settingsStore.updateDraft { $0.defaultImageProviderID = providerID }
                shell.refresh()
            }
        ))
        .toggleStyle(.checkbox)
        .disabled(isDefault || providerID == nil)
        .reliableHelp("Default image provider")
        .accessibilityIdentifier("image-provider-default")
    }

    /// Makes every app-provided system instruction visible and editable without sending a request.
    private var systemPromptSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("These prompts are combined with the provider system prompt, or its chat override. Built-in guidance follows your language, with English as a fallback. Changes apply to future requests after Save.")
                .font(.callout).foregroundStyle(.secondary)
            systemPromptEditor("Global system prompt", text: settingsPromptBinding(\.globalSystemPrompt),
                               explanation: "Added to every LLM request. Leave empty to add no global instruction.",
                               identifier: "global-system-prompt")
            systemPromptEditor("Image action instructions", text: settingsPromptBinding(\.imageActionInstructions),
                               explanation: "Used by providers with Image actions enabled to interpret your request and conversation, prepare image prompts, or ask for clarification. The app validates the action and manages image generation.",
                               identifier: "image-action-instructions")
            systemPromptEditor("Image prompt instructions", text: settingsPromptBinding(\.imagePromptInstructions),
                               explanation: "Prompt-writing guidance included with the image action policy when Image actions is enabled. The action policy and provider protocol determine the response format.",
                               identifier: "image-prompt-instructions")
            systemPromptEditor("Different-scene image instructions", text: settingsPromptBinding(\.imageVariationInstructions),
                               explanation: "Guidance for different-scene image actions. The model prepares a self-contained prompt per scene, preserving shared characters and story details.",
                               identifier: "image-variation-instructions")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Labels a tall plain-text prompt editor and explains which requests receive its exact contents.
    private func systemPromptEditor(_ title: String, text: Binding<String>, explanation: String, identifier: String) -> some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 6) {
                Text(explanation).font(.callout).foregroundStyle(.secondary)
                TextEditor(text: text)
                    .font(.body)
                    .frame(minHeight: 130, idealHeight: 160, maxHeight: 240)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                    .accessibilityLabel(title)
                    .accessibilityIdentifier(identifier)
            }
        }
    }

    /// Edits only the active settings draft; neither typing nor Save contacts a provider.
    private func settingsPromptBinding(_ keyPath: WritableKeyPath<AppSettings, String>) -> Binding<String> {
        Binding(
            get: { shell.settingsStore.draftSettings[keyPath: keyPath] },
            set: { value in
                shell.settingsStore.updateDraft { $0[keyPath: keyPath] = value }
                shell.refresh()
            }
        )
    }

    /// Edits validated appearance values with a real preview; Cancel restores the last committed values.
    private var appearanceSettings: some View {
        let appearance = shell.settingsStore.appearanceValues
        return VStack(alignment: .leading, spacing: 10) {
            GroupBox("Appearance") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Color scheme", selection: appearanceBinding(\.colorScheme)) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    labeledSlider("UI size", value: appearanceBinding(\.uiSize), range: 11...17)
                    Picker("Message font", selection: appearanceBinding(\.messageFont)) {
                        ForEach(["system", "Menlo", "SF Mono", "Monaco"], id: \.self) { Text($0).tag($0) }
                    }
                    labeledSlider("Message font size", value: appearanceBinding(\.messageFontSize), range: 12...24)
                    Picker("Code font", selection: appearanceBinding(\.codeFont)) {
                        ForEach(["system monospaced", "Menlo", "SF Mono", "Monaco"], id: \.self) { Text($0).tag($0) }
                    }
                    labeledSlider("Code font size", value: appearanceBinding(\.codeFontSize), range: 10...20)
                    Toggle("Use Up/Down arrows for prompt history", isOn: Binding(
                        get: { shell.settingsStore.draftSettings.promptHistoryEnabled },
                        set: { enabled in
                            shell.settingsStore.updateDraft { $0.promptHistoryEnabled = enabled }
                            shell.refresh()
                        }))
                        .reliableHelp("Use Up/Down for prompt history")
                    Toggle("Hide thoughts by default", isOn: appearanceBinding(\.hideThoughtsByDefault))
                        .reliableHelp("Collapse thought sections by default")
                    Text("Preview — readable chat text and code")
                        .font(appearanceFont(appearance.messageFont, size: appearance.messageFontSize))
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            GroupBox("Behavior") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Maximum images per batch")
                        TextField("Maximum images per batch", text: Binding(
                            get: { String(shell.settingsStore.draftSettings.imageBatchLimit) },
                            set: { text in shell.settingsStore.updateDraft { $0.imageBatchLimit = Int(text) ?? 0 }; shell.refresh() }))
                            .frame(width: 100).accessibilityIdentifier("settings-image-batch-limit")
                    }
                    Text("1–99. Sent to the model on every image-capable request and enforced for the whole batch.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Beep when a long task completes", isOn: Binding(
                        get: { shell.settingsStore.draftSettings.completionBeepEnabled },
                        set: { value in shell.settingsStore.updateDraft { $0.completionBeepEnabled = value }; shell.refresh() }))
                        .accessibilityIdentifier("settings-completion-beep")
                    HStack {
                        Text("Beep after (seconds)")
                        TextField("Beep after (seconds)", text: Binding(
                            get: { String(shell.settingsStore.draftSettings.completionBeepAfterSeconds) },
                            set: { text in shell.settingsStore.updateDraft { $0.completionBeepAfterSeconds = Int(text) ?? 0 }; shell.refresh() }))
                            .accessibilityIdentifier("settings-completion-beep-seconds")
                            .frame(width: 100)
                    }
                    Text("1–86400 seconds; default 60. One quiet, short tone on success, including an entire image batch. Stopped or failed tasks stay silent.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Confirm before deleting chats and providers", isOn: Binding(
                        get: { shell.settingsStore.draftSettings.confirmBeforeDeleting },
                        set: { value in shell.settingsStore.updateDraft { $0.confirmBeforeDeleting = value }; shell.refresh() }))
                    HStack {
                        Text("Characters per estimated token")
                        TextField("Characters per estimated token", value: Binding(
                            get: { shell.settingsStore.draftSettings.tokenCharactersPerToken },
                            set: { value in shell.settingsStore.updateDraft { $0.tokenCharactersPerToken = value }; shell.refresh() }), format: .number.precision(.fractionLength(0...6)))
                            .frame(width: 100)
                    }
                    HStack {
                        Text("Session memory limit (MiB)")
                        TextField("Session memory limit (MiB)", value: Binding(
                            get: { shell.settingsStore.draftSettings.sessionMemoryLimitMiB },
                            set: { value in shell.settingsStore.updateDraft { $0.sessionMemoryLimitMiB = value }; shell.refresh() }), format: .number)
                            .frame(width: 100)
                    }
                    Text("64–16384 MiB. Limits session content and request reservations, not total app RAM. Lowering the limit preserves existing content and blocks growth until usage fits. Applies after Save.")
                        .font(.caption).foregroundStyle(.secondary)
                Toggle("Confirm before quitting", isOn: Binding(
                    get: { shell.settingsStore.draftSettings.behavior.quitConfirm },
                    set: { value in
                        shell.settingsStore.updateDraft { $0.behavior.quitConfirm = value }
                        shell.refresh()
                    }
                ))
                }
            }
        }
    }

    /// Labels and previews a bounded numeric setting.
    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(title); Spacer(); Text(value.wrappedValue, format: .number.precision(.fractionLength(0))) }
            Slider(value: value, in: range, step: 1)
        }
    }

    /// Changes the image dialect, operation path and compatible resolution defaults in one draft edit.
    private func imageAPIFormatBinding() -> Binding<ImageAPIFormat> {
        Binding(
            get: { selectedImageProvider?.apiFormat ?? .openAI },
            set: { format in
                guard var provider = selectedImageProvider else { return }
                let previousFormat = provider.apiFormat
                if previousFormat != format {
                    do {
                        try provider.setGenerationKey(nil, guidance: true)
                        try provider.setGenerationKey(nil, guidance: false)
                    } catch { saveError = "Fix image Additional JSON parameters before changing the API." }
                    provider.generationControls = format == .stableDiffusion ? nil : ImageGenerationControls()
                }
                provider.apiFormat = format
                switch format {
                case .stableDiffusion: provider.imagePath = "sdapi/v1/txt2img"
                case .mflux:
                    provider.imagePath = "mfluxible/v1/images/generations"
                    if provider.resolutionStep == 1 { provider.resolutionStep = 16 }
                    if provider.baseURL.hasSuffix("/v1") { provider.baseURL = String(provider.baseURL.dropLast(3)) }
                case .openAI: provider.imagePath = "images/generations"
                }
                if format == .stableDiffusion, previousFormat != .stableDiffusion {
                    if provider.resolutionStep == 1 { provider.resolutionStep = 8 }
                    let maximumParts = provider.maximumResolution.split(separator: "x", omittingEmptySubsequences: false)
                    if maximumParts.count == 2,
                       let width = Int(maximumParts[0]), let height = Int(maximumParts[1]),
                       width >= 64, height >= 64 {
                        provider.maximumResolution = "\(min(width, 2048))x\(min(height, 2048))"
                    } else {
                        provider.maximumResolution = "2048x2048"
                    }
                    if let defaultSize = provider.defaultSize {
                        let defaultParts = defaultSize.split(separator: "x", omittingEmptySubsequences: false)
                        let maximumDimensions = provider.maximumResolution.split(separator: "x", omittingEmptySubsequences: false)
                        if defaultParts.count == 2,
                           let width = Int(defaultParts[0]), let height = Int(defaultParts[1]),
                           maximumDimensions.count == 2,
                           let maximumWidth = Int(maximumDimensions[0]), let maximumHeight = Int(maximumDimensions[1]),
                           width >= 64, height >= 64, width <= 2048, height <= 2048,
                           width <= maximumWidth, height <= maximumHeight,
                           width.isMultiple(of: provider.resolutionStep), height.isMultiple(of: provider.resolutionStep),
                           width.isMultiple(of: 8), height.isMultiple(of: 8) {
                            provider.defaultSize = "\(width)x\(height)"
                        } else {
                            provider.defaultSize = nil
                        }
                    }
                }
                shell.settingsStore.updateImageProvider(provider)
                shell.refresh()
            }
        )
    }

    /// Binds a public image-provider field to its SettingsStore draft value.
    private func imageBinding<Value>(_ keyPath: WritableKeyPath<ImageProviderConfig, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { selectedImageProvider?[keyPath: keyPath] ?? fallback },
            set: { value in
                guard var provider = selectedImageProvider else { return }
                let previousModel = provider.modelID
                let previousEndpoint = provider.baseURL
                provider[keyPath: keyPath] = value
                if provider.modelID != previousModel || provider.baseURL != previousEndpoint {
                    // A support declaration belongs to one exact model. Malformed raw JSON remains visible and blocks Save.
                    do {
                        try provider.setGenerationKey(nil, guidance: true)
                        try provider.setGenerationKey(nil, guidance: false)
                    } catch { saveError = "Fix image Additional JSON parameters before saving the changed model." }
                    provider.generationControls = ImageGenerationControls()
                }
                shell.settingsStore.updateImageProvider(provider)
                shell.refresh()
            }
        )
    }

    /// Binds the optional default size, mapping blank, zero and the visible choice to provider-default behavior.
    private func imageDefaultSizeBinding() -> Binding<String> {
        Binding(
            get: { selectedImageProvider?.defaultSize ?? "" },
            set: { value in
                guard var provider = selectedImageProvider else { return }
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let normalized = trimmed.lowercased()
                let zeroPair = normalized == "0x0"
                provider.defaultSize = trimmed.isEmpty || normalized == "0" || zeroPair || normalized == "provider default"
                    ? nil : trimmed
                shell.settingsStore.updateImageProvider(provider)
                shell.refresh()
            }
        )
    }

    /// Binds the provider's dimension multiple and restores the documented safe fallback for malformed input.
    private func imageResolutionStepBinding() -> Binding<String> {
        Binding(
            get: { String(selectedImageProvider?.resolutionStep ?? 1) },
            set: { value in
                guard var provider = selectedImageProvider else { return }
                let parsed = Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
                provider.resolutionStep = parsed.flatMap { (1...256).contains($0) ? $0 : nil } ?? 1
                shell.settingsStore.updateImageProvider(provider)
                shell.refresh()
            }
        )
    }

    /// Binds one flat appearance facade field and applies changes immediately for preview.
    private func appearanceBinding<Value>(_ keyPath: WritableKeyPath<SettingsStore.AppearanceDraft, Value>) -> Binding<Value> {
        Binding(
            get: { shell.settingsStore.appearanceValues[keyPath: keyPath] },
            set: { value in
                var appearance = shell.settingsStore.appearanceValues
                appearance[keyPath: keyPath] = value
                shell.settingsStore.updateAppearance(appearance)
                shell.refresh()
            }
        )
    }

    /// Adds the chosen provider type and immediately reveals its settings beside the list.
    private func addProvider(_ kind: SettingsProviderKind) {
        selectedProvider = addSettingsProvider(kind, to: shell.settingsStore)
        shell.refresh()
    }

    /// Copies all fields into a fresh identity without changing the original or making the copy a default.
    private func copyProvider(_ selection: SettingsProviderSelection) {
        let settings = shell.settingsStore.draftSettings
        switch selection {
        case .chat(let id):
            guard var copy = settings.providers.first(where: { $0.id == id }) else { return }
            copy.id = UUID()
            copy.name = providerCopyName(copy.name, existing: settings.providers.map(\.name))
            shell.settingsStore.updateDraft { $0.providers.append(copy) }
            selectedProvider = .chat(copy.id)
        case .image(let id):
            guard var copy = settings.allImageProviders.first(where: { $0.id == id }) else { return }
            copy.id = UUID()
            copy.name = providerCopyName(copy.name, existing: settings.allImageProviders.map(\.name))
            shell.settingsStore.addImageProvider(copy)
            selectedProvider = .image(copy.id)
        case .audio(let id):
            guard let copy = shell.settingsStore.copyAudioProvider(id: id) else { return }
            selectedProvider = .audio(copy.id)
        }
        shell.refresh()
    }

    /// Provides explicit small row actions without a context menu.
    private func providerRowActions(_ selection: SettingsProviderSelection, name: String) -> some View {
        HStack(spacing: 8) {
            Button { renamingProvider = selection; providerNameDraft = name } label: { Image(systemName: "pencil") }
                .reliableHelp("Rename provider").accessibilityLabel("Rename provider: \(name)")
            Button { requestProviderDeletion(selection) } label: { Image(systemName: "trash") }
                .reliableHelp("Delete provider").accessibilityLabel("Delete provider: \(name)")
        }.buttonStyle(.borderless).font(.caption)
    }

    /// Renames only the selected draft profile; persistence still requires Save.
    private func renameProvider() {
        let name = providerNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let selection = renamingProvider else { return }
        switch selection {
        case .chat(let id):
            shell.settingsStore.updateDraft { settings in
                if let index = settings.providers.firstIndex(where: { $0.id == id }) { settings.providers[index].name = name }
            }
        case .image(let id):
            if var provider = shell.settingsStore.imageProviderDraft(id: id) {
                provider.name = name
                shell.settingsStore.updateImageProvider(provider)
            }
        case .audio(let id):
            if var provider = shell.settingsStore.audioProviderDraft(id: id) {
                provider.name = name
                shell.settingsStore.updateAudioProvider(provider)
            }
        }
        renamingProvider = nil
        shell.refresh()
    }

    /// Routes detail-panel removal through the same preference as the list trash icon.
    private func requestDelete(_ id: UUID) { requestProviderDeletion(.chat(id)) }

    /// Uses the saved confirmation preference; pending provider edits are never committed by deletion.
    private func requestProviderDeletion(_ selection: SettingsProviderSelection) {
        if shell.settingsStore.current.confirmBeforeDeleting {
            pendingDeletion = selection
            showDisconnectConfirmation = true
        } else { deleteProvider(selection) }
    }

    /// Stages removal and records authorization to disconnect referenced chats on Save.
    private func deleteProvider(_ selection: SettingsProviderSelection) {
        switch selection {
        case .chat(let id): removeProvider(id, confirmedDisconnect: true)
        case .image(let id):
            shell.settingsStore.removeImageProvider(id: id)
            selectFirstProviderIfNeeded()
            shell.refresh()
        case .audio(let id):
            shell.settingsStore.removeAudioProvider(id: id)
            selectFirstProviderIfNeeded()
            shell.refresh()
        }
    }

    /// Removes a provider from the draft and retains the explicit disconnection choice for Save.
    private func removeProvider(_ id: UUID, confirmedDisconnect: Bool) {
        shell.settingsStore.updateDraft {
            $0.providers.removeAll { $0.id == id }
            if $0.defaultChatProviderID == id { $0.defaultChatProviderID = nil }
        }
        if confirmedDisconnect { confirmedDisconnectIDs.insert(id) }
        selectFirstProviderIfNeeded()
        shell.refresh()
    }

    /// Clears the whole editable configuration in RAM; only Save persists the reset and disconnects affected chats.
    private func clearSettings() {
        do {
            try shell.settingsStore.clearDraft()
            confirmedDisconnectIDs = Set(shell.settingsStore.committed.providers.map(\.id))
            selectedProvider = nil
            shell.refresh()
        } catch { saveError = error.localizedDescription }
    }

    /// Reads a bounded settings file into the draft after an explicit replacement warning.
    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try SettingsTransfer.read(from: url)
            let alert = NSAlert()
            alert.messageText = "Replace all settings?"
            alert.informativeText = "This replaces the entire settings draft, including providers and credentials. Save applies it; Cancel discards it. Chats whose providers are removed will be disconnected."
            alert.addButton(withTitle: "Replace Draft")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try shell.settingsStore.importDraft(SettingsTransfer.encode(imported))
            confirmedDisconnectIDs = Set(shell.settingsStore.committed.providers.map(\.id))
                .subtracting(imported.providers.map(\.id))
            selectedProvider = nil
            selectFirstProviderIfNeeded()
            shell.refresh()
        } catch { saveError = error.localizedDescription }
    }

    /// Exports the entire visible draft, including credentials, only to an explicit destination.
    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ForgetfulChat-settings.json"
        panel.message = "Exports all settings in this draft, including API keys and sensitive headers. Store the file privately."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try SettingsTransfer.write(shell.settingsStore.draftSettings, to: url) }
        catch { saveError = error.localizedDescription }
    }

    /// Saves validated settings, then applies only committed provider deletions to current chats.
    private func saveSettings() {
        guard !isSaving else { return }
        isSaving = true
        let selections = shell.chatsStore.chats.compactMap { chat -> (providerID: UUID, modelID: String)? in
            guard let providerID = chat.providerID, let modelID = chat.modelID else { return nil }
            return (providerID, modelID)
        }
        let choices = Dictionary(uniqueKeysWithValues: confirmedDisconnectIDs.map { ($0, ProviderDeletionChoice.disconnected) })
        Task {
            do {
                let result = try await shell.settingsStore.commit(chatSelections: selections, deletionChoices: choices)
                if !result.deletedProviderIDs.isEmpty {
                    shell.chatsStore.applyProviderDeletions(replacedBy: [:], disconnected: Set(result.deletedProviderIDs))
                }
                confirmedDisconnectIDs.removeAll()
                shell.settingsStore.beginDraft()
                shell.refresh()
            } catch {
                saveError = error.localizedDescription
            }
            isSaving = false
        }
    }

    /// Keeps test actions and their visible outcome together above the image provider's fields.
    private var imageTestControls: some View {
        GroupBox("Image Provider Test") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button("Preview Test Request") { prepareImagePreview() }
                    Button(isTestingImage ? "Testing…" : "Generate Test Image") {
                        prepareImagePreview()
                        if imageTestPreview != nil { showImageTestConfirmation = true }
                    }
                }
                .disabled(isTestingImage || shell.settingsStore.recoveryProblem != nil)
                if let imageTestStatus {
                    Text(imageTestStatus).font(.callout).textSelection(.enabled)
                        .accessibilityIdentifier("image-provider-test-status")
                }
                if let imageTestPreview { ProviderTestPreviewView(preview: imageTestPreview, identifier: "image-test-request-preview") }
                Text("Generate Test Image sends a synthetic prompt with a fresh seed when supported and may incur a charge. Save never contacts the provider.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Reports preview success or a selected-profile validation error instead of silently doing nothing.
    private func prepareImagePreview() {
        guard let provider = selectedImageProvider else {
            imageTestPreview = nil
            imageTestStatus = "Select an image provider before testing."
            return
        }
        let issues = ProviderConnectionTest.imageValidationIssues(provider: provider, settings: shell.settingsStore.draftSettings)
        imageTestPreview = issues.isEmpty ? shell.imageProviderPreview(providerID: provider.id) : nil
        imageTestStatus = imageTestPreview != nil ? "Preview ready — no request was sent."
            : (issues.isEmpty ? "The selected image provider could not build a test request. Review its endpoint and parameters." : issues.joined(separator: "\n"))
    }

    /// Makes one confirmed request for the captured profile, ignoring late outcomes after profile selection changes.
    private func runImageTest() {
        guard !isTestingImage, let provider = selectedImageProvider else { return }
        let settings = shell.settingsStore.draftSettings
        let issues = ProviderConnectionTest.imageValidationIssues(provider: provider, settings: settings)
        guard issues.isEmpty else { imageTestStatus = issues.joined(separator: "\n"); return }
        let generation = UUID()
        imageTestGeneration = generation
        isTestingImage = true
        imageTestStatus = "Testing image provider…"
        imageTestTask = Task {
            let tester = ProviderConnectionTest(coordinator: shell.requestCoordinator)
            let result = await tester.runImageProvider(provider, settings: settings)
            guard generation == imageTestGeneration else { return }
            switch result {
            case .succeeded: imageTestStatus = "Image provider test succeeded: the returned image was validated."
            case .failed(let message): imageTestStatus = "Image provider test failed: " + message
            case .cancelled: imageTestStatus = "Image provider test canceled."
            }
            isTestingImage = false
            imageTestTask = nil
            shell.refresh()
        }
    }


}

/// Edits provider configuration and curated models with explicit metadata discovery.
@MainActor
struct ProviderEditorRow: View {
    @ObservedObject var shell: AppShellModel
    let providerID: UUID
    let onDelete: () -> Void
    @State private var catalog: [ModelEntry] = []
    @State private var showsCatalog = false
    @State private var modelSearch = ""
    @State private var editingModelID: String?
    @State private var revealsToken = false
    @State private var showsLimitHelp = false
    @State private var isDiscovering = false
    @State private var statusMessage: String?
    @State private var numericDrafts: [String: String] = [:]

    /// Edits only the SettingsStore draft; secret values stay masked unless explicitly revealed.
    var body: some View {
        let _ = shell.viewGeneration
        if let provider = shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID }) {
            GroupBox(provider.name.isEmpty ? "Provider" : provider.name) {
                VStack(alignment: .leading, spacing: 12) {
                    NamedSettingsTextField("Base URL", text: providerBinding(\.baseURL, fallback: "")).textContentType(.URL)
                    GroupBox("Authentication & Headers") {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker("Authentication", selection: providerBinding(\.auth.mode, fallback: .none)) {
                                Text("None").tag(AuthMode.none)
                                Text("Bearer token").tag(AuthMode.bearer)
                                Text("Custom header").tag(AuthMode.header)
                            }
                            if provider.auth.mode == .header {
                                NamedSettingsTextField("Header name", text: providerBinding(\.auth.headerName, fallback: "Authorization"))
                            }
                            HStack {
                                Group {
                                    if revealsToken { NamedSettingsTextField("Token / secret", text: providerBinding(\.auth.secret, fallback: "")) }
                                    else { NamedSettingsSecureField("Token / secret", text: providerBinding(\.auth.secret, fallback: "")) }
                                }
                                Button(revealsToken ? "Hide" : "Show") { revealsToken.toggle() }
                                    .accessibilityLabel(revealsToken ? "Hide token" : "Reveal token")
                            }
                            ForEach(provider.customHeaders) { header in headerEditor(header) }
                            Button("Add Header") {
                                shell.settingsStore.updateDraft { settings in
                                    guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                                    settings.providers[index].customHeaders.append(CustomHeader())
                                }
                                shell.refresh()
                            }
                        }
                    }
                    GroupBox("Models & Capabilities") {
                        VStack(alignment: .leading, spacing: 8) {
                            if provider.models.isEmpty { Text("No model IDs configured.").foregroundStyle(.secondary) }
                            ForEach(provider.models) { model in
                                HStack {
                                    Text(model.name).lineLimit(1)
                                    if model.name != model.id { Text(model.id).font(.caption).foregroundStyle(.secondary) }
                                    Spacer()
                                    defaultModelButton(model, provider: provider)
                                    Button { editingModelID = model.id } label: { Image(systemName: "gearshape") }
                                        .reliableHelp("Settings for " + model.id).accessibilityLabel("Settings for " + model.id)
                                    Button { removeModel(model.id) } label: { Image(systemName: "trash") }
                                        .reliableHelp("Remove " + model.id).accessibilityLabel("Remove " + model.id)
                                }.padding(.vertical, 4)
                                Divider()
                            }
                            HStack {
                                Button(isDiscovering ? "Fetching…" : "Fetch Models") { discoverModels() }
                                    .disabled(isDiscovering || shell.settingsStore.recoveryProblem != nil || !shell.settingsStore.issues.isEmpty)
                                Button("Add Manual Model") { addManualModel() }
                                Spacer()
                                Button("Delete Provider", role: .destructive, action: onDelete)
                            }
                            if let statusMessage {
                                Text(statusMessage).font(.callout).textSelection(.enabled)
                                    .accessibilityIdentifier("provider-discovery-status")
                            }
                            Text("Fetch Models reads metadata with GET; it never runs inference. Save never contacts the provider.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    DisclosureGroup("Advanced Transport") {
                        VStack(alignment: .leading, spacing: 8) {
                            NamedSettingsTextField("Display name", text: providerBinding(\.name, fallback: ""))
                            NamedSettingsTextField("Chat operation path", text: providerBinding(\.paths.chat, fallback: "chat/completions"))
                            NamedSettingsTextField("Models operation path", text: providerBinding(\.paths.models, fallback: "models"))
                            Picker("Image actions", selection: providerBinding(\.imageActionMode, fallback: .nativeTools)) {
                                Text("Native tool calling").tag(ImageActionMode.nativeTools)
                                Text("Structured JSON").tag(ImageActionMode.structured)
                                Text("Disabled").tag(ImageActionMode.disabled)
                            }
                            .accessibilityIdentifier("provider-image-action-mode")
                            Text("Use Structured JSON if the chat provider does not support native tools. Image actions use the selected image provider.")
                                .font(.caption).foregroundStyle(.secondary)
                            Picker("Model list response", selection: providerBinding(\.modelListPath, fallback: "data")) {
                                Text("data envelope").tag("data")
                                Text("bare array ($)").tag("$")
                            }
                            HStack {
                                NamedSettingsTextField("First byte (seconds)", text: providerIntBinding(\.firstByteTimeoutSeconds))
                                NamedSettingsTextField("Idle (seconds)", text: providerIntBinding(\.idleTimeoutSeconds))
                                NamedSettingsTextField("Total (seconds)", text: providerIntBinding(\.chatTotalTimeoutSeconds))
                            }
                        }
                    }
                    DisclosureGroup("Context & Generation Limits") { tokenControls(provider: provider) }
                    DisclosureGroup("Provider Defaults & Thought Parsing") {
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Provider system prompt").font(.caption).foregroundStyle(.secondary)
                                TextEditor(text: providerBinding(\.systemPrompt, fallback: ""))
                                    .font(.body)
                                    .frame(minHeight: 110, idealHeight: 130, maxHeight: 180)
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                                    .accessibilityLabel("Provider system prompt")
                                    .accessibilityIdentifier("provider-system-prompt")
                            }
                            HStack {
                                NamedSettingsTextField("Temperature (blank = 1)", text: providerOptionalDoubleBinding(\.parameters.temperature, key: "temperature"))
                                NamedSettingsTextField("Top P (blank = provider default)", text: providerOptionalDoubleBinding(\.parameters.topP, key: "top-p"))
                            }
                            NamedSettingsTextField("Seed (blank = provider default)", text: providerOptionalIntBinding(\.parameters.seed, key: "seed"))
                            NamedSettingsTextField("Stop sequences (one per line, up to 4)", text: stopSequenceBinding(), axis: .vertical).lineLimit(1...4)
                            NamedSettingsTextField("Extra JSON parameters", text: providerBinding(\.parameters.extraJSON, fallback: ""), axis: .vertical).lineLimit(2...5)
                            Picker("Thought parsing", selection: thoughtModeBinding()) {
                                ForEach(["auto", "native", "markers", "both", "off"], id: \.self) { mode in Text(mode).tag(mode) }
                            }
                            NamedSettingsTextField("Native thought fields (comma separated)", text: thoughtPathBinding())
                            if let firstMarker = provider.thoughtProfile.markerPairs.first {
                                NamedSettingsTextField("Thought opening marker", text: markerBinding(pairID: firstMarker.id, opening: true))
                                NamedSettingsTextField("Thought closing marker", text: markerBinding(pairID: firstMarker.id, opening: false))
                            }
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            .onAppear {
                if let destination = shell.modelDestination, destination.provider == providerID {
                    editingModelID = destination.model
                    shell.modelDestination = nil
                }
            }
            .sheet(isPresented: $showsCatalog) { modelCatalog }
            .sheet(isPresented: Binding(get: { editingModelID != nil }, set: { if !$0 { editingModelID = nil } })) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Model Settings").font(.title2)
                    ScrollView {
                        if let model = shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.models.first(where: { $0.id == editingModelID }) {
                            modelEditor(model)
                        }
                    }
                    HStack { Spacer(); Button("Done") { editingModelID = nil } }
                }.padding(20).frame(width: 560, height: 520)
            }
            .onChange(of: provider) { _, _ in
                statusMessage = nil
            }
            .onChange(of: providerID) { _, _ in numericDrafts.removeAll() }
        }
    }

    /// Makes effective provider/model context and output settings explicit without claiming an exact local tokenizer.
    private func tokenControls(provider: ProviderConfig) -> some View {
        let selectedModel = provider.models.first { $0.id == provider.selectedModelID }
        return GroupBox("Context & Generation Limits") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Reported context: " + limitLabel(selectedModel?.reportedContextWindow) +
                     " · Reported maximum output: " + limitLabel(selectedModel?.reportedMaxOutputTokens))
                    .font(.callout).accessibilityIdentifier("provider-reported-token-limits")
                Text("Discover Models reads limits when the provider supplies them; missing values remain Not reported.")
                    .font(.caption).foregroundStyle(.secondary)
                NamedSettingsTextField("Context window (tokens; blank = reported model limit)",
                    text: providerOptionalIntBinding(\.parameters.contextWindowTokens, key: "context-window"))
                    .accessibilityIdentifier("provider-context-window")
                Picker("Generation limit parameter", selection: providerOutputNameBinding()) {
                    Text("Provider default (omit)").tag(Optional<OutputLimitName>.none)
                    ForEach(OutputLimitName.allCases) { name in Text(name.rawValue).tag(Optional(name)) }
                }
                NamedSettingsTextField("Generation token limit (blank = provider default)",
                    text: providerOptionalIntBinding(\.parameters.outputLimitValue, key: "output-limit", outputLimit: true))
                    .accessibilityIdentifier("provider-generation-token-limit")
                HStack {
                    Button("Use Reported Context") {
                        numericDrafts.removeValue(forKey: "context-window")
                        providerBinding(\.parameters.contextWindowTokens, fallback: nil).wrappedValue = nil
                    }.disabled(selectedModel?.reportedContextWindow == nil)
                    Button("Use Reported Output Maximum") {
                        guard let limit = selectedModel?.reportedMaxOutputTokens else { return }
                        numericDrafts.removeValue(forKey: "output-limit")
                        shell.settingsStore.updateDraft { settings in
                            guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                            settings.providers[index].parameters.outputLimitName = settings.providers[index].parameters.outputLimitName ?? .maxTokens
                            settings.providers[index].parameters.outputLimitValue = limit
                        }
                        shell.refresh()
                    }.disabled(selectedModel?.reportedMaxOutputTokens == nil)
                }
                DisclosureGroup("About context and generation limits", isExpanded: $showsLimitHelp) {
                    Text("Context includes input and reserved output. The app estimates encoded UTF-8 bytes, keeps the latest request and instructions, and can omit older completed exchanges from requests. Reported limits cap overrides. Generation tokens can include thoughts. Model overrides and Extra JSON can change effective limits.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Displays only an actual reported capacity rather than supplying an invented model maximum.
    private func limitLabel(_ value: Int?) -> String { value.map { "\($0) tokens" } ?? "Not reported" }

    /// Updates the optional generation parameter name and keeps an omitted value/name pair coherent.
    private func providerOutputNameBinding() -> Binding<OutputLimitName?> {
        Binding(get: { shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.parameters.outputLimitName }, set: { name in
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                settings.providers[index].parameters.outputLimitName = name
                if name == nil { settings.providers[index].parameters.outputLimitValue = nil }
            }
            if name == nil { numericDrafts.removeValue(forKey: "output-limit") }
            shell.refresh()
        })
    }

    /// Preserves partially typed integer text while the validated settings draft represents invalid input as zero.
    private func providerOptionalIntBinding(_ path: WritableKeyPath<ProviderConfig, Int?>, key: String, outputLimit: Bool = false) -> Binding<String> {
        Binding(get: {
            numericDrafts[key] ?? shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?[keyPath: path].map { String($0) } ?? ""
        }, set: { text in
            numericDrafts[key] = text
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsed = value.isEmpty ? nil : Int(value) ?? 0
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                settings.providers[index][keyPath: path] = parsed
                if outputLimit { settings.providers[index].parameters.outputLimitName = parsed == nil ? nil : settings.providers[index].parameters.outputLimitName ?? .maxTokens }
            }
            shell.refresh()
        })
    }

    /// Keeps sampling fields optional and validates malformed or nonfinite text through the normal draft issues.
    private func providerOptionalDoubleBinding(_ path: WritableKeyPath<ProviderConfig, Double?>, key: String) -> Binding<String> {
        Binding(get: {
            numericDrafts[key] ?? shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?[keyPath: path].map { String($0) } ?? ""
        }, set: { text in
            numericDrafts[key] = text
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            providerBinding(path, fallback: nil).wrappedValue = value.isEmpty ? nil : Double(value) ?? .nan
        })
    }

    /// Edits bounded stop strings directly without sending a network request.
    private func stopSequenceBinding() -> Binding<String> {
        Binding(get: { shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.parameters.stop.joined(separator: "\n") ?? "" }, set: { value in
            providerBinding(\.parameters.stop, fallback: []).wrappedValue = value.isEmpty ? [] : value.components(separatedBy: "\n")
        })
    }

    /// Stores the complete default pair atomically in the existing settings schema.
    private func defaultModelButton(_ model: ModelEntry, provider: ProviderConfig) -> some View {
        let active = providerID == shell.settingsStore.draftSettings.resolvedDefaultChatProviderID &&
            model.id == (provider.selectedModelID ?? provider.models.first?.id)
        return Button {
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                settings.defaultChatProviderID = providerID
                settings.providers[index].selectedModelID = model.id
            }
            shell.refresh()
        } label: { Image(systemName: active ? "star.fill" : "star") }
        .disabled(active || model.id.isEmpty)
        .accessibilityLabel(active ? "Default model" : "Make default model")
        .reliableHelp(active ? "Default model" : "Make default model")
    }

    /// Binds any provider field to the in-memory SettingsStore draft.
    private func providerBinding<Value>(_ keyPath: WritableKeyPath<ProviderConfig, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?[keyPath: keyPath] ?? fallback },
            set: { value in
                shell.settingsStore.updateDraft { settings in
                    guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                    settings.providers[index][keyPath: keyPath] = value
                }
                shell.refresh()
            }
        )
    }

    /// Binds an integer timeout without turning partially typed text into a wrapped value.
    private func providerIntBinding(_ keyPath: WritableKeyPath<ProviderConfig, Int>) -> Binding<String> {
        Binding(
            get: { String(shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?[keyPath: keyPath] ?? 0) },
            set: { value in
                guard let parsed = Int(value) else { return }
                providerBinding(keyPath, fallback: parsed).wrappedValue = parsed
            }
        )
    }

    /// Renders one custom header with a default masked value and explicit sensitivity flag.
    private func headerEditor(_ header: CustomHeader) -> some View {
        HStack {
            NamedSettingsTextField("Header name", text: headerBinding(header.id, keyPath: \.name, fallback: ""))
            Group {
                if header.sensitive { NamedSettingsSecureField("Header value", text: headerBinding(header.id, keyPath: \.value, fallback: "")) }
                else { NamedSettingsTextField("Header value", text: headerBinding(header.id, keyPath: \.value, fallback: "")) }
            }
            Toggle("Sensitive", isOn: headerBinding(header.id, keyPath: \.sensitive, fallback: true)).labelsHidden()
            Button { removeHeader(header.id) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).reliableHelp("Remove header").accessibilityLabel("Remove header")
        }
    }

    /// Binds one custom-header value to its stable draft identity.
    private func headerBinding<Value>(_ id: UUID, keyPath: WritableKeyPath<CustomHeader, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.customHeaders.first(where: { $0.id == id })?[keyPath: keyPath] ?? fallback },
            set: { value in
                shell.settingsStore.updateDraft { settings in
                    guard let providerIndex = settings.providers.firstIndex(where: { $0.id == providerID }),
                          let headerIndex = settings.providers[providerIndex].customHeaders.firstIndex(where: { $0.id == id }) else { return }
                    settings.providers[providerIndex].customHeaders[headerIndex][keyPath: keyPath] = value
                }
                shell.refresh()
            }
        )
    }

    /// Removes one header row from its provider draft.
    private func removeHeader(_ id: UUID) {
        shell.settingsStore.updateDraft { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
            settings.providers[index].customHeaders.removeAll { $0.id == id }
        }
        shell.refresh()
    }

    /// Edits a listed model ID while keeping the selected model synchronized with the row.
    private func modelIDBinding(_ model: ModelEntry) -> Binding<String> {
        Binding(
            get: { shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.models.first(where: { $0.id == model.id })?.id ?? model.id },
            set: { value in
                shell.settingsStore.updateDraft { settings in
                    guard let providerIndex = settings.providers.firstIndex(where: { $0.id == providerID }),
                          let modelIndex = settings.providers[providerIndex].models.firstIndex(where: { $0.id == model.id }) else { return }
                    if value != model.id {
                        settings.providers[providerIndex].models[modelIndex].reportedThinking = nil
                        settings.providers[providerIndex].models[modelIndex].reportedTemperature = nil
                        settings.providers[providerIndex].models[modelIndex].reportedTopP = nil
                        settings.providers[providerIndex].models[modelIndex].supportedParameters = nil
                        if settings.providers[providerIndex].modelOverrides[value] == nil {
                            settings.providers[providerIndex].modelOverrides[value] = settings.providers[providerIndex].modelOverrides.removeValue(forKey: model.id)
                        }
                        settings.providers[providerIndex].models[modelIndex].reportedContextWindow = nil
                        settings.providers[providerIndex].models[modelIndex].reportedMaxOutputTokens = nil
                    }
                    settings.providers[providerIndex].models[modelIndex].id = value
                    settings.providers[providerIndex].models[modelIndex].name = value
                    if settings.providers[providerIndex].selectedModelID == model.id { settings.providers[providerIndex].selectedModelID = value.isEmpty ? nil : value }
                    editingModelID = value
                }
                shell.refresh()
            }
        )
    }

    /// Shows explicit model capabilities, reported capacities and independent model-level token overrides.
    private func modelEditor(_ model: ModelEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                NamedSettingsTextField("Model ID", text: modelIDBinding(model))
                Button { removeModel(model.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).reliableHelp("Remove model").accessibilityLabel("Remove model")
            }
            Text("Reported context: " + limitLabel(model.reportedContextWindow) +
                 " · Maximum output: " + limitLabel(model.reportedMaxOutputTokens))
                .font(.caption).foregroundStyle(.secondary)
            Text(modelMetadataSummary(model)).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("model-reported-metadata")
            if model.reportedTemperature != nil || model.reportedTopP != nil {
                Text("Reported defaults: temperature " + (model.reportedTemperature.map { String($0) } ?? "Not reported") +
                     " · Top P " + (model.reportedTopP.map { String($0) } ?? "Not reported"))
                    .font(.caption).foregroundStyle(.secondary)
                Button("Use Reported Sampling Defaults") { applyReportedDefaults(model) }
                    .reliableHelp("Replace this model's temperature and Top P overrides with the available reported defaults. Save Settings to apply.")
            }
            NamedSettingsTextField("Temperature (default 1)", text: modelTemperatureBinding(model))
                .accessibilityIdentifier("model-temperature-\(model.id)")
            NamedSettingsTextField("Top P (blank = inherit)", text: modelTopPBinding(model))
            DisclosureGroup("Model Parameters & Thinking") {
                ThinkingSettingsEditor(value: modelThinkingBinding(model), modelID: model.id, inherits: true,
                    reported: model.reportedThinking, inherited: shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.parameters.thinking)
            }
            DisclosureGroup("Model Token Overrides") {
                NamedSettingsTextField("Context window override (blank = inherit)", text: modelOptionalIntBinding(model, path: \.contextWindowTokens, key: "context"))
                NamedSettingsTextField("Generation token limit override (blank = inherit)", text: modelOptionalIntBinding(model, path: \.outputLimitValue, key: "output"))
                Picker("Generation limit parameter override", selection: modelOutputNameBinding(model)) {
                    Text("Inherit provider").tag(Optional<OutputLimitName>.none)
                    ForEach(OutputLimitName.allCases) { name in Text(name.rawValue).tag(Optional(name)) }
                }
            }
        }
    }

    /// Distinguishes API-reported capabilities and parameter names from user settings and unreported thinking levels.
    private func modelMetadataSummary(_ model: ModelEntry) -> String {
        let levels = model.reportedThinking?.levels.map(\.rawValue).joined(separator: ", ") ?? "Not reported"
        let names = model.supportedParameters.map { $0.isEmpty ? "Empty list reported" : $0.joined(separator: ", ") } ?? "Not reported"
        return "Reported thinking levels: " + levels + "\nSupported parameters: " + names +
            "\nChat: " + model.chat.rawValue + " · Vision: " + model.vision.rawValue + " · Image generation: " + model.imageGeneration.rawValue
    }

    /// Applies only explicitly reported sampling values after the user's click; other overrides stay intact.
    private func applyReportedDefaults(_ model: ModelEntry) {
        shell.settingsStore.updateDraft { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
            var override = settings.providers[index].modelOverrides[model.id] ?? .empty
            if let value = model.reportedTemperature { override.temperature = value }
            if let value = model.reportedTopP { override.topP = value }
            settings.providers[index].modelOverrides[model.id] = override
        }
        numericDrafts.removeValue(forKey: "model-" + model.id + "-temperature")
        numericDrafts.removeValue(forKey: "model-" + model.id + "-top-p")
        shell.refresh()
    }

    /// Keeps partial Top P edits visible and lets blank values inherit the provider preference.
    private func modelTopPBinding(_ model: ModelEntry) -> Binding<String> {
        let key = "model-" + model.id + "-top-p"
        return Binding(get: {
            numericDrafts[key] ?? shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.modelOverrides[model.id]?.topP.map { String($0) } ?? ""
        }, set: { text in
            numericDrafts[key] = text
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                var override = settings.providers[index].modelOverrides[model.id] ?? .empty
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                override.topP = value.isEmpty ? nil : Double(value) ?? .nan
                settings.providers[index].modelOverrides[model.id] = override
            }
            shell.refresh()
        })
    }

    /// Changes only the selected model's thinking declaration in the Settings draft.
    private func modelThinkingBinding(_ model: ModelEntry) -> Binding<ThinkingSettings?> {
        Binding(get: { shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.modelOverrides[model.id]?.thinking }, set: { thinking in
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                var override = settings.providers[index].modelOverrides[model.id] ?? .empty
                override.thinking = thinking
                settings.providers[index].modelOverrides[model.id] = override
            }
            shell.refresh()
        })
    }

    /// Keeps invalid model temperature text visible; blank resets to 1.
    private func modelTemperatureBinding(_ model: ModelEntry) -> Binding<String> {
        let key = "model-" + model.id + "-temperature"
        return Binding(get: {
            numericDrafts[key] ?? shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.modelOverrides[model.id]?.temperature.map(String.init(describing:)) ?? shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.parameters.temperature.map(String.init(describing:)) ?? "1"
        }, set: { text in
            numericDrafts[key] = text
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                var override = settings.providers[index].modelOverrides[model.id] ?? .empty
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                override.temperature = trimmed.isEmpty ? 1 : Double(trimmed) ?? .nan
                settings.providers[index].modelOverrides[model.id] = override
            }
            shell.refresh()
        })
    }

    /// Edits a model-specific limit while retaining unfinished text and every unrelated model override.
    private func modelOptionalIntBinding(_ model: ModelEntry, path: WritableKeyPath<ModelOverride, Int?>, key: String) -> Binding<String> {
        let cacheKey = "model-" + model.id + "-" + key
        return Binding(get: {
            numericDrafts[cacheKey] ?? shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.modelOverrides[model.id]?[keyPath: path].map { String($0) } ?? ""
        }, set: { text in
            numericDrafts[cacheKey] = text
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsed = value.isEmpty ? nil : Int(value) ?? 0
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                var override = settings.providers[index].modelOverrides[model.id] ?? .empty
                override[keyPath: path] = parsed
                if key == "output" {
                    override.outputLimitName = parsed == nil ? nil : override.outputLimitName ?? settings.providers[index].parameters.outputLimitName ?? .maxTokens
                }
                settings.providers[index].modelOverrides[model.id] = override
            }
            shell.refresh()
        })
    }

    /// Selects the model-specific output field, inheriting the provider when no override is chosen.
    private func modelOutputNameBinding(_ model: ModelEntry) -> Binding<OutputLimitName?> {
        Binding(get: { shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.modelOverrides[model.id]?.outputLimitName }, set: { name in
            shell.settingsStore.updateDraft { settings in
                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                var override = settings.providers[index].modelOverrides[model.id] ?? .empty
                override.outputLimitName = name
                settings.providers[index].modelOverrides[model.id] = override
            }
            shell.refresh()
        })
    }

    /// Adds a blank manual model row for an explicit user-supplied ID.
    private func addManualModel() {
        shell.settingsStore.updateDraft { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
            settings.providers[index].models.append(ModelEntry(id: "", chat: .supported, isManual: true))
        }
        editingModelID = ""
        shell.refresh()
    }

    /// Removes one model ID from the draft; normal validation catches stale selections before Save.
    private func removeModel(_ id: String) {
        shell.settingsStore.updateDraft { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
            settings.providers[index].models.removeAll { $0.id == id }
            if settings.providers[index].selectedModelID == id { settings.providers[index].selectedModelID = nil }
        }
        if editingModelID == id { editingModelID = nil }
        shell.refresh()
    }

    /// Edits the ordered simple native field paths accepted by the provider contract.
    private func thoughtPathBinding() -> Binding<String> {
        Binding(
            get: { shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.thoughtProfile.nativeFieldPaths.joined(separator: ", ") ?? "" },
            set: { value in
                shell.settingsStore.updateDraft { settings in
                    guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                    settings.providers[index].thoughtProfile.nativeFieldPaths = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                shell.refresh()
            }
        )
    }

    /// Binds the persisted mode string without exposing the internal thought enum to SwiftUI storage.
    private func thoughtModeBinding() -> Binding<String> {
        Binding(
            get: { shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.thoughtProfile.mode.rawValue ?? "auto" },
            set: { value in
                guard let mode = ThoughtMode(rawValue: value) else { return }
                shell.settingsStore.updateDraft { settings in
                    guard let index = settings.providers.firstIndex(where: { $0.id == providerID }) else { return }
                    settings.providers[index].thoughtProfile.mode = mode
                }
                shell.refresh()
            }
        )
    }

    /// Edits the first literal thought marker pair without changing remaining pairs.
    private func markerBinding(pairID: String, opening: Bool) -> Binding<String> {
        Binding(
            get: {
                let pair = shell.settingsStore.draftSettings.providers.first(where: { $0.id == providerID })?.thoughtProfile.markerPairs.first(where: { $0.id == pairID })
                return opening ? pair?.open ?? "" : pair?.close ?? ""
            },
            set: { value in
                shell.settingsStore.updateDraft { settings in
                    guard let providerIndex = settings.providers.firstIndex(where: { $0.id == providerID }),
                          let markerIndex = settings.providers[providerIndex].thoughtProfile.markerPairs.firstIndex(where: { $0.id == pairID }) else { return }
                    if opening { settings.providers[providerIndex].thoughtProfile.markerPairs[markerIndex].open = value }
                    else { settings.providers[providerIndex].thoughtProfile.markerPairs[markerIndex].close = value }
                }
                shell.refresh()
            }
        )
    }

    /// Shows the fetched catalog with independent membership controls; changes remain in the Settings draft.
    private var modelCatalog: some View {
        let selected = shell.settingsStore.draftSettings.providers.first { $0.id == providerID }?.models ?? []
        let all = catalog + selected.filter { entry in !catalog.contains { $0.id == entry.id } }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Choose Models").font(.title2)
            Text("Add models to your list or remove them. Save Settings to apply.").foregroundStyle(.secondary)
            TextField("Search models", text: $modelSearch).textFieldStyle(.roundedBorder)
            List(all.filter { modelSearch.isEmpty || $0.id.localizedCaseInsensitiveContains(modelSearch) || $0.name.localizedCaseInsensitiveContains(modelSearch) }) { model in
                let included = selected.contains { $0.id == model.id }
                HStack {
                    VStack(alignment: .leading) {
                        Text(model.name)
                        if model.name != model.id { Text(model.id).font(.caption).foregroundStyle(.secondary) }
                        Text("Context: " + limitLabel(model.reportedContextWindow) + " · Output: " + limitLabel(model.reportedMaxOutputTokens))
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Thinking levels: " + (model.reportedThinking?.levels.map(\.rawValue).joined(separator: ", ") ?? "Not reported"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        if included { removeModel(model.id) }
                        else {
                            shell.settingsStore.updateDraft { settings in
                                guard let index = settings.providers.firstIndex(where: { $0.id == providerID }),
                                      !settings.providers[index].models.contains(where: { $0.id == model.id }) else { return }
                                settings.providers[index].models.append(model)
                                if settings.providers[index].selectedModelID == nil { settings.providers[index].selectedModelID = model.id }
                            }
                            shell.refresh()
                        }
                    } label: { Label(included ? "Selected" : "Add", systemImage: included ? "checkmark.circle.fill" : "plus.circle") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel((included ? "Remove " : "Add ") + model.id)
                }
            }
            HStack { Text("\(selected.count) selected").foregroundStyle(.secondary); Spacer(); Button("Done") { showsCatalog = false } }
        }.padding(20).frame(width: 580, height: 520)
    }

    /// Fetches the bounded catalog only on request; opening it never selects every returned model.
    private func discoverModels() {
        isDiscovering = true
        statusMessage = "Discovering models…"
        Task {
            do {
                let result = try await shell.discoverProviderModels(providerID: providerID)
                catalog = result.models
                modelSearch = ""
                showsCatalog = true
                statusMessage = "Model list fetched. Choose which models to keep."
            } catch {
                statusMessage = error.localizedDescription
            }
            isDiscovering = false
            shell.refresh()
        }
    }


}

/// Keeps ongoing audio visible and stoppable while the settings editor is open.
@MainActor
private struct SettingsAudioActivity: View {
    @ObservedObject var controller: AudioController
    let onStop: (UUID) -> Void

    /// Reports the current background phase without changing provider snapshots or starting audio.
    var body: some View {
        if let chatID = controller.status.chatID, controller.isBusy(chatID: chatID) {
            HStack {
                Text(statusLabel).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-audio-status")
                if controller.canPauseSpeech(chatID: chatID) {
                    Button(controller.isSpeechPaused ? "Resume Speech" : "Pause Speech") { controller.toggleSpeechPause(chatID: chatID) }
                        .reliableHelp(controller.isSpeechPaused ? "Resume Speech" : "Pause Speech")
                        .accessibilityIdentifier("settings-pause-audio")
                }
                if controller.isVoiceModeActive(chatID: chatID) {
                    Button(controller.isVoiceMuted ? "Unmute Microphone" : "Mute Microphone") { controller.toggleVoiceMute(chatID: chatID) }
                        .reliableHelp(controller.isVoiceMuted ? "Unmute Microphone" : "Mute Microphone")
                        .accessibilityIdentifier("settings-mute-audio")
                }
                Button("Stop Audio") { onStop(chatID) }
                    .accessibilityIdentifier("settings-stop-audio")
            }
        }
    }

    /// Makes microphone activity explicit even though its owning chat is not currently displayed.
    private var statusLabel: String {
        if controller.isSpeechPaused { return controller.isVoiceMuted ? "Speech paused · Microphone muted" : "Speech paused" }
        if controller.isVoiceMuted { return "Microphone muted" }
        return switch controller.status {
        case .recordingDictation, .recordingVoiceMode: "Microphone active"
        case .mutedVoiceMode: "Microphone muted"
        case .requestingMicrophone: "Microphone permission"
        case .transcribing: "Transcribing"
        case .speaking: "Speaking"
        case .synthesizing: "Preparing speech"
        case .waitingForAssistant: "Waiting for reply text"
        case .idle, .failed: "Audio"
        }
    }
}
