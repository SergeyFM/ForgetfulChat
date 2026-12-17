// SelectedTextView.swift — RAM-only native text selection, editing and deliberately limited context menus.
import AppKit
import SwiftUI

/// Uses the same persisted font choice in SwiftUI labels and native selectable text.
func appearanceFont(_ family: String, size: Double) -> Font {
    Font(nativeAppearanceFont(family, size: size))
}

/// Maps persisted appearance font choices to the matching native selectable-text font.
func nativeAppearanceFont(_ family: String, size: Double) -> NSFont {
    if family.lowercased() == "system" { return .systemFont(ofSize: size) }
    if ["monospaced", "system monospaced"].contains(family.lowercased()) {
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }
    return NSFont(name: family, size: size) ?? .systemFont(ofSize: size)
}

/// Renders only inline Markdown into native attributed text without importing HTML, images or remote resources.
func selectedMarkdownText(_ source: String, font: NSFont, color: NSColor = .labelColor) -> NSAttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    let parsed = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
    let result = NSMutableAttributedString(string: "")
    for run in parsed.runs {
        var runFont = font
        if run.inlinePresentationIntent?.contains(.code) == true {
            runFont = .monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
        }
        if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask)
        }
        if run.inlinePresentationIntent?.contains(.emphasized) == true {
            runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask)
        }
        result.append(NSAttributedString(string: String(parsed[run.range].characters),
                                         attributes: [.font: runFont, .foregroundColor: color]))
    }
    return result
}

/// Routes explicit text actions to the owning chat without retaining content outside the visible view.
struct SelectedTextActions {
    let copy: (String) -> Void
    let save: (String) -> Void
    let generateImage: (String) -> Void
    /// Removes the owning transcript message; composers never supply this callback.
    var onDelete: (() -> Void)? = nil
    /// Saves the exact code block with its language-derived extension.
    var saveCode: ((String, String?) -> Void)? = nil
    /// Speaks an exact selected substring, or a standalone text target when no context callback is supplied.
    var speak: ((String) -> Void)? = nil
    /// Speaks the complete owning answer with the app's whole-answer speech policy.
    var speakContext: (() -> Void)? = nil
    /// Keeps whole-message actions while explicit Speak targets the clicked thought region.
    func targetingThoughtSpeech(_ thought: String) -> SelectedTextActions {
        var actions = self
        actions.speakContext = { speak?(thought) }
        return actions
    }

    /// Supplies the complete owning message for a context click made without a text selection.
    var contextText: String? = nil
}

/// Defines the only context actions offered for transcript or composer text.
enum SelectedTextAction: Int, CaseIterable {
    case copy, delete, cut, paste, speak, share, save, generateImage, search

    /// Returns the exact user-facing action title.
    var title: String {
        switch self {
        case .copy: "Copy"
        case .delete: "Delete"
        case .cut: "Cut"
        case .paste: "Paste"
        case .speak: "Speak"
        case .share: "Share"
        case .save: "Save as Text File"
        case .generateImage: "Generate Image"
        case .search: "Search with Google"
        }
    }

    /// Restricts read-only text to actions that cannot modify its contents.
    static func available(editable: Bool, allowsDelete: Bool = false, allowsSpeak: Bool = false) -> [Self] {
        allCases.filter { action in
            if action == .delete { return !editable && allowsDelete }
            if action == .speak { return !editable && allowsSpeak }
            return editable || (action != .cut && action != .paste)
        }
    }
}

/// Converts a UTF-16 selection into an exact safe Swift substring, rejecting invalid ranges.
func selectedText(in string: String, range: NSRange) -> String? {
    let native = string as NSString
    guard range.location >= 0, range.length > 0,
          range.location <= native.length, range.length <= native.length - range.location,
          native.rangeOfComposedCharacterSequences(for: range) == range,
          let swiftRange = Range(range, in: string) else { return nil }
    let result = String(string[swiftRange])
    guard !result.isEmpty, result.utf16.count == range.length else { return nil }
    return result
}

/// Builds an explicit Google handoff with a percent-encoded query and no provider credentials.
func selectedTextSearchURL(_ text: String) -> URL? {
    guard !text.isEmpty else { return nil }
    var components = URLComponents(string: "https://www.google.com/search")
    components?.queryItems = [URLQueryItem(name: "q", value: text)]
    return components?.url
}

