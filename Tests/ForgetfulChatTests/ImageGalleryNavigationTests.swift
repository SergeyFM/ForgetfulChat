// ImageGalleryNavigationTests.swift — bounded gallery navigation, native arrow/button routing and RAM-only dismissal.
import AppKit
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// Verifies real navigation state and native viewer controls using only synthetic in-memory image bytes.
@Suite(.serialized)
@MainActor
struct ImageGalleryNavigationTests {
    /// Starting on a middle image permits both directions and never wraps at either end.
    @Test func gallerySelectionPreservesRequestedIndexAndBounds() throws {
        var selection = try #require(ImageGallerySelection(count: 3, selectedIndex: 1))
        let movement0 = selection.move(-1)
        #expect(movement0 == true)
        #expect(selection.index == 0)
        let movement1 = selection.move(-1)
        #expect(movement1 == false)
        #expect(selection.index == 0)
        let movement2 = selection.move(1)
        #expect(movement2 == true)
        let movement3 = selection.move(1)
        #expect(movement3 == true)
        #expect(selection.index == 2)
        let movement4 = selection.move(1)
        #expect(movement4 == false)
        let movement5 = selection.move(Int.max)
        #expect(movement5 == false)
        #expect(selection.index == 2)
        #expect(ImageGallerySelection(count: 0, selectedIndex: 0) == nil)
        #expect(ImageGallerySelection(count: 3, selectedIndex: -1) == nil)
        #expect(ImageGallerySelection(count: 3, selectedIndex: 3) == nil)
    }

    /// Empty or invalid selection closes any previous viewer and never retains a partial gallery.
    @Test func invalidGalleryCannotLeavePriorImagesRetained() throws {
        let screen = try #require(NSScreen.main)
        let controller = ImagePreviewController()
        defer { controller.dismiss() }
        let images = try [image(width: 1)]
        controller.show(images: images, selectedIndex: 0, on: screen)
        #expect(controller.window != nil)
        controller.show(images: images, selectedIndex: 2, on: screen)
        #expect(controller.window == nil)
        #expect(controller.imageCount == 0)
        controller.show(images: [], selectedIndex: 0, on: screen)
        #expect(controller.window == nil)
        #expect(controller.selectedIndex == nil)
        let native = try #require(NSImage(data: images[0].data))
        controller.show(native, on: screen)
        #expect(controller.imageCount == 1)
        controller.showNextImage()
        #expect(controller.selectedIndex == 0)
        controller.dismiss()
        #expect(controller.imageCount == 0)
    }

