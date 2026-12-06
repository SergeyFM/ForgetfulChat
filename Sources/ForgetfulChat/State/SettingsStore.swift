// SettingsStore.swift — MainActor transaction boundary for editable settings.
// It separates committed/network-usable configuration from an ephemeral draft;
// only ConfigRepository may persist the settings-only schema.
import Foundation

/// Explicit choice required before deleting a provider used by an existing chat.
public enum ProviderDeletionChoice: Sendable, Equatable {
    /// Repoint affected chats to the supplied provider after the save succeeds.
    case replacedBy(UUID)
    /// Leave affected chats disconnected instead of silently rerouting them.
    case disconnected
}

/// Actionable SettingsStore commit failures that occur before or around repository save.
enum SettingsStoreError: Error, Sendable, Equatable, LocalizedError {
    case noDraft
    case deletionChoiceRequired(UUID)
    case invalidReplacement(deletedProviderID: UUID, replacementProviderID: UUID)
    case invalidDraft([String])
    case recoveryRepairRequired
    case commitInProgress

    /// Describes the required user correction without exposing settings contents.
    var errorDescription: String? {
        switch self {
        case .noDraft:
            "Begin a settings draft before saving."
        case .deletionChoiceRequired:
            "Choose a replacement provider or disconnect chats before deleting a provider in use."
        case .invalidReplacement:
            "The selected replacement provider is not present in the saved settings."
        case .invalidDraft(let issues):
            issues.joined(separator: "\n")
        case .recoveryRepairRequired:
            "Settings are in recovery mode; repair the settings file and reopen the app before saving."
        case .commitInProgress:
            "A settings save is already in progress."
        }
    }
}

/// MainActor owner of committed configuration, load/recovery status and an optional editable draft.
@MainActor
public final class SettingsStore {
    /// Last settings successfully loaded or committed; repository failures never replace it.
    public private(set) var committed: AppSettings = .initial
    /// Whether settings were absent, loaded, or left in recovery without modification.
    public private(set) var loadState: ConfigLoadState = .absent
    /// Recovery explanation; non-nil disables networking until external repair.
    public private(set) var recoveryProblem: ConfigProblem?
    /// In-memory editor copy; it is never persisted except through explicit commit.
    public private(set) var draft: AppSettings?

    /// A public, UI-safe copy of appearance settings without exposing the persisted schema internals.
    public struct AppearanceDraft: Sendable, Equatable {
        public var colorScheme: String
        public var uiSize: Double
        public var messageFont: String
        public var messageFontSize: Double
        public var codeFont: String
        public var codeFontSize: Double
        /// Whether thought bodies begin hidden instead of expanded.
        public var hideThoughtsByDefault: Bool

        /// Creates a value object suitable for preview and editing in the application target.
        public init(colorScheme: String, uiSize: Double, messageFont: String, messageFontSize: Double,
                    codeFont: String, codeFontSize: Double, hideThoughtsByDefault: Bool = false) {
            self.colorScheme = colorScheme
            self.uiSize = uiSize
            self.messageFont = messageFont
            self.messageFontSize = messageFontSize
            self.codeFont = codeFont
            self.codeFontSize = codeFontSize
            self.hideThoughtsByDefault = hideThoughtsByDefault
        }
    }

    private let repository: any ConfigRepository
    /// Optional distribution defaults apply only when no settings file exists; never overwrite saved settings.
    private let initialSettings: AppSettings
    /// Distribution opt-in supplies loopback defaults only when no settings file exists.
    private let includeLocalProviders: Bool
    /// Waiters are resumed only after the current atomic settings writer has finished or failed.
    private var writeWaiters: [CheckedContinuation<Void, Never>] = []
    private var isCommitting = false {
        didSet {
            if !isCommitting {
                let waiting = writeWaiters
                writeWaiters.removeAll()
                for continuation in waiting { continuation.resume() }
            }
        }
    }
    /// A single-preference save permits unrelated in-memory editor changes while it awaits disk.
    private var isPersistingPreference = false
    /// Only the most recent pending divider gesture needs to be saved after another writer finishes.
    private var latestLayoutRevision: UInt64 = 0
    private var draftRevision: UInt64 = 0

    /// Creates a store with initial defaults; loading remains an explicit, read-only action.
    public init(repository: any ConfigRepository, initialSettings: AppSettings? = nil,
                includeLocalProviders: Bool = false) {
        self.repository = repository
        self.initialSettings = initialSettings ?? .initial
        self.includeLocalProviders = includeLocalProviders
    }

    /// Settings available to networking; recovery mode blocks network use until repaired.
    /// Prevents overlapping preference actions while an atomic settings write is pending.
    public var isSavingSettings: Bool { isCommitting }

