// PrivacyScenarioTests.swift — focused regression checks for transient session cleanup boundaries.
import Foundation
import Testing
@testable import ForgetfulChat
@testable import ForgetfulChatApp

/// A deterministic pasteboard adapter that exposes writes and foreign-generation replacement to tests.
private final class PrivacyTestPasteboard: PasteboardAccess {
    private(set) var changeCount = 0
    private(set) var clearCount = 0
    private(set) var string: String?

    /// Advances the generation and removes the current value.
    func clearContents() {
        changeCount += 1
        clearCount += 1
        string = nil
    }

    /// Advances the generation and stores the supplied text.
    func setString(_ string: String) -> Bool {
        changeCount += 1
        self.string = string
        return true
    }

    /// Simulates a newer write from another application without using the owner.
    func writeExternally(_ value: String) {
        changeCount += 1
        string = value
    }
}

/// Verifies the app's transient clipboard ownership and startup settings-temp exception.
@MainActor
struct PrivacyScenarioTests {
    /// Creates an isolated shell and optional owner without touching the user's support directory.
    private func makeShell(
        owner: PasteboardOwner,
        supportDirectory: URL
    ) -> AppShellModel {
        AppShellModel(
            repository: FileConfigRepository(supportDirectory: supportDirectory),
            pasteboardOwner: owner
        )
    }

    /// Removes one disposable test directory after the scenario finishes.
    private func removeTemporaryDirectory(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Confirms the owner clears exactly its own current generation and preserves a newer external copy.
    @Test
    func pasteboardOwnerClearsOwnedGenerationOnly() {
        let pasteboard = PrivacyTestPasteboard()
        let owner = PasteboardOwner(access: pasteboard)

        owner.copy(string: "PRIVACY_CANARY_COPY")
        #expect(pasteboard.string == "PRIVACY_CANARY_COPY")
        owner.clearOwnedIfUnchanged()
        #expect(pasteboard.string == nil)
        #expect(pasteboard.clearCount == 2)

        owner.copy(string: "PRIVACY_CANARY_OLD")
        let clearCountAfterOwnerCopy = pasteboard.clearCount
        pasteboard.writeExternally("PRIVACY_CANARY_EXTERNAL")
        owner.clearOwnedIfUnchanged()
        #expect(pasteboard.string == "PRIVACY_CANARY_EXTERNAL")
        #expect(pasteboard.clearCount == clearCountAfterOwnerCopy)
    }

    /// Confirms app-session cleanup clears a copied value once, even if invoked repeatedly.
    @Test
    func endSessionClearsOwnedPasteboardExactlyOnce() throws {
        let supportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForgetfulChat-PrivacySession-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: false)
        defer { removeTemporaryDirectory(supportDirectory) }
        let pasteboard = PrivacyTestPasteboard()
        let owner = PasteboardOwner(access: pasteboard)
        let shell = makeShell(owner: owner, supportDirectory: supportDirectory)
        let chatID = shell.newChat()
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "PRIVACY_CANARY_DRAFT" }
        owner.copy(string: "PRIVACY_CANARY_CODE")

        shell.endSessionOnce()
        shell.endSessionOnce()

        #expect(shell.chatsStore.chats.isEmpty)
        #expect(shell.chatsStore.selectedChatID == nil)
        #expect(pasteboard.string == nil)
        #expect(pasteboard.clearCount == 2)
    }

    /// Confirms canceling the quit prompt preserves both the current chat draft and clipboard contents.
    @Test
    func cancelQuitPreservesSessionAndClipboard() throws {
        let supportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForgetfulChat-PrivacyCancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: false)
        defer { removeTemporaryDirectory(supportDirectory) }
        let pasteboard = PrivacyTestPasteboard()
        let owner = PasteboardOwner(access: pasteboard)
        let shell = makeShell(owner: owner, supportDirectory: supportDirectory)
        let chatID = shell.newChat()
        shell.chatsStore.updateDraft(chatID: chatID) { $0.text = "PRIVACY_CANARY_PENDING" }
        owner.copy(string: "PRIVACY_CANARY_CLIPBOARD")

        shell.requestQuit()
        shell.cancelQuit()

        #expect(!shell.isQuitConfirmationPresented)
        #expect(shell.chatsStore.chats.first?.draft.text == "PRIVACY_CANARY_PENDING")
        #expect(pasteboard.string == "PRIVACY_CANARY_CLIPBOARD")
    }

    /// Confirms startup removes only exact-0600 regular app temp files in the verified support directory.
    @Test
    func loadRemovesOnlyQualifyingSettingsTemps() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ForgetfulChat-PrivacyTemps-\(UUID().uuidString)", isDirectory: true)
        let supportDirectory = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        defer { removeTemporaryDirectory(root) }

        let qualifying = supportDirectory.appendingPathComponent("config.json.privacy-canary.tmp")
        let publicMode = supportDirectory.appendingPathComponent("config.json.public.tmp")
        let unrelated = supportDirectory.appendingPathComponent("notes.tmp")
        let target = supportDirectory.appendingPathComponent("unrelated-target.txt")
        let symlink = supportDirectory.appendingPathComponent("config.json.link.tmp")
        try Data("PRIVACY_CANARY_SETTINGS_TEMP".utf8).write(to: qualifying)
        try Data("PRIVACY_CANARY_PUBLIC_TEMP".utf8).write(to: publicMode)
        try Data("PRIVACY_CANARY_UNRELATED".utf8).write(to: unrelated)
        try Data("PRIVACY_CANARY_SYMLINK_TARGET".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: qualifying.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: publicMode.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: unrelated.path)
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: target)

        let state = FileConfigRepository(supportDirectory: supportDirectory).load()

        if case .absent = state {} else { Issue.record("Expected an absent config after safe temp cleanup") }
        #expect(!FileManager.default.fileExists(atPath: qualifying.path))
        #expect(FileManager.default.fileExists(atPath: publicMode.path))
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
        #expect(FileManager.default.fileExists(atPath: symlink.path))
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(try FileManager.default.attributesOfItem(atPath: publicMode.path)[.posixPermissions] as? Int == 0o644)
    }
}