    /// Buttons and window-level arrows move the displayed image even when a button owns keyboard focus.
    @Test func nativeButtonsAndFocusedArrowKeysBrowseSameGallery() throws {
        let screen = try #require(NSScreen.main)
        let controller = ImagePreviewController()
        defer { controller.dismiss() }
        let images = try [image(width: 1), image(width: 2), image(width: 3)]
        controller.show(images: images, selectedIndex: 1, on: screen)
        let window = try #require(controller.window)
        let imageView = try #require(window.contentView?.subviews.compactMap { $0 as? DismissibleImagePreviewView }.first)
        let buttons = nativeButtons(in: try #require(window.contentView))
        let previous = try #require(buttons.first { $0.accessibilityLabel() == "Previous image" })
        let next = try #require(buttons.first { $0.accessibilityLabel() == "Next image" })
        #expect(controller.selectedIndex == 1)
        #expect(controller.imageCount == 3)
        #expect(imageView.image?.size.width == 2)
        #expect(previous.isEnabled && next.isEnabled)
        next.performClick(nil)
        #expect(controller.selectedIndex == 2)
        #expect(imageView.image?.size.width == 3)
        #expect(!next.isEnabled)
        _ = window.makeFirstResponder(previous)
        window.sendEvent(try arrow(keyCode: 124, windowNumber: window.windowNumber))
        #expect(controller.selectedIndex == 2)
        window.sendEvent(try arrow(keyCode: 123, windowNumber: window.windowNumber))
        #expect(controller.selectedIndex == 1)
        previous.performClick(nil)
        #expect(controller.selectedIndex == 0)
        #expect(imageView.image?.size.width == 1)
        #expect(!previous.isEnabled && next.isEnabled)
        window.sendEvent(try arrow(keyCode: 123, windowNumber: window.windowNumber))
        #expect(controller.selectedIndex == 0)
    }

    /// Image click and AppKit window close release the full gallery and currently decoded image immediately.
    @Test func dismissalAndWindowCloseReleaseGalleryContent() throws {
        let screen = try #require(NSScreen.main)
        let controller = ImagePreviewController()
        defer { controller.dismiss() }
        controller.show(images: try [image(width: 1), image(width: 2)], selectedIndex: 1, on: screen)
        let window = try #require(controller.window)
        let view = try #require(window.contentView?.subviews.compactMap { $0 as? DismissibleImagePreviewView }.first)
        #expect(view.accessibilityPerformPress())
        #expect(controller.window == nil)
        #expect(controller.selectedIndex == nil)
        #expect(controller.imageCount == 0)
        #expect(view.image == nil)
        controller.show(images: try [image(width: 1)], selectedIndex: 0, on: screen)
        let nextWindow = try #require(controller.window)
        nextWindow.close()
        #expect(controller.window == nil)
        #expect(controller.imageCount == 0)
        controller.dismiss()
        #expect(controller.selectedIndex == nil)
    }

    /// Direct image-view key handling preserves arrow navigation and Escape dismissal for responder-level callers.
    @Test func imageResponderRoutesArrowsAndEscapeSeparately() throws {
        let view = DismissibleImagePreviewView()
        var previous = 0
        var next = 0
        var dismissed = 0
        view.onPrevious = { previous += 1 }
        view.onNext = { next += 1 }
        view.onDismiss = { dismissed += 1 }
        view.keyDown(with: try arrow(keyCode: 123))
        view.keyDown(with: try arrow(keyCode: 124))
        view.keyDown(with: try arrow(keyCode: 53))
        #expect(previous == 1 && next == 1 && dismissed == 1)
    }

    /// Newly completed images extend the open gallery without replacing its window or current position.
    @Test func openGalleryReceivesNewImages() throws {
        let controller = ImagePreviewController.shared
        defer { controller.dismiss() }
        let chatID = UUID()
        let first = try image(width: 1)
        let second = try image(width: 2)
        controller.show(images: [first], selectedIndex: 0, chatID: chatID)
        let window = try #require(controller.window)
        controller.update(images: [first, second], chatID: UUID())
        #expect(controller.imageCount == 1)
        controller.update(images: [first, second], chatID: chatID)
        #expect(controller.window === window)
        #expect(controller.selectedIndex == 0)
        #expect(controller.imageCount == 2)
        controller.showNextImage()
        #expect(controller.selectedIndex == 1)
    }

    /// Creates a valid tiny PNG whose width identifies the selected displayed image without writing a fixture file.
    private func image(width: Int) throws -> ImagePart {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 1,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let pixel = NSColor(calibratedRed: 0.2, green: 0.4, blue: 0.8, alpha: 1)
        for x in 0..<width { bitmap.setColor(pixel, atX: x, y: 0) }
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        return ImagePart(data: data, mimeType: "image/png", fileExtension: "png", pixelWidth: width, pixelHeight: 1)
    }

    /// Creates an unmodified synthetic navigation key event for direct native responder/window delivery.
    private func arrow(keyCode: UInt16, windowNumber: Int = 0) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: keyCode))
    }

    /// Finds visible navigation buttons without relying on AppKit's private stack-view wrappers.
    private func nativeButtons(in view: NSView) -> [NSButton] {
        ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap { nativeButtons(in: $0) }
    }
}