    public var networkingEnabled: Bool { recoveryProblem == nil }

    /// Settings available to requests; editing a draft cannot change network inputs.
    public var current: AppSettings { committed }

    /// Settings shown by the editor, retaining an existing draft when the view is reopened.
    public var draftSettings: AppSettings { draft ?? committed }

    /// True only when the editor contains a change that an explicit Save would persist.
    public var hasUnsavedChanges: Bool { draft.map { $0 != committed } ?? false }

    /// Current full-draft validation issues, shared by Save enablement and field-level UI.
    public var issues: [String] { ConfigValidator.validateSettings(draftSettings) }

    /// Core appearance value retained for implementation tests and validation.
    var appearancePreview: AppearanceConfig { draftSettings.appearance }

    /// Appearance preview visible to the app target; cancel restores the committed values.
    public var appearanceValues: AppearanceDraft {
        let value = draftSettings.appearance
        return AppearanceDraft(colorScheme: value.colorScheme.rawValue, uiSize: value.uiSize,
                               messageFont: value.messageFont, messageFontSize: value.messageFontSize,
                               codeFont: value.codeFont, codeFontSize: value.codeFontSize,
                               hideThoughtsByDefault: value.hideThoughtsByDefault)
    }

    /// Returns the image provider draft through a public access facade.
    public var imageProviderDraft: ImageProviderConfig? { draftSettings.imageProvider }

    /// Returns the committed image provider used by ordinary requests.
    public var imageProviderCurrent: ImageProviderConfig? { committed.imageProvider }

    /// Reads without writing, supplying distribution defaults only for absent settings.
    /// The load state preserves the repository result; recovery retains the broken file and blocks networking.
    public func loadFromRepository() {
        guard !isCommitting else { return }
        switch repository.load() {
        case .absent:
            committed = includeLocalProviders ? LocalProviderPresets.addingMissing(to: initialSettings) : initialSettings
            loadState = .absent
            recoveryProblem = nil
        case .loaded(let settings):
            committed = settings
            loadState = .loaded(settings)
            recoveryProblem = nil
        case .recovery(let problem):
            committed = .initial
            loadState = .recovery(problem)
            recoveryProblem = problem
        }
        draft = nil
        advanceDraftRevision()
    }

    /// Stages an empty-provider configuration with default preferences; only an explicit commit persists it.
    public func clearDraft() throws {
        try importDraft(SettingsTransfer.encode(.initial))
    }

    /// Stages a validated complete replacement; Cancel discards it and Save commits atomically.
    public func importDraft(_ data: Data) throws {
        guard !isCommitting else { throw SettingsStoreError.commitInProgress }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        let imported = try SettingsTransfer.decode(data)
        draft = imported
        advanceDraftRevision()
    }

    /// Begins an edit by copying committed settings into the isolated draft.
    public func beginDraft() {
        guard !isCommitting || isPersistingPreference else { return }
        guard draft == nil else { return }
        draft = committed
        advanceDraftRevision()
    }

    /// Applies an in-memory settings edit without touching committed state or disk.
    public func updateDraft(_ transform: (inout AppSettings) -> Void) {
        guard !isCommitting || isPersistingPreference, var updatedDraft = draft else { return }
        let previous = updatedDraft
        transform(&updatedDraft)
        // A deliberate provider removal clears its old default reference. A newly
        // supplied invalid identity is kept so validation can report it honestly.
        if let id = updatedDraft.defaultChatProviderID,
           previous.providers.contains(where: { $0.id == id }),
           !updatedDraft.providers.contains(where: { $0.id == id }) {
            updatedDraft.defaultChatProviderID = nil
        }
        if let id = updatedDraft.defaultImageProviderID,
           previous.allImageProviders.contains(where: { $0.id == id }),
           !updatedDraft.allImageProviders.contains(where: { $0.id == id }) {
            updatedDraft.defaultImageProviderID = nil
        }
        if let id = updatedDraft.defaultTTSProviderID,
           previous.audioProviders.contains(where: { $0.id == id }),
           !updatedDraft.audioProviders.contains(where: { $0.id == id }) {
            updatedDraft.defaultTTSProviderID = nil
        }
        if let id = updatedDraft.defaultSTTProviderID,
           previous.audioProviders.contains(where: { $0.id == id }),
           !updatedDraft.audioProviders.contains(where: { $0.id == id }) {
            updatedDraft.defaultSTTProviderID = nil
        }
        draft = updatedDraft
        advanceDraftRevision()
    }

