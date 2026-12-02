// ImagePreviewController.swift — app-owned, RAM-only fit-screen gallery for the current chat's generated images.
// It retains lightweight image values, decodes only the current selection, and never opens external viewers or writes files.
import AppKit
import ForgetfulChat

/// A bounded gallery position that never wraps at either end or accepts an out-of-range initial selection.
struct ImageGallerySelection {
    let count: Int
    private(set) var index: Int

    /// Creates a position only when the requested image exists in a nonempty gallery.
    init?(count: Int, selectedIndex: Int) {
        guard count > 0, selectedIndex >= 0, selectedIndex < count else { return nil }
        self.count = count
        index = selectedIndex
    }

    /// Moves by one image when available; invalid steps and end boundaries leave the selection unchanged.
    @discardableResult
    mutating func move(_ step: Int) -> Bool {
        guard step == -1 || step == 1 else { return false }
        let (candidate, overflow) = index.addingReportingOverflow(step)
        guard !overflow, candidate >= 0, candidate < count else { return false }
        index = candidate
        return true
    }
}

/// Owns one enlarged-image gallery window and releases all retained content on dismissal or window close.
@MainActor
final class ImagePreviewController: NSObject, NSWindowDelegate {
    static let shared = ImagePreviewController()
    private(set) var window: NSWindow?
    private var images: [ImagePart] = []
    private var onSave: ((ImagePart) -> Void)?
    private var chatID: UUID?
    private var selection: ImageGallerySelection?
    private weak var imageView: DismissibleImagePreviewView?
    private weak var previousButton: NSButton?
    private weak var nextButton: NSButton?
    private weak var positionLabel: NSTextField?

    /// Current zero-based position; nil when the viewer has no retained image.
    var selectedIndex: Int? { selection?.index }
    /// Number of images owned by the currently open gallery, including a legacy single-image presentation.
    var imageCount: Int { selection?.count ?? 0 }

    /// Preserves single-image callers without retaining or creating a separate gallery of decoded images.
    func show(_ image: NSImage, on screen: NSScreen? = nil) {
        dismiss()
        guard let targetScreen = targetScreen(preferred: screen) else { return }
        selection = ImageGallerySelection(count: 1, selectedIndex: 0)
        open(image, on: targetScreen)
    }

    /// Opens the selected retained chat image; invalid indices, unavailable screens or invalid image data leave the viewer closed.
    func show(images: [ImagePart], selectedIndex: Int, on screen: NSScreen? = nil, onSave: ((ImagePart) -> Void)? = nil, chatID: UUID? = nil) {
        dismiss()
        guard let position = ImageGallerySelection(count: images.count, selectedIndex: selectedIndex),
              let targetScreen = targetScreen(preferred: screen),
              let image = NSImage(data: images[selectedIndex].data) else { return }
        self.chatID = chatID
        self.onSave = onSave
        self.images = images
        selection = position
        open(image, on: targetScreen)
    }

    /// Resolves a requested, active-window, or main display without force-unwrapping AppKit's nullable globals.
    private func targetScreen(preferred: NSScreen?) -> NSScreen? {
        let application = NSApplication.shared
        let keyWindow: NSWindow? = application.keyWindow
        let mainScreen: NSScreen? = NSScreen.main
        return preferred ?? keyWindow?.screen ?? mainScreen
    }

    /// Refreshes the open chat's image references after generation, preserving its current position and window.
    func update(images: [ImagePart], chatID: UUID) {
        guard self.chatID == chatID, window != nil, let current = selection else { return }
        guard !images.isEmpty else { dismiss(); return }
        guard self.images != images else { return }
        let index = min(current.index, images.count - 1)
        self.images = images
        selection = ImageGallerySelection(count: images.count, selectedIndex: index)
        imageView?.image = NSImage(data: images[index].data)
        updateControls()
    }

    /// Shows the preceding image if present, including native button and keyboard actions.
    @objc func showPreviousImage(_ sender: Any? = nil) { navigate(-1) }

    /// Shows the following image if present, including native button and keyboard actions.
    @objc func showNextImage(_ sender: Any? = nil) { navigate(1) }

    /// Closes the viewer and releases its current decoded image and complete lightweight gallery immediately.
    func dismiss() {
        let preview = window
        window = nil
        releaseContent()
        preview?.contentView = nil
        preview?.close()
    }