/// Holds one output view weakly so selection monitoring never retains transcript content.
@MainActor
private final class WeakActionTextViewReference {
    weak var value: ActionTextView?
}

/// Observes local mouse-down events so selections clear even when the click lands on another transcript control.
@MainActor
private enum OutputSelectionTracker {
    private static var views: [WeakActionTextViewReference] = []
    private static var eventMonitor: Any?

    /// Registers a weak output view before interaction so AppKit tracking-loop timing cannot lose a selection owner.
    static func update(for view: ActionTextView) {
        guard !view.isEditable else { return }
        views.removeAll { $0.value == nil }
        if !views.contains(where: { $0.value === view }) {
            let reference = WeakActionTextViewReference()
            reference.value = view
            views.append(reference)
        }
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            views.removeAll { $0.value == nil }
            for reference in views {
                guard let selectedView = reference.value, selectedView.selectedRange().length > 0 else { continue }
                let point: NSPoint
                if selectedView.window?.windowNumber == event.windowNumber {
                    point = selectedView.convert(event.locationInWindow, from: nil)
                } else {
                    point = NSPoint(x: -1_000_000, y: -1_000_000)
                }
                selectedView.clearOutputSelectionIfClickIsOutside(at: point)
            }
            return event
        }
    }
}

/// Native text view whose menus never include system substitutions, lookup or unrelated writing tools.
final class ActionTextView: NSTextView {
    var textActions: SelectedTextActions?
    /// Captures a context menu in tests without presenting a native popup or changing application UI.
    var contextMenuDisplay: ((NSMenu, NSEvent) -> Void)?
    var submit: (() -> Bool)?
    var promptHistory: [String] = []
    var promptHistoryEnabled = true
    private var historyIndex: Int?
    private var recalledText: String?
    private var sharingPicker: NSSharingServicePicker?

    var onFilesDropped: (([URL]) -> Void)?
    var focusWhenAttached = false

    /// Clears an old output selection before native click handling when a new click starts elsewhere.
    override func mouseDown(with event: NSEvent) {
        clearOutputSelectionIfClickIsOutside(at: convert(event.locationInWindow, from: nil))
        super.mouseDown(with: event)
        OutputSelectionTracker.update(for: self)
    }

    /// Shows the owner-aware menu before NSTextView can select a word at an unselected context click.
    override func rightMouseDown(with event: NSEvent) {
        guard !isEditable else {
            super.rightMouseDown(with: event)
            return
        }
        clearOutputSelectionIfClickIsOutside(at: convert(event.locationInWindow, from: nil))
        guard let contextMenu = menu(for: event) else { return }
        if let contextMenuDisplay { contextMenuDisplay(contextMenu, event) }
        else { NSMenu.popUpContextMenu(contextMenu, with: event, for: self) }
    }

    /// Moves the output insertion point before AppKit processes a click outside the selected range.
    func clearOutputSelectionIfClickIsOutside(at point: NSPoint) {
        guard !isEditable else { return }
        let selection = selectedRange()
        guard selection.length > 0 else { return }
        guard !selectionGlyphsContain(point, range: selection) else { return }
        let index = characterIndexForInsertion(at: point)
        setSelectedRange(NSRange(location: min(max(0, index), (string as NSString).length), length: 0))
    }

    /// Tests the actual selected glyph rectangles so blank-space clicks never preserve stale text selection.
    private func selectionGlyphsContain(_ point: NSPoint, range: NSRange) -> Bool {
        guard let manager = layoutManager, let container = textContainer else { return false }
        guard bounds.contains(point), visibleRect.contains(point) else { return false }
        manager.ensureLayout(for: container)
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = manager.glyphIndex(for: containerPoint, in: container)
        guard glyph < manager.numberOfGlyphs else { return false }
        let glyphRange = NSRange(location: glyph, length: 1)
        let characterRange = manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard NSIntersectionRange(characterRange, range).length > 0 else { return false }
        let rect = manager.boundingRect(forGlyphRange: glyphRange, in: container)
        return !rect.isEmpty && rect.insetBy(dx: -1, dy: -1).contains(containerPoint)
    }