    /// Replaces appearance values in the draft while retaining schema validation in the core.
    public func updateAppearance(_ appearance: AppearanceDraft) {
        guard let scheme = ColorSchemeChoice(rawValue: appearance.colorScheme) else { return }
        updateDraft {
            $0.appearance.colorScheme = scheme
            $0.appearance.uiSize = appearance.uiSize
            $0.appearance.messageFont = appearance.messageFont
            $0.appearance.messageFontSize = appearance.messageFontSize
            $0.appearance.codeFont = appearance.codeFont
            $0.appearance.codeFontSize = appearance.codeFontSize
            $0.appearance.hideThoughtsByDefault = appearance.hideThoughtsByDefault
        }
    }

    /// Returns one image profile from the editable draft by exact identity.
    public func imageProviderDraft(id: UUID) -> ImageProviderConfig? {
        draftSettings.imageProvider(id: id)
    }

    /// Updates a matching draft image profile or appends a new one without replacing another profile.
    /// A nil value retains the legacy operation of removing the primary profile only.
    public func updateImageProvider(_ provider: ImageProviderConfig?) {
        guard let provider else {
            if let primaryID = draftSettings.imageProvider?.id { removeImageProvider(id: primaryID) }
            return
        }
        updateDraft { settings in
            if settings.imageProvider?.id == provider.id { settings.imageProvider = provider }
            else if let index = settings.additionalImageProviders.firstIndex(where: { $0.id == provider.id }) {
                settings.additionalImageProviders[index] = provider
            } else if settings.imageProvider == nil { settings.imageProvider = provider }
            else { settings.additionalImageProviders.append(provider) }
        }
    }

    /// Adds an explicitly selected image profile to the draft, preserving existing identities.
    public func addImageProvider(_ provider: ImageProviderConfig) { updateImageProvider(provider) }

    /// Removes exactly one draft profile and promotes the next profile when the primary is removed.
    public func removeImageProvider(id: UUID) {
        updateDraft { settings in
            if settings.defaultImageProviderID == id { settings.defaultImageProviderID = nil }
            if settings.imageProvider?.id == id {
                settings.imageProvider = settings.additionalImageProviders.first
                if !settings.additionalImageProviders.isEmpty { settings.additionalImageProviders.removeFirst() }
            } else { settings.additionalImageProviders.removeAll { $0.id == id } }
        }
    }

    /// Creates a default image provider in the current draft when none exists.
    public func addImageProviderIfMissing() {
        updateDraft { settings in
            if settings.imageProvider == nil { settings.imageProvider = ImageProviderConfig() }
        }
    }

    /// Returns the complete audio-profile draft list for Settings controls.
    public var audioProvidersDraft: [AudioProviderConfig] { draftSettings.audioProviders }

    /// Returns one editable audio profile by its stable draft identity.
    public func audioProviderDraft(id: UUID) -> AudioProviderConfig? {
        draftSettings.audioProvider(id: id)
    }

    /// Adds one new audio profile without changing either committed state or audio defaults.
    public func addAudioProvider(_ provider: AudioProviderConfig) {
        guard !draftSettings.audioProviders.contains(where: { $0.id == provider.id }) else { return }
        updateDraft { $0.audioProviders.append(provider) }
    }

    /// Replaces a matching audio profile or adds it as a new profile in the draft.
    public func updateAudioProvider(_ provider: AudioProviderConfig) {
        updateDraft { settings in
            if let index = settings.audioProviders.firstIndex(where: { $0.id == provider.id }) {
                settings.audioProviders[index] = provider
            } else {
                settings.audioProviders.append(provider)
            }
        }
    }

    /// Removes one audio profile and clears defaults that explicitly referenced it.
    public func removeAudioProvider(id: UUID) {
        updateDraft { settings in
            settings.audioProviders.removeAll { $0.id == id }
            if settings.defaultTTSProviderID == id { settings.defaultTTSProviderID = nil }
            if settings.defaultSTTProviderID == id { settings.defaultSTTProviderID = nil }
        }
    }

    /// Copies a draft audio profile with a fresh identity and a bounded copy label.
    @discardableResult
    public func copyAudioProvider(id: UUID) -> AudioProviderConfig? {
        guard draft != nil, var copy = draftSettings.audioProvider(id: id) else { return nil }
        let existingNames = draftSettings.audioProviders.filter { $0.kind == copy.kind }.map(\.name)
        copy.name = Self.audioProviderCopyName(copy.name, existing: existingNames)
        copy.id = UUID()
        addAudioProvider(copy)
        return copy
    }

    /// Sets the draft's preferred TTS profile identity; validation checks that it names a TTS profile.
    public func setDefaultTTSProvider(id: UUID?) {
        updateDraft { $0.defaultTTSProviderID = id }
    }