    /// Clears retained content when AppKit closes the viewer through a path other than explicit dismissal.
    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        window = nil
        releaseContent()
        closing.contentView = nil
    }

    /// Installs one fit-screen image and independent navigation controls above its click-to-dismiss surface.
    private func open(_ image: NSImage, on screen: NSScreen) {
        let frame = screen.visibleFrame
        let preview = ImagePreviewWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        preview.title = "Enlarged image"
        preview.backgroundColor = .black
        preview.isOpaque = true
        preview.isReleasedWhenClosed = false
        preview.isRestorable = false
        preview.delegate = self
        preview.onPrevious = { [weak self] in self?.showPreviousImage() }
        preview.onNext = { [weak self] in self?.showNextImage() }
        preview.onDismiss = { [weak self] in self?.dismiss() }

        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let imageView = DismissibleImagePreviewView(frame: container.bounds)
        imageView.autoresizingMask = [.width, .height]
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.onDismiss = { [weak self] in self?.dismiss() }
        imageView.onPrevious = { [weak self] in self?.showPreviousImage() }
        imageView.onNext = { [weak self] in self?.showNextImage() }
        imageView.onSave = { [weak self] in
            guard let self, let index = self.selection?.index, self.images.indices.contains(index) else { return }
            self.onSave?(self.images[index])
        }
        ReliableHelp.install(on: imageView, text: "Close enlarged image (Escape)")
        imageView.setAccessibilityRole(.button)
        imageView.setAccessibilityLabel("Close enlarged image")
        container.addSubview(imageView)

        let previous = NSButton(title: "‹ Previous", target: self, action: #selector(showPreviousImage(_:)))
        previous.bezelStyle = .rounded
        previous.setAccessibilityLabel("Previous image")
        ReliableHelp.install(on: previous, text: "Previous image (Left Arrow)")
        let next = NSButton(title: "Next ›", target: self, action: #selector(showNextImage(_:)))
        next.bezelStyle = .rounded
        next.setAccessibilityLabel("Next image")
        ReliableHelp.install(on: next, text: "Next image (Right Arrow)")
        let position = NSTextField(labelWithString: "")
        position.textColor = .white
        position.drawsBackground = true
        position.backgroundColor = NSColor.black.withAlphaComponent(0.75)
        position.font = .systemFont(ofSize: 14, weight: .medium)
        position.alignment = .center
        let controls = NSStackView(views: [previous, position, next])
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 16
        controls.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            controls.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -24)
        ])

        self.imageView = imageView
        previousButton = previous
        nextButton = next
        positionLabel = position
        window = preview
        preview.contentView = container
        updateControls()
        preview.makeKeyAndOrderFront(nil)
        preview.makeFirstResponder(imageView)
    }

    /// Decodes only the requested image before committing the new position, keeping the old image on any decode failure.
    private func navigate(_ step: Int) {
        guard var candidate = selection, candidate.move(step),
              candidate.index < images.count,
              let image = NSImage(data: images[candidate.index].data) else { return }
        selection = candidate
        imageView?.image = image
        updateControls()
    }

    /// Keeps visible and accessible position labels and end-boundary button states synchronized with the current image.
    private func updateControls() {
        guard let selection else { return }
        previousButton?.isEnabled = selection.index > 0
        nextButton?.isEnabled = selection.index + 1 < selection.count
        positionLabel?.stringValue = "\(selection.index + 1) of \(selection.count)"
        positionLabel?.setAccessibilityLabel("Image \(selection.index + 1) of \(selection.count)")
        imageView?.setAccessibilityHelp("Image \(selection.index + 1) of \(selection.count). Use Left and Right Arrow to browse. Click the image or press Escape to return to the chat.")
    }

    /// Releases the selected decoded image before dropping gallery references and control callbacks owned by the window.
    private func releaseContent() {
        imageView?.image = nil
        imageView = nil
        previousButton = nil
        nextButton = nil
        positionLabel = nil
        selection = nil
        images.removeAll()
        onSave = nil
        chatID = nil
    }
}

/// Routes navigation keys before the first responder so focused navigation buttons cannot swallow gallery arrows.
private final class ImagePreviewWindow: NSWindow {
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var onDismiss: (() -> Void)?

    /// Allows the borderless viewer to receive keyboard input.
    override var canBecomeKey: Bool { true }

    /// Handles unmodified Left, Right and Escape consistently regardless of which viewer control currently has focus.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty {
            switch event.keyCode {
            case 123: onPrevious?(); return
            case 124: onNext?(); return
            case 53: onDismiss?(); return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

/// Provides image-area click, keyboard and accessibility interactions without intercepting separate navigation buttons.
final class DismissibleImagePreviewView: NSImageView {
    var onDismiss: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?

    var onSave: (() -> Void)?

    /// Offers the same explicit save action as the chat image without dismissing the viewer.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.allowsContextMenuPlugIns = false
        let item = NSMenuItem(title: "Save Image…", action: #selector(saveImage), keyEquivalent: "")
        item.target = self
        item.isEnabled = onSave != nil
        menu.addItem(item)
        return menu
    }

    /// Dispatches the current image to the chat's existing save coordinator.
    @objc private func saveImage() { onSave?() }

    /// Accepts keyboard focus when the viewer opens.
    override var acceptsFirstResponder: Bool { true }

    /// Dismisses on an explicit left click on the image area.
    override func mouseDown(with event: NSEvent) { onDismiss?() }

    /// Supports direct responder use as well as the viewer window's key routing.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onDismiss?()
        case 123: onPrevious?()
        case 124: onNext?()
        default: super.keyDown(with: event)
        }
    }

    /// Gives accessibility clients the same explicit image-area close action as pointer users.
    override func accessibilityPerformPress() -> Bool {
        onDismiss?()
        return true
    }
}
