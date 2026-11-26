// Selection.swift — deterministic provider/model selection helpers
// (SPEC §3.2, R-02/R-03). Pure functions over committed settings; the UI
// and ChatsStore share them so "New Chat" behavior is one definition.
import Foundation

/// Chooses the configured model, then the first listed model, without capability filtering.
func firstChatSelection(in settings: AppSettings) -> (providerID: UUID, modelID: String)? {
    let preferred = settings.resolvedDefaultChatProviderID
    let ordered = settings.providers.filter { $0.id == preferred } + settings.providers.filter { $0.id != preferred }
    for provider in ordered {
        if let selectedID = provider.selectedModelID,
           let selected = provider.models.first(where: { $0.id == selectedID }) {
            return (provider.id, selected.id)
        }
        if let model = provider.models.first { return (provider.id, model.id) }
    }
    return nil
}

/// Lists configured models in their original order; capabilities are decided by the receiving provider.
public func chatEligibleModels(in provider: ProviderConfig) -> [ModelEntry] {
    provider.models.map { effectiveModel($0, in: provider) }
}

/// True when the chat's current provider/model is still present and valid in
/// the committed settings; false means the chat shows a missing-provider
/// state (STATE-02) and Send is disabled until reselected.
public func chatSelectionValid(_ chat: Chat, in settings: AppSettings) -> Bool {
    guard let providerID = chat.providerID, let modelID = chat.modelID,
          let provider = settings.providers.first(where: { $0.id == providerID }),
          provider.models.contains(where: { $0.id == modelID }) else { return false }
    return true
}

/// Applies explicit per-model capability overrides consistently to pickers and serialization.
public func effectiveModel(_ model: ModelEntry, in provider: ProviderConfig) -> ModelEntry {
    var result = model
    if let capabilities = provider.modelOverrides[model.id]?.capabilities {
        result.chat = capabilities.chat ?? model.chat
        result.vision = capabilities.vision ?? model.vision
        result.imageGeneration = capabilities.imageGeneration ?? model.imageGeneration
    }
    return result
}