    /// Sets the draft's preferred STT profile identity; validation checks that it names an STT profile.
    public func setDefaultSTTProvider(id: UUID?) {
        updateDraft { $0.defaultSTTProviderID = id }
    }

    /// Discards the draft and restores the committed appearance preview.
    public func cancelDraft() {
        guard !isCommitting || isPersistingPreference else { return }
        draft = nil
        advanceDraftRevision()
    }

    /// Stages divider edits while Settings is open; otherwise persists the main-window layout preference.
    /// Atomic saves serialize with Save; newer waiting gestures supersede older waiting heights.
    public func persistComposerHeight(_ height: Double) async throws {
        guard height.isFinite, (54...600).contains(height) else {
            throw SettingsStoreError.invalidDraft(["Input height must be between 54 and 600 points."])
        }
        let (revision, overflow) = latestLayoutRevision.addingReportingOverflow(1)
        precondition(!overflow, "Composer layout revision exhausted")
        latestLayoutRevision = revision
        while isCommitting {
            await withCheckedContinuation { writeWaiters.append($0) }
        }
        guard revision == latestLayoutRevision else { return }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        if draft != nil {
            updateDraft { $0.composerHeight = height }
            return
        }
        guard committed.composerHeight != height else { return }
        var saving = committed
        saving.composerHeight = height
        let validation = ConfigValidator.validateSettings(saving)
        guard validation.isEmpty else { throw SettingsStoreError.invalidDraft(validation) }
        isPersistingPreference = true
        isCommitting = true
        defer {
            isPersistingPreference = false
            isCommitting = false
        }
        try await repository.save(saving)
        committed = saving
        loadState = .loaded(saving)
        if var editing = draft {
            editing.composerHeight = height
            draft = editing
            advanceDraftRevision()
        }
    }

    /// Saves only the explicit header theme choice, preserving unrelated draft edits and rolling back on failure.
    public func persistColorScheme(_ value: String) async throws {
        guard let scheme = ColorSchemeChoice(rawValue: value) else {
            throw SettingsStoreError.invalidDraft(["Choose light, dark or system appearance."])
        }
        guard !isCommitting else { throw SettingsStoreError.commitInProgress }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        var saving = committed
        saving.appearance.colorScheme = scheme
        isCommitting = true
        isPersistingPreference = true
        defer { isPersistingPreference = false; isCommitting = false }
        try await repository.save(saving)
        committed = saving
        loadState = .loaded(saving)
        if var editing = draft {
            editing.appearance.colorScheme = scheme
            draft = editing
            advanceDraftRevision()
        }
    }

    /// Atomically saves the global speech preference without committing an unrelated Settings draft.
    public func persistSpeakThoughts(_ enabled: Bool) async throws {
        guard !isCommitting, draft == nil else { throw SettingsStoreError.commitInProgress }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        var saving = committed
        saving.speakThoughts = enabled
        isCommitting = true
        isPersistingPreference = true
        defer { isCommitting = false; isPersistingPreference = false }
        try await repository.save(saving)
        committed = saving
        loadState = .loaded(saving)
        if var editing = draft {
            editing.speakThoughts = enabled
            draft = editing
            advanceDraftRevision()
        }
    }

    /// Persists a chat picker's explicit default without committing a Settings draft or changing active request snapshots.
    public func persistThinkingLevel(_ level: ThinkingLevel?, providerID: UUID, modelID: String) async throws {
        guard !isCommitting, draft == nil else { throw SettingsStoreError.commitInProgress }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        var saving = committed
        guard let index = saving.providers.firstIndex(where: { $0.id == providerID }),
              saving.providers[index].models.contains(where: { $0.id == modelID }) else {
            throw SettingsStoreError.invalidDraft(["Choose a configured provider and model."])
        }
        let previousThinking = saving.providers[index].modelOverrides[modelID]?.thinking
        var thinking = saving.providers[index].thinkingSettings(modelID: modelID)
        guard thinking.format != .unsupported, (level.map { thinking.levels.contains($0) } ?? true) else {
            throw SettingsStoreError.invalidDraft(["Choose a supported thinking level."])
        }
        thinking.level = level
        var override = saving.providers[index].modelOverrides[modelID] ?? .empty
        override.thinking = thinking
        saving.providers[index].modelOverrides[modelID] = override
        let issues = ConfigValidator.validateSettings(saving)
        guard issues.isEmpty else { throw SettingsStoreError.invalidDraft(issues) }
        isPersistingPreference = true
        isCommitting = true
        defer { isPersistingPreference = false; isCommitting = false }
        try await repository.save(saving)
        committed = saving
        loadState = .loaded(saving)
        // A Settings window opened during the write sees the same saved default without losing its other edits.
        if var editing = draft,
           let draftIndex = editing.providers.firstIndex(where: { $0.id == providerID }),
           editing.providers[draftIndex].modelOverrides[modelID]?.thinking == previousThinking {
            var draftOverride = editing.providers[draftIndex].modelOverrides[modelID] ?? .empty
            draftOverride.thinking = thinking
            editing.providers[draftIndex].modelOverrides[modelID] = draftOverride
            draft = editing
            advanceDraftRevision()
        }
    }

