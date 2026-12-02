// ThinkingSettingsView.swift — API-sourced or manually editable native thinking levels, without a guessed catalog.
import ForgetfulChat
import SwiftUI

/// Edits only the actual list, its wire format and default; missing API metadata is made explicit.
struct ThinkingSettingsEditor: View {
    @Binding var value: ThinkingSettings?
    let modelID: String
    var inherits = false
    var reported: ThinkingSettings? = nil
    var inherited: ThinkingSettings? = nil

    /// Prefers a manual declaration, then API metadata, then an explicit inherited provider declaration.
    private var current: ThinkingSettings {
        if let value, value.format != .automatic { return value }
        if let inherited, inherited.format != .automatic { return inherited }
        return reported ?? ThinkingSettings(format: .unsupported)
    }

    /// Shows provenance and a compact native-name list with add/remove controls instead of unsupported checkboxes.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(value != nil && value?.format != .automatic ? "Source: manual settings" : inherited != nil && inherited?.format != .automatic ? "Source: provider settings" : reported != nil ? "Source: last model API discovery" : "The model API has not reported thinking levels. Add them manually or use Discover Models.")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("thinking-source-\(modelID)")
            Picker("Thinking API format", selection: Binding(
                get: { current.format },
                set: { format in edit { $0.format = format; if format == .unsupported { $0.levels = []; $0.level = nil; $0.defaultLevel = nil } } }
            )) {
                ForEach(ThinkingFormat.allCases.filter { $0 != .automatic }, id: \.self) { format in Text(format.label).tag(format) }
            }
            .accessibilityIdentifier("thinking-support-picker")
            ForEach(Array(current.levels.enumerated()), id: \.offset) { index, level in
                HStack {
                    TextField("Supported level", text: Binding(get: { current.levels.indices.contains(index) ? current.levels[index].rawValue : "" }, set: { name in
                        edit { settings in
                            guard settings.levels.indices.contains(index) else { return }
                            let old = settings.levels[index]
                            let replacement = ThinkingLevel(rawValue: name)
                            settings.levels[index] = replacement
                            if settings.level == old { settings.level = replacement }
                            if settings.defaultLevel == old { settings.defaultLevel = replacement }
                        }
                    }))
                    .accessibilityLabel("Supported thinking level \(index + 1)")
                    Button {
                        edit { settings in
                            settings.levels.removeAll { $0 == level }
                            if settings.level == level { settings.level = nil }
                            if settings.defaultLevel == level { settings.defaultLevel = nil }
                            if settings.levels.isEmpty { settings.format = .unsupported }
                        }
                    } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).reliableHelp("Remove thinking level").accessibilityLabel("Remove thinking level")
                }
            }
            HStack {
                Button("Add Level") { edit { if $0.format == .unsupported { $0.format = .reasoningEffort }; $0.levels.append(ThinkingLevel(rawValue: "")) } }
                    .disabled(current.levels.count >= 32)
                    .accessibilityIdentifier("thinking-add-level")
                Button("Use API / Inherit") { value = nil }
                    .disabled(value == nil)
            }
            if !current.levels.isEmpty, current.validationIssues.isEmpty {
                Picker("Default thinking level", selection: Binding(
                    get: { current.effectiveLevel },
                    set: { level in edit { $0.level = level } }
                )) {
                    ForEach(current.levels, id: \.self) { level in Text(level.label).tag(Optional(level)) }
                }.accessibilityIdentifier("thinking-default-picker")
            }
            Text("Enter only levels supported by this model/server, including off if supported. Names are sent unchanged; off uses the selected API's disable format. Save applies edits; Cancel discards them.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Converts API/inherited data into an isolated manual draft before a deliberate edit.
    private func edit(_ change: (inout ThinkingSettings) -> Void) {
        var settings = current
        change(&settings)
        value = settings
    }
}