    /// Gives a newly opened empty chat its insertion point after AppKit attaches the composer to its window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard focusWhenAttached, window != nil else { return }
        focusWhenAttached = false
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, window.isKeyWindow else { return }
            window.makeFirstResponder(self)
        }
    }

    /// Routes Finder file drops into attachment processing instead of native path insertion in the draft.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, onFilesDropped != nil,
           sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    /// Keeps the file-drop operation available as the pointer moves over the native input editor.
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }

    /// Admits file URLs before NSTextView attempts its native file-to-text conversion.
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isEditable, onFilesDropped != nil,
           sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return true }
        return super.prepareForDragOperation(sender)
    }

    /// Captures local file URLs for the chat; text and image content are loaded by the bounded processor.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if acceptFileDrop(from: sender.draggingPasteboard) { return true }
        return super.performDragOperation(sender)
    }

    /// Accepts only local URL objects and keeps the editable text untouched while the caller loads attachments.
    @discardableResult
    func acceptFileDrop(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable, let onFilesDropped,
              let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return false }
        onFilesDropped(urls)
        return true
    }

    /// Offers selected-text actions or, without a selection, actions for the owning message context.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        // AppKit otherwise appends Services and Writing Tools after our explicitly limited items.
        menu.allowsContextMenuPlugIns = false
        if #available(macOS 15.2, *) { menu.automaticallyInsertsWritingToolsItems = false }
        menu.autoenablesItems = false
        let hasSelection = selectedText(in: string, range: selectedRange()) != nil
        for action in SelectedTextAction.available(editable: isEditable,
                                                   allowsDelete: textActions?.onDelete != nil,
                                                   allowsSpeak: textActions?.speak != nil || textActions?.speakContext != nil) {
            let item = NSMenuItem(title: action.title, action: #selector(performTextAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = action.rawValue
            switch action {
            case .paste: item.isEnabled = NSPasteboard.general.string(forType: .string) != nil
            case .copy: item.isEnabled = hasSelection || (!isEditable && contextActionText != nil)
            case .delete: item.isEnabled = !isEditable && textActions?.onDelete != nil
            case .speak:
                item.isEnabled = hasSelection || (!isEditable && (textActions?.speakContext != nil || contextActionText != nil))
            case .share, .save, .generateImage, .search:
                item.isEnabled = hasSelection || (!isEditable && contextActionText != nil)
            case .cut: item.isEnabled = hasSelection
            }
            menu.addItem(item)
        }
        return menu
    }

    /// Keeps keyboard Copy under the same ownership-aware clipboard policy as the menu.
    override func copy(_ sender: Any?) {
        guard let text = selectedText(in: string, range: selectedRange()) else { return }
        textActions?.copy(text)
    }

    /// Copies only the selected substring, then applies the editable deletion through the text delegate.
    override func cut(_ sender: Any?) {
        guard isEditable, selectedText(in: string, range: selectedRange()) != nil else { return }
        copy(sender)
        replaceSelection(with: "")
    }

    /// Pastes plain text without importing attachments or rich-text side effects.
    override func paste(_ sender: Any?) {
        guard isEditable, let text = NSPasteboard.general.string(forType: .string) else { return }
        replaceSelection(with: text)
    }

    /// Editing a recalled prompt hands arrow keys back to the native multiline editor.
    override func didChangeText() {
        historyIndex = nil
        recalledText = nil
        super.didChangeText()
    }

    /// Starts history only from empty input and leaves editing, selections and IME handling native.
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.shift, .option, .command, .control])
        if isEditable, !hasMarkedText(), modifiers.subtracting(.shift).isEmpty,
           event.keyCode == 115 || event.keyCode == 119 {
            if event.keyCode == 119 {
                if modifiers.contains(.shift) { moveToEndOfLineAndModifySelection(nil) }
                else { moveToEndOfLine(nil) }
                return
            }
            let destination = 0
            if modifiers.contains(.shift) {
                let anchor = selectedRange().location
                setSelectedRange(NSRange(location: min(anchor, destination), length: abs(destination - anchor)))
            } else { setSelectedRange(NSRange(location: destination, length: 0)) }
            scrollRangeToVisible(selectedRange())
            return
        }
        if isEditable, promptHistoryEnabled, !hasMarkedText(), modifiers.isEmpty,
           event.keyCode == 126 || event.keyCode == 125 {
            if let recalledText, recalledText != string { historyIndex = nil; self.recalledText = nil }
            if !promptHistory.isEmpty, historyIndex != nil || (string.isEmpty && event.keyCode == 126) {
                let current = min(historyIndex ?? promptHistory.count, promptHistory.count)
                let next = event.keyCode == 126 ? max(0, current - 1) : min(promptHistory.count, current + 1)
                string = next < promptHistory.count ? promptHistory[next] : ""
                setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
                didChangeText()
                historyIndex = next == promptHistory.count ? nil : next
                recalledText = historyIndex == nil ? nil : string
                return
            }
        }
        if isEditable, event.keyCode == 36,
           event.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty,
           !hasMarkedText(), submit?() == true { return }
        super.keyDown(with: event)
        OutputSelectionTracker.update(for: self)
    }

    /// Dispatches exact selection actions or owner-message context actions and deletion.
    @objc private func performTextAction(_ sender: NSMenuItem) {
        guard let action = SelectedTextAction(rawValue: sender.tag) else { return }
        if action == .paste { paste(sender); return }
        if action == .delete {
            if !isEditable { textActions?.onDelete?() }
            return
        }
        let selection = selectedText(in: string, range: selectedRange())
        if action == .speak, selection == nil, !isEditable, let speakContext = textActions?.speakContext {
            speakContext()
            return
        }
        let text = selection ?? (!isEditable ? contextActionText : nil)
        guard let text else { return }
        switch action {
        case .copy: textActions?.copy(text)
        case .delete: break
        case .cut: cut(sender)
        case .paste: break
        case .speak:
            if selection == nil, !isEditable, let speakContext = textActions?.speakContext {
                speakContext()
            } else {
                textActions?.speak?(text)
            }
        case .save: textActions?.save(text)
        case .generateImage: textActions?.generateImage(text)
        case .search:
            if let url = selectedTextSearchURL(text) { NSWorkspace.shared.open(url) }
        case .share:
            let picker = NSSharingServicePicker(items: [text])
            sharingPicker = picker
            picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
        }
    }

    /// Resolves no-selection transcript actions to the full owner message, with a block fallback for standalone views.
    private var contextActionText: String? {
        guard !isEditable else { return nil }
        let text = textActions?.contextText ?? string
        return text.isEmpty ? nil : text
    }

    /// Makes one normal editor replacement and emits the change notification used by the SwiftUI binding.
    private func replaceSelection(with text: String) {
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
    }
}

