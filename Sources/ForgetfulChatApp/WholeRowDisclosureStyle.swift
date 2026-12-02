// WholeRowDisclosureStyle.swift — full-width, keyboard-accessible Settings disclosure headers.
import SwiftUI

/// Expands or collapses settings when either the chevron, text or empty header space is clicked.
struct WholeRowDisclosureStyle: DisclosureGroupStyle {
    /// Keeps the complete label inside the toggle button and its rectangular hit target.
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { configuration.isExpanded.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right").accessibilityHidden(true)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded { configuration.content.padding(.leading, 14) }
        }
    }
}
