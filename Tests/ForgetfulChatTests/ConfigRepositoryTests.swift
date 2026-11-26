// ConfigRepositoryTests.swift — filesystem contract tests using disposable synthetic settings and temp directories.
import Darwin
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies read-only recovery, permission modes, atomic commits, concurrency and safe temp cleanup.
struct ConfigRepositoryTests {
    /// Loads the GUI smoke fixture with the production settings decoder and validator.
    @Test func guiSmokeFixtureLoadsWithBothMockProviders() throws {
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = project.appendingPathComponent("scripts/fixtures/gui-smoke-settings.json")
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: fixture))
        #expect(ConfigValidator.validateSettings(decoded).isEmpty)
        #expect(decoded.providers.first?.selectedModelID == "mock-chat")
        #expect(decoded.imageProvider?.responseFormat == .url)
    }

    /// Creates a unique disposable directory below the runtime temporary directory.
    private func makeTemporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ForgetfulChatTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Produces a valid settings value with one entirely synthetic provider.
    private func settings(named modelID: String = "synthetic-model", schema: Int = AppSettings.defaultSchemaVersion) -> AppSettings {
        var provider = ProviderConfig(name: "Synthetic")
        provider.models = [ModelEntry(id: modelID, chat: .supported)]
        var settings = AppSettings.initial
        settings.schemaVersion = schema
        settings.providers = [provider]
        return settings
    }

    /// Returns POSIX permissions as an integer for exact mode assertions.
    private func permissions(at url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    /// Verifies loading an absent support path creates neither directory nor config file.
    @Test func testAbsentLoadCreatesNothing() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("not-created", isDirectory: true)
        let repository = FileConfigRepository(supportDirectory: support)
        if case .absent = repository.load() {} else { Issue.record("Expected absent settings") }
        #expect(!FileManager.default.fileExists(atPath: support.path))
    }

    /// Saves and reloads a settings-only Codable value without changing its fields.
    @Test func testLoadedRoundTrip() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = FileConfigRepository(supportDirectory: root.appendingPathComponent("support", isDirectory: true))
        let expected = settings()
        try await repository.save(expected)
        if case .loaded(let actual) = repository.load() { #expect(actual == expected) }
        else { Issue.record("Expected a successfully loaded config") }
    }

    /// A decoded but invalid settings file remains intact and networking enters recovery.
    @Test func testInvalidSettingsEnterRecoveryWithoutModification() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        var invalid = settings()
        invalid.providers[0].baseURL = "ftp://synthetic.invalid"
        let bytes = try JSONEncoder().encode(invalid)
        let file = root.appendingPathComponent("config.json")
        try bytes.write(to: file)
        let repository = FileConfigRepository(supportDirectory: root)
        guard case .recovery(.invalidSettings) = repository.load() else { Issue.record("Invalid settings must enter recovery"); return }
        #expect(try Data(contentsOf: file) == bytes)
    }

    /// A named pipe at the config path is refused without a blocking read.
    @Test func testNonRegularConfigIsRejected() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("config.json")
        #expect(mkfifo(file.path, 0o600) == 0)
        guard case .recovery(.unreadable) = FileConfigRepository(supportDirectory: root).load() else {
            Issue.record("Non-regular settings must be refused"); return
        }
    }

    /// Classifies malformed JSON as recovery and verifies load leaves its bytes unchanged.
    @Test func testMalformedJSONIsNotModified() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let file = support.appendingPathComponent("config.json")
        let original = Data("{ synthetic invalid".utf8)
        try original.write(to: file)
        let repository = FileConfigRepository(supportDirectory: support)
        if case .recovery(.malformedJSON) = repository.load() {} else { Issue.record("Expected malformed-JSON recovery") }
        #expect(try Data(contentsOf: file) == original)
    }

    /// Rejects a settings file larger than the configured JSON limit before decoding it.
    @Test func testOversizedConfigRecovery() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data(repeating: 0x20, count: Limits.settingsFileMaxBytes + 1)
            .write(to: support.appendingPathComponent("config.json"))
        if case .recovery(.oversized) = FileConfigRepository(supportDirectory: support).load() {} else {
            Issue.record("Expected oversized-config recovery")
        }
    }

    /// Refuses schema versions other than the current v1 without a migration attempt.
    @Test func testUnknownSchemaVersionRecovery() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(settings(schema: AppSettings.defaultSchemaVersion + 1))
        try data.write(to: support.appendingPathComponent("config.json"))
        if case .recovery(.unknownSchemaVersion(let version)) = FileConfigRepository(supportDirectory: support).load() {
            #expect(version == AppSettings.defaultSchemaVersion + 1)
        } else { Issue.record("Expected unknown-schema recovery") }
    }

    /// Detects symlinks at both the settings file and support-directory boundary.
    @Test func testSymlinkedFileAndDirectoryRecovery() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try JSONEncoder().encode(settings()).write(to: target.appendingPathComponent("config.json"))
        let fileLinkDirectory = root.appendingPathComponent("file-link-directory", isDirectory: true)
        try FileManager.default.createDirectory(at: fileLinkDirectory, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: fileLinkDirectory.appendingPathComponent("config.json"),
            withDestinationURL: target.appendingPathComponent("config.json")
        )
        if case .recovery(.symlinked) = FileConfigRepository(supportDirectory: fileLinkDirectory).load() {} else {
            Issue.record("Expected symlinked-file recovery")
        }
        do {
            try await FileConfigRepository(supportDirectory: fileLinkDirectory).save(settings())
            Issue.record("A config file symlink was overwritten")
        } catch let error as ConfigSaveError {
            #expect(error == .symlinked)
        }
        let directoryLink = root.appendingPathComponent("directory-link", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: directoryLink, withDestinationURL: target)
        if case .recovery(.symlinked) = FileConfigRepository(supportDirectory: directoryLink).load() {} else {
            Issue.record("Expected symlinked-directory recovery")
        }
        do {
            try await FileConfigRepository(supportDirectory: directoryLink).save(settings())
            Issue.record("A support-directory symlink was followed for saving")
        } catch let error as ConfigSaveError {
            #expect(error == .symlinked)
        }
    }

    /// Checks that newly created support directory and committed config use exact 0700/0600 permissions.
    @Test func testSaveCreatesPrivateDirectoryAndFile() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        let repository = FileConfigRepository(supportDirectory: support)
        try await repository.save(settings())
        #expect(try permissions(at: support) == 0o700)
        #expect(try permissions(at: support.appendingPathComponent("config.json")) == 0o600)
    }

    /// Makes the support directory read-only after a good save and verifies a failed sibling write preserves the old file.
    @Test func testWriteFailureLeavesPreviousFileIntact() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appendingPathComponent("support").path); try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        let repository = FileConfigRepository(supportDirectory: support)
        let previous = settings(named: "previous-model")
        try await repository.save(previous)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: support.path)
        do {
            try await repository.save(settings(named: "replacement-model"))
            Issue.record("Expected directory permissions to deny sibling-temp creation")
        } catch let error as ConfigSaveError {
            #expect(error == .writeFailed)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: support.path)
        if case .loaded(let afterFailure) = repository.load() { #expect(afterFailure == previous) }
        else { Issue.record("Expected the previous valid config after failed save") }
    }

    /// Runs ten saves concurrently and verifies serialization leaves one valid private JSON file.
    @Test func testConcurrentSavesAreSerializedAndValid() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        let repository = FileConfigRepository(supportDirectory: support)
        let values = (0..<10).map { settings(named: "model-\($0)") }
        let successes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for value in values {
                group.addTask {
                    do { try await repository.save(value); return true }
                    catch { return false }
                }
            }
            var results: [Bool] = []
            for await result in group { results.append(result) }
            return results
        }
        #expect(successes.count == 10)
        #expect(successes.allSatisfy { $0 })
        let file = support.appendingPathComponent("config.json")
        let bytes = try Data(contentsOf: file)
        #expect(try JSONSerialization.jsonObject(with: bytes) is [String: Any])
        #expect(try permissions(at: file) == 0o600)
        if case .loaded(let decoded) = repository.load() { #expect(values.contains(decoded)) }
        else { Issue.record("Expected final config to decode after concurrent saves") }
    }

    /// Removes only regular config-pattern temp files and leaves decoys plus symlinks alone.
    @Test func testCleanStaleTempFilesUsesNarrowPattern() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let stale = support.appendingPathComponent("config.json.synthetic.tmp")
        let live = support.appendingPathComponent("config.json.\(getpid()).\(UUID().uuidString).tmp")
        let backup = support.appendingPathComponent("config.json.bak")
        let notes = support.appendingPathComponent("notes.txt")
        let symlink = support.appendingPathComponent("config.json.link.tmp")
        try Data([1]).write(to: stale)
        try Data([4]).write(to: live)
        // Mirror production settings-temp permissions (0600).
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stale.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: live.path)
        try Data([2]).write(to: backup)
        try Data([3]).write(to: notes)
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: backup)
        let repository = FileConfigRepository(supportDirectory: support)
        _ = repository.load()
        #expect(FileManager.default.fileExists(atPath: live.path))
        repository.cleanStaleTempFiles()
        #expect(FileManager.default.fileExists(atPath: live.path))
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(FileManager.default.fileExists(atPath: backup.path))
        #expect(FileManager.default.fileExists(atPath: notes.path))
        #expect(FileManager.default.fileExists(atPath: symlink.path))
    }

    /// Explicit reset atomically replaces malformed regular JSON with valid defaults.
    @Test func testResetReplacesMalformedConfigWithDefaults() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: support.appendingPathComponent("config.json"))
        let repository = FileConfigRepository(supportDirectory: support)
        let brokenBytes = try Data(contentsOf: support.appendingPathComponent("config.json"))
        if case .recovery(.malformedJSON) = repository.load() {} else { Issue.record("Expected a broken pre-reset file") }
        do {
            try await repository.save(settings())
            Issue.record("Ordinary Save overwrote malformed settings without explicit reset")
        } catch let error as ConfigSaveError {
            #expect(error == .writeFailed)
        }
        #expect(try Data(contentsOf: support.appendingPathComponent("config.json")) == brokenBytes)
        try await repository.resetToDefaults()
        if case .loaded(let defaults) = repository.load() { #expect(defaults == .initial) }
        else { Issue.record("Expected valid defaults after explicit reset") }
    }
}