/// Displays wrapping, selectable transcript text without an inner scroll view or default context-menu items.
struct SelectedTextView: NSViewRepresentable {
    let text: String
    let font: NSFont
    var color: NSColor = .labelColor
    var attributedText: NSAttributedString? = nil
    let actions: SelectedTextActions

    /// Creates a transparent native view that participates in the transcript's single outer scroll view.
    func makeNSView(context: Context) -> ActionTextView {
        let view = ActionTextView()
        view.isEditable = false
        view.isSelectable = true
        OutputSelectionTracker.update(for: view)
        view.importsGraphics = false
        view.isAutomaticLinkDetectionEnabled = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    /// Updates native storage by the changed suffix while keeping unchanged attributed text and selection intact.
    func updateNSView(_ view: ActionTextView, context: Context) {
        view.textActions = actions
        let selection = view.selectedRange()
        if let attributedText {
            if let storage = view.textStorage, !storage.isEqual(to: attributedText) {
                replaceAttributedSuffix(in: storage, with: attributedText)
            }
        } else if view.string != text {
            if text.hasPrefix(view.string) {
                view.textStorage?.append(NSAttributedString(string: String(text.dropFirst(view.string.count)),
                                                          attributes: [.font: font, .foregroundColor: color]))
            } else { view.string = text }
        }
        if attributedText == nil {
            if view.font != font { view.font = font }
            if view.textColor != color { view.textColor = color }
        }
        let textLength = (view.string as NSString).length
        if selection.location != NSNotFound {
            let location = min(selection.location, textLength)
            view.setSelectedRange(NSRange(location: location,
                                          length: min(selection.length, textLength - location)))
        }
    }

    /// Measures at the proposal width while letting the real text view determine its tracked container width.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ActionTextView, context: Context) -> CGSize? {
        let existingWidth = nsView.frame.width > 1 ? nsView.frame.width : 600
        let proposedWidth = proposal.width.flatMap { $0 > 1 ? $0 : nil }
        let width = proposedWidth ?? existingWidth
        nsView.frame.size.width = width
        nsView.textContainer?.widthTracksTextView = true
        guard let manager = nsView.layoutManager, let container = nsView.textContainer else { return nil }
        manager.ensureLayout(for: container)
        return CGSize(width: width, height: max(font.pointSize + 4, ceil(manager.usedRect(for: container).height)))
    }

