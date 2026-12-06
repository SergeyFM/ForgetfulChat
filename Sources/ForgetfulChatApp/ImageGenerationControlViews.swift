// ImageGenerationControlViews.swift — explicit image support/default editors and compact chat submit controls.
// These views never discover providers or generate images; only settings defaults are edited.
import Foundation
import ForgetfulChat
import SwiftUI

/// Edits declared image parameter keys and their single-source raw JSON values inside the Settings draft.
struct ImageGenerationSettingsEditor: View {
    @Binding var provider: ImageProviderConfig
    @State private var error: String?

    /// Shows support selectors even for unsupported APIs so verified extensions can be configured explicitly.
    var body: some View {
        GroupBox("Generation controls") {
            VStack(alignment: .leading) {
                keyPicker(guidance: true)
                if provider.resolvedGenerationControls.guidanceKey != nil { valueField(guidance: true) }
                keyPicker(guidance: false)
                if provider.resolvedGenerationControls.stepsKey != nil { valueField(guidance: false) }
                Text("Enable only parameters supported by this exact model and API. Newly enabled controls start with editable preferences (guidance 1; steps 25), not discovered model defaults. Values also appear in Additional JSON parameters. Chat edits save these defaults for future requests.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
    }

    /// Selects the exact wire key or explicitly hides that control, preserving unrelated raw parameters.
    private func keyPicker(guidance: Bool) -> some View {
        let keys = provider.apiFormat == .stableDiffusion
            ? (guidance ? ["cfg_scale"] : ["steps"])
            : (provider.apiFormat == .mflux ? (guidance ? ["guidance"] : ["steps"])
                : (guidance ? ["cfg_scale", "guidance_scale", "guidance"] : ["steps", "num_inference_steps"]))
        return Picker(guidance ? "Guidance parameter" : "Sampling steps parameter", selection: Binding<String?>(
            get: { guidance ? provider.resolvedGenerationControls.guidanceKey : provider.resolvedGenerationControls.stepsKey },
            set: { key in
                do { var updated = provider; try updated.setGenerationKey(key, guidance: guidance); provider = updated; error = nil }
                catch { self.error = "Fix Additional JSON parameters before changing control support." }
            }
        )) {
            Text("Not supported / hidden").tag(Optional<String>.none)
            ForEach(keys, id: \.self) { Text($0).tag(Optional($0)) }
        }
    }

    /// Keeps invalid numeric strings visible and lets the Settings validator block an invalid save.
    private func valueField(guidance: Bool) -> some View {
        TextField(guidance ? "Guidance (0–30)" : "Sampling steps (1–\(provider.maximumSamplingSteps))", text: Binding(
            get: { provider.generationText(guidance: guidance) },
            set: { raw in
                do { var updated = provider; try updated.setGenerationText(raw, guidance: guidance); provider = updated; error = nil }
                catch { self.error = "Fix Additional JSON parameters before editing this value." }
            }
        ))
        .accessibilityIdentifier(guidance ? "settings-image-guidance" : "settings-image-steps")
    }
}

/// Shows only declared controls with valid effective values beside the selected image profile.
struct ChatImageGenerationControls: View {
    let provider: ImageProviderConfig
    let onSubmit: (Double, Bool) async throws -> Void
    @State private var guidance = ""
    @State private var steps = ""
    @State private var error: String?
    @State private var saving = false

    /// Enter explicitly saves a numeric default; invalid text remains visible without changing persisted settings.
    var body: some View {
        HStack(spacing: 8) {
            if provider.guidanceValue != nil { field("Guidance", text: $guidance, guidance: true) }
            if provider.samplingStepsValue != nil { field("Steps", text: $steps, guidance: false) }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .disabled(saving)
        .onAppear {
            guidance = provider.guidanceValue.map { String($0) } ?? ""
            steps = provider.samplingStepsValue.map(String.init) ?? ""
        }
    }

    /// Captures the selected profile and validates the value before handing the explicit save to the settings store.
    private func field(_ label: String, text: Binding<String>, guidance: Bool) -> some View {
        HStack(spacing: 4) {
            Text(label)
            TextField(label, text: text)
                .frame(width: 56)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    guard let value = Double(text.wrappedValue), value.isFinite,
                          guidance ? (0...30).contains(value) : ((1...Double(provider.maximumSamplingSteps)).contains(value) && value.rounded() == value) else {
                        error = guidance ? "Guidance: 0–30" : "Steps: 1–\(provider.maximumSamplingSteps)"; return
                    }
                    saving = true
                    Task { @MainActor in
                        defer { saving = false }
                        do { try await onSubmit(value, guidance); error = nil }
                        catch { self.error = "Could not save image setting: " + error.localizedDescription }
                    }
                }
                .reliableHelp("Press Return to save this image profile's default for future requests.")
                .accessibilityIdentifier(guidance ? "chat-image-guidance" : "chat-image-steps")
        }
    }
}