    /// Saves an explicitly submitted chat image control as that profile's default without touching active request snapshots.
    public func persistImageGenerationValue(_ value: Double, guidance: Bool, providerID: UUID) async throws {
        guard !isCommitting, draft == nil else { throw SettingsStoreError.commitInProgress }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        var saving = committed
        guard var provider = saving.imageProvider(id: providerID) else {
            throw SettingsStoreError.invalidDraft(["Choose a configured image provider."])
        }
        let previous = provider
        try provider.setGenerationValue(value, guidance: guidance)
        if saving.imageProvider?.id == providerID { saving.imageProvider = provider }
        else if let index = saving.additionalImageProviders.firstIndex(where: { $0.id == providerID }) {
            saving.additionalImageProviders[index] = provider
        }
        let issues = ConfigValidator.validateSettings(saving)
        guard issues.isEmpty else { throw SettingsStoreError.invalidDraft(issues) }
        isPersistingPreference = true
        isCommitting = true
        defer { isPersistingPreference = false; isCommitting = false }
        try await repository.save(saving)
        committed = saving
        loadState = .loaded(saving)
        if draft?.imageProvider(id: providerID) == previous {
            updateImageProvider(provider)
        }
    }

    /// Validates deletion decisions and the whole draft, then saves atomically and adopts it on success.
    /// A failure leaves the previous committed settings and the editable draft untouched.
    public func commit(
        chatSelections: [(providerID: UUID, modelID: String)],
        deletionChoices: [UUID: ProviderDeletionChoice]
    ) async throws -> (saved: AppSettings, deletedProviderIDs: [UUID]) {
        guard !isCommitting else { throw SettingsStoreError.commitInProgress }
        guard recoveryProblem == nil else { throw SettingsStoreError.recoveryRepairRequired }
        guard let savingDraft = draft else { throw SettingsStoreError.noDraft }
        let deleted = committed.providers.map(\.id).filter { deletedID in
            !savingDraft.providers.contains(where: { $0.id == deletedID })
        }
        let referencedIDs = Set(chatSelections.map(\.providerID))
        for deletedID in deleted where referencedIDs.contains(deletedID) {
            guard let choice = deletionChoices[deletedID] else {
                throw SettingsStoreError.deletionChoiceRequired(deletedID)
            }
            if case .replacedBy(let replacementID) = choice,
               !savingDraft.providers.contains(where: { $0.id == replacementID }) {
                throw SettingsStoreError.invalidReplacement(
                    deletedProviderID: deletedID,
                    replacementProviderID: replacementID
                )
            }
        }
        let validationIssues = ConfigValidator.validateSettings(savingDraft)
        guard validationIssues.isEmpty else { throw SettingsStoreError.invalidDraft(validationIssues) }

        isCommitting = true
        let savedRevision = draftRevision
        defer { isCommitting = false }
        try await repository.save(savingDraft)
        committed = savingDraft
        loadState = .loaded(savingDraft)
        recoveryProblem = nil
        if draftRevision == savedRevision { draft = nil }
        return (savingDraft, deleted)
    }

    /// Advances the local edit epoch without wrapping into an earlier save generation.
    private func advanceDraftRevision() {
        let (next, overflow) = draftRevision.addingReportingOverflow(1)
        precondition(!overflow, "Settings draft revision exhausted")
        draftRevision = next
    }

    /// Finds the first unused numbered copy suffix while keeping generated names within the Settings limit.
    private static func audioProviderCopyName(_ name: String, existing: [String]) -> String {
        let usedNames = Set(existing)
        var suffixNumber = 1
        while true {
            let suffix = "_copy\(suffixNumber)"
            let prefix = String(name.prefix(max(0, Limits.nameMax - suffix.count)))
            let candidate = prefix + suffix
            if !usedNames.contains(candidate) { return candidate }
            let (next, overflow) = suffixNumber.addingReportingOverflow(1)
            precondition(!overflow, "Audio provider copy suffix space exhausted")
            suffixNumber = next
        }
    }
}
