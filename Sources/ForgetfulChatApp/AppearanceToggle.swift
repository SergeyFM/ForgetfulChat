// AppearanceToggle.swift — compact native switch for the independently saved theme preference.
import SwiftUI

/// Switches between explicit light and dark appearance using the effective system theme as the initial direction.
@MainActor
struct AppearanceToggle: View {
    @ObservedObject var shell: AppShellModel
    @Environment(\.colorScheme) private var effectiveScheme
    @State private var isSaving = false
    @State private var saveError: String?

    /// Saves the choice immediately; errors leave the last committed preference intact.
    var body: some View {
        let dark = shell.settingsStore.appearanceValues.colorScheme == "dark" ||
            (shell.settingsStore.appearanceValues.colorScheme == "system" && effectiveScheme == .dark)
        HStack(spacing: 4) {
            Image(systemName: "sun.max").accessibilityHidden(true)
            Toggle("Dark appearance", isOn: Binding(get: { dark }, set: { enabled in
                isSaving = true
                Task {
                    do { try await shell.settingsStore.persistColorScheme(enabled ? "dark" : "light") }
                    catch { saveError = error.localizedDescription }
                    isSaving = false
                    shell.refresh()
                }
            }))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("appearance-toggle")
            Image(systemName: "moon").accessibilityHidden(true)
        }
        .font(.caption)
        .reliableHelp("Light / Dark Appearance — saves immediately")
        .disabled(isSaving || shell.settingsStore.isSavingSettings || shell.settingsStore.recoveryProblem != nil)
        .alert("Appearance could not be saved", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }
}