    /// Replaces only the changed attributed suffix so selections and layout in an unchanged prefix survive.
    private func replaceAttributedSuffix(in storage: NSTextStorage, with desired: NSAttributedString) {
        let commonLength = attributedCommonPrefixLength(storage, desired)
        let suffixRange = NSRange(location: commonLength, length: desired.length - commonLength)
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: commonLength, length: storage.length - commonLength),
                                  with: desired.attributedSubstring(from: suffixRange))
        storage.endEditing()
    }

    /// Finds the longest composed-character prefix whose text and attributes both remain unchanged.
    private func attributedCommonPrefixLength(_ lhs: NSAttributedString, _ rhs: NSAttributedString) -> Int {
        let sharedStringLength = min(lhs.length, rhs.length)
        var index = 0
        while index < sharedStringLength {
            let leftRange = (lhs.string as NSString).rangeOfComposedCharacterSequence(at: index)
            let rightRange = (rhs.string as NSString).rangeOfComposedCharacterSequence(at: index)
            guard leftRange == rightRange, NSMaxRange(leftRange) <= sharedStringLength,
                  (lhs.string as NSString).substring(with: leftRange) ==
                    (rhs.string as NSString).substring(with: rightRange) else { break }
            var attributesMatch = true
            for offset in leftRange.location..<NSMaxRange(leftRange) {
                if (lhs.attributes(at: offset, effectiveRange: nil) as NSDictionary) !=
                    (rhs.attributes(at: offset, effectiveRange: nil) as NSDictionary) {
                    attributesMatch = false
                    break
                }
            }
            guard attributesMatch else { break }
            index = NSMaxRange(leftRange)
        }
        return index
    }
}

/// Hosts the composer in a native scroll view while sharing the transcript's limited selection actions.
struct SelectedTextEditor: NSViewRepresentable {
    @Binding var text: String
    let actions: SelectedTextActions
    var promptHistory: [String] = []
    var promptHistoryEnabled = true
    var focusOnOpen = false
    var onFilesDropped: (([URL]) -> Void)? = nil
    let onSubmit: () -> Bool

    /// Owns binding updates without replacing native text while the user composes an IME sequence.
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SelectedTextEditor
        /// Retains the current SwiftUI binding and callbacks.
        init(_ parent: SelectedTextEditor) { self.parent = parent }
        /// Propagates native edits, cuts and pastes to the in-memory composer.
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }

    /// Creates the delegate that bridges native changes into the current composer binding.
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// Creates a plain-text editor with vertical scrolling and no persistence or rich-text imports.
    func makeNSView(context: Context) -> NSScrollView {
        // Start with a measurable document frame; SwiftUI then supplies the real viewport
        // and the native width-autoresizing path keeps the text container in sync.
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 64))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .white
        let view = ActionTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        view.focusWhenAttached = focusOnOpen
        view.registerForDraggedTypes([.fileURL])
        view.delegate = context.coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.allowsUndo = true
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.drawsBackground = true
        view.backgroundColor = .white
        view.textColor = .black
        view.insertionPointColor = .black
        view.textContainerInset = NSSize(width: 6, height: 6)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: .greatestFiniteMagnitude)
        scroll.documentView = view
        return scroll
    }

    /// Refreshes callbacks and external composer resets while leaving native marked text intact.
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? ActionTextView else { return }
        view.textActions = actions
        view.submit = onSubmit
        view.onFilesDropped = onFilesDropped
        view.promptHistory = promptHistory
        view.promptHistoryEnabled = promptHistoryEnabled
        if view.string != text, !view.hasMarkedText() { view.string = text }
    }
}
