// VectorRequests.swift — recognizes explicit vector-source creation requests before raster tool admission.
import Foundation

/// Keeps explicit vector/SVG creation on the text model while leaving ordinary vector discussions unchanged.
func isVectorSourceRequest(_ text: String) -> Bool {
    let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
    guard text.range(of: #"\b(svg|vector)\b"#, options: options) != nil else { return false }
    return text.lowercased().hasPrefix("/imagine") || text.range(of: #"\b(generate|make|create|draw|produce|render|write|design)\b"#, options: options) != nil
}
