// ChatStatusBar.swift — one-line per-chat status with hover explanations and actual process-memory sampling.
import Darwin
import ForgetfulChat
import SwiftUI

/// Samples the process physical memory footprint without confusing it with the application's session payload budget.
enum ProcessMemorySample {
    /// Returns macOS physical-footprint bytes, or nil when the kernel query is unavailable.
    static func bytes() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }
}

/// Keeps status in a single horizontal line, omits unavailable statistics and updates elapsed display independently of streaming callbacks.
@MainActor
struct ChatStatusBar: View {
    let statistics: RequestStatistics?
    let queued: Int
    var tokenCharactersPerToken: Double = 30.0 / 7.0
    @State private var memoryBytes: UInt64?
    @State private var hoveredHelp: String?

    /// Displays icon/value items with parameter names and measurement details exclusively in hover help.
    var body: some View {
        TimelineView(.periodic(from: .now, by: statistics?.finishedUptime == nil && statistics != nil ? 0.05 : 1)) { _ in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    if let statistics {
                        item(statistics.state == "Completed" ? "checkmark.circle" : "circle.dotted", statistics.state,
                             help: "Request state")
                        item("stopwatch", String(format: "%.6f s", statistics.elapsed()),
                             help: "Time since Send")
                        if let used = statistics.contextEstimate, let window = statistics.contextWindow {
                            item("chart.bar", "≈ \(used.formatted()) / \(window.formatted())",
                                 help: "Estimated context usage")
                        }
                        if let speed = statistics.estimatedTokensPerSecond(averageCharactersPerToken: tokenCharactersPerToken) {
                            item(statistics.finishedUptime == nil ? "waveform.path" : "chart.bar", String(format: statistics.finishedUptime == nil ? "≈ %.1f tok/s" : "avg ≈ %.1f tok/s", speed),
                                 help: statistics.finishedUptime == nil
                                    ? "Estimated output tokens per second for this response"
                                    : "Average estimated output tokens per second for this response")
                        }
                        if let limit = statistics.outputLimit {
                            item("flag", limit.formatted(), help: "Output token limit")
                        }
                    }
                    if statistics == nil {
                        item("circle", queued > 0 ? "Queued" : "Ready", help: "Request state")
                    }
                    if queued > 0 { item("list.bullet", "\(queued) waiting", help: "Queued requests") }
                    if let memoryBytes {
                        item("memorychip", String(format: "%.0f MiB", Double(memoryBytes) / 1048576),
                             help: "App RAM usage")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        // Keep hover state outside TimelineView so timer/value refreshes cannot restart or dismiss the help bubble.
        .overlay(alignment: .bottomLeading) {
            if let hoveredHelp {
                Text(hoveredHelp)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .padding(10)
                    .frame(maxWidth: 420, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
                    .shadow(radius: 3)
                    .padding(.bottom, 24)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("chat-status-help")
            }
        }
        .accessibilityIdentifier("chat-status-bar")
        .task {
            while !Task.isCancelled {
                memoryBytes = ProcessMemorySample.bytes()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Shows immediate hover help for one stable indicator, independently of its changing value.
    private func item(_ icon: String, _ value: String, help: String) -> some View {
        Label(value, systemImage: icon)
            .lineLimit(1)
            .contentShape(Rectangle())
            .overlay(StatusHoverTracking { inside in hoveredHelp = inside ? help : nil })
            .accessibilityLabel(help + " " + value)
    }
}

/// Installs native tracking over the full indicator bounds, independent of SwiftUI text merging and window-key state.
private struct StatusHoverTracking: NSViewRepresentable {
    let onHover: (Bool) -> Void

    /// Creates a transparent event surface over a noninteractive statistic.
    func makeNSView(context: Context) -> StatusHoverView { StatusHoverView(onHover: onHover) }

    /// Refreshes the callback without replacing tracking areas on timer/value changes.
    func updateNSView(_ view: StatusHoverView, context: Context) { view.onHover = onHover }
}

/// Owns a single automatically resized tracking area and forwards pointer entry/exit without taking keyboard focus.
final class StatusHoverView: NSView {
    var onHover: (Bool) -> Void
    private var area: NSTrackingArea?

    /// Starts with no drawing and no persistent pointer state.
    init(onHover: @escaping (Bool) -> Void) {
        self.onHover = onHover
        super.init(frame: .zero)
    }

    /// This programmatic overlay is never loaded from an archive.
    required init?(coder: NSCoder) { nil }

    /// Uses activeAlways so help remains available even before the window becomes key.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard area == nil else { return }
        let tracking = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tracking)
        area = tracking
    }

    /// Shows help on entry into the statistic's bounds.
    override func mouseEntered(with event: NSEvent) { onHover(true) }
    /// Keeps help available for pointer movement delivered without a separate entry event.
    override func mouseMoved(with event: NSEvent) { onHover(true) }
    /// Hides help when leaving the statistic.
    override func mouseExited(with event: NSEvent) { onHover(false) }
    /// Clicking a noninteractive statistic also reveals its explanation without changing input focus.
    override func mouseDown(with event: NSEvent) { onHover(true) }
}
