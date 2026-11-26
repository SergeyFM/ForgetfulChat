// FileConfigRepository.swift — the settings-only disk boundary for ForgetfulChat.
// It never receives session content, reads without modifying, and commits a
// validated settings file through a bounded, permissioned sibling-temp rename.
import Darwin
import Foundation

/// Atomic JSON repository for user settings; internal file operations are serialized by one lock.
public final class FileConfigRepository: ConfigRepository, @unchecked Sendable {
    private static let configFileName = "config.json"
    private static let tempPrefix = "config.json."
    private static let tempSuffix = ".tmp"

    private let supportDirectory: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    /// Most recently adopted settings; changed only after a successful load or atomic rename.
    private var lastGoodSettings: AppSettings?

    /// Uses the user's Application Support/ForgetfulChat directory or an injected test directory.
    public init(supportDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let supportDirectory {
            self.supportDirectory = supportDirectory.standardizedFileURL
        } else {
            let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.supportDirectory = applicationSupport.appendingPathComponent("ForgetfulChat", isDirectory: true)
        }
    }

    /// Reads a valid regular config and cleans abandoned settings temps without changing the config.
    public func load() -> ConfigLoadState {
        lock.withLock {
            do {
                guard let directoryFD = try openSupportDirectory(createIfMissing: false) else { return .absent }
                defer { _ = Darwin.close(directoryFD) }
                Self.removeStaleTemporaryFiles(in: directoryFD, directoryURL: supportDirectory, fileManager: fileManager)

                var fileInfo = stat()
                let statResult = Self.configFileName.withCString {
                    Darwin.fstatat(directoryFD, $0, &fileInfo, AT_SYMLINK_NOFOLLOW)
                }
                guard statResult == 0 else {
                    return errno == ENOENT ? .absent : .recovery(.unreadable)
                }
                if Self.isSymlink(fileInfo.st_mode) { return .recovery(.symlinked) }
                guard Self.isRegularFile(fileInfo.st_mode), fileInfo.st_size >= 0 else { return .recovery(.unreadable) }
                guard fileInfo.st_size <= off_t(Limits.settingsFileMaxBytes) else { return .recovery(.oversized) }

                let descriptor = Self.configFileName.withCString {
                    Darwin.openat(directoryFD, $0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
                }
                guard descriptor >= 0 else {
                    if errno == ELOOP { return .recovery(.symlinked) }
                    if errno == ENOENT { return .absent }
                    return .recovery(.unreadable)
                }
                defer { _ = Darwin.close(descriptor) }

                var openedInfo = stat()
                guard Darwin.fstat(descriptor, &openedInfo) == 0,
                      Self.isRegularFile(openedInfo.st_mode), openedInfo.st_size >= 0 else {
                    return .recovery(.unreadable)
                }
                guard openedInfo.st_size <= off_t(Limits.settingsFileMaxBytes) else { return .recovery(.oversized) }
                guard let data = Self.readBounded(descriptor, limit: Limits.settingsFileMaxBytes) else {
                    return .recovery(.unreadable)
                }
                guard data.count <= Limits.settingsFileMaxBytes else { return .recovery(.oversized) }

                let settings: AppSettings
                do {
                    settings = try JSONDecoder().decode(AppSettings.self, from: data)
                } catch {
                    return .recovery(.malformedJSON)
                }
                guard settings.schemaVersion == AppSettings.defaultSchemaVersion else {
                    return .recovery(.unknownSchemaVersion(settings.schemaVersion))
                }
                guard ConfigValidator.validateSettings(settings).isEmpty else {
                    return .recovery(.invalidSettings)
                }
                lastGoodSettings = settings
                return .loaded(settings)
            } catch ConfigSaveError.symlinked {
                return .recovery(.symlinked)
            } catch {
                return .recovery(.unreadable)
            }
        }
    }

    /// Validates then atomically saves settings; a failed attempt leaves the previous file and in-memory value intact.
    public func save(_ settings: AppSettings) async throws {
        let issues = ConfigValidator.validateSettings(settings)
        guard issues.isEmpty else { throw ConfigSaveError.validation(issues.joined(separator: "\n")) }
        try lock.withLock {
            do {
                try writeAtomically(settings, allowRecoveryOverwrite: false)
                lastGoodSettings = settings
            } catch let error as ConfigSaveError {
                throw error
            } catch {
                throw ConfigSaveError.writeFailed
            }
        }
    }

    /// Replaces even a malformed regular config with explicit defaults through the same validated atomic path.
    public func resetToDefaults() async throws {
        let defaults = AppSettings.initial
        let issues = ConfigValidator.validateSettings(defaults)
        guard issues.isEmpty else { throw ConfigSaveError.validation(issues.joined(separator: "\n")) }
        try lock.withLock {
            do {
                try writeAtomically(defaults, allowRecoveryOverwrite: true)
                lastGoodSettings = defaults
            } catch let error as ConfigSaveError {
                throw error
            } catch {
                throw ConfigSaveError.writeFailed
            }
        }
    }

    /// Removes only app-pattern regular temp files from a verified existing support directory.
    /// Symlinks, unrelated files and absent directories are left untouched.
    public func cleanStaleTempFiles() {
        lock.withLock {
            guard let directoryFD = try? openSupportDirectory(createIfMissing: false) else { return }
            defer { _ = Darwin.close(directoryFD) }
            Self.removeStaleTemporaryFiles(in: directoryFD, directoryURL: supportDirectory, fileManager: fileManager)
        }
    }

    /// Creates and verifies only the final support directory, then opens it without following a symlink.
    private func openSupportDirectory(createIfMissing: Bool) throws -> Int32? {
        let path = supportDirectory.path
        var directoryInfo = stat()
        let existing = path.withCString { Darwin.lstat($0, &directoryInfo) }
        if existing == 0 {
            if Self.isSymlink(directoryInfo.st_mode) { throw ConfigSaveError.symlinked }
            guard Self.isDirectory(directoryInfo.st_mode) else { throw ConfigSaveError.writeFailed }
        } else if errno == ENOENT {
            guard createIfMissing else { return nil }
            let created = path.withCString { Darwin.mkdir($0, mode_t(0o700)) }
            if created != 0 && errno != EEXIST { throw ConfigSaveError.writeFailed }
            if created == 0, path.withCString({ Darwin.chmod($0, mode_t(0o700)) }) != 0 {
                throw ConfigSaveError.writeFailed
            }
            let recheck = path.withCString { Darwin.lstat($0, &directoryInfo) }
            guard recheck == 0 else { throw ConfigSaveError.writeFailed }
            if Self.isSymlink(directoryInfo.st_mode) { throw ConfigSaveError.symlinked }
            guard Self.isDirectory(directoryInfo.st_mode) else { throw ConfigSaveError.writeFailed }
        } else {
            throw ConfigSaveError.writeFailed
        }

        let descriptor = path.withCString {
            Darwin.open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        }
        guard descriptor >= 0 else {
            if errno == ELOOP { throw ConfigSaveError.symlinked }
            throw ConfigSaveError.writeFailed
        }
        var openedInfo = stat()
        guard Darwin.fstat(descriptor, &openedInfo) == 0, Self.isDirectory(openedInfo.st_mode) else {
            _ = Darwin.close(descriptor)
            throw ConfigSaveError.writeFailed
        }
        return descriptor
    }

    /// Creates a fresh 0600 sibling, encodes under the size cap, flushes and closes it, then atomically renames it.
    /// Normal saves refuse corrupt/unsupported existing files; only explicit Reset may replace recovery data.
    private func writeAtomically(_ settings: AppSettings, allowRecoveryOverwrite: Bool) throws {
        guard let directoryFD = try openSupportDirectory(createIfMissing: true) else {
            throw ConfigSaveError.writeFailed
        }
        defer { _ = Darwin.close(directoryFD) }

        var targetInfo = stat()
        let targetStat = Self.configFileName.withCString {
            Darwin.fstatat(directoryFD, $0, &targetInfo, AT_SYMLINK_NOFOLLOW)
        }
        if targetStat == 0, Self.isSymlink(targetInfo.st_mode) { throw ConfigSaveError.symlinked }
        if targetStat != 0 && errno != ENOENT { throw ConfigSaveError.writeFailed }
        if !allowRecoveryOverwrite { try ensureExistingConfigCanBeReplaced(in: directoryFD) }

        let temporaryName = "\(Self.configFileName).\(getpid()).\(UUID().uuidString).tmp"
        let temporaryDescriptor = temporaryName.withCString {
            Darwin.openat(directoryFD, $0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        }
        guard temporaryDescriptor >= 0 else { throw ConfigSaveError.writeFailed }
        var temporaryExists = true
        defer {
            if temporaryExists { _ = temporaryName.withCString { Darwin.unlinkat(directoryFD, $0, 0) } }
        }
        guard Darwin.fchmod(temporaryDescriptor, mode_t(0o600)) == 0 else {
            _ = Darwin.close(temporaryDescriptor)
            throw ConfigSaveError.writeFailed
        }

        let handle = FileHandle(fileDescriptor: temporaryDescriptor, closeOnDealloc: true)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let encoded = try encoder.encode(settings)
            guard encoded.count <= Limits.settingsFileMaxBytes else { throw ConfigSaveError.tooLarge }
            try handle.write(contentsOf: encoded)
            try handle.synchronize()
            try handle.close()
        } catch let error as ConfigSaveError {
            try? handle.close()
            throw error
        } catch {
            try? handle.close()
            throw ConfigSaveError.writeFailed
        }

        // Recheck immediately before rename; rename stays within the verified directory descriptor.
        targetInfo = stat()
        let finalStat = Self.configFileName.withCString {
            Darwin.fstatat(directoryFD, $0, &targetInfo, AT_SYMLINK_NOFOLLOW)
        }
        if finalStat == 0, Self.isSymlink(targetInfo.st_mode) { throw ConfigSaveError.symlinked }
        if finalStat != 0 && errno != ENOENT { throw ConfigSaveError.writeFailed }
        if !allowRecoveryOverwrite { try ensureExistingConfigCanBeReplaced(in: directoryFD) }
        let renameResult = temporaryName.withCString { temporary in
            Self.configFileName.withCString { target in
                Darwin.renameat(directoryFD, temporary, directoryFD, target)
            }
        }
        guard renameResult == 0 else { throw ConfigSaveError.writeFailed }
        temporaryExists = false
    }

    /// Refuses to overwrite an existing malformed, oversized, unreadable or unsupported config outside explicit Reset.
    private func ensureExistingConfigCanBeReplaced(in directoryFD: Int32) throws {
        var info = stat()
        let result = Self.configFileName.withCString {
            Darwin.fstatat(directoryFD, $0, &info, AT_SYMLINK_NOFOLLOW)
        }
        if result != 0 {
            if errno == ENOENT { return }
            throw ConfigSaveError.writeFailed
        }
        if Self.isSymlink(info.st_mode) { throw ConfigSaveError.symlinked }
        guard Self.isRegularFile(info.st_mode), info.st_size >= 0,
              info.st_size <= off_t(Limits.settingsFileMaxBytes) else { throw ConfigSaveError.writeFailed }
        let descriptor = Self.configFileName.withCString {
            Darwin.openat(directoryFD, $0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        }
        guard descriptor >= 0 else {
            if errno == ELOOP { throw ConfigSaveError.symlinked }
            throw ConfigSaveError.writeFailed
        }
        defer { _ = Darwin.close(descriptor) }
        var openedInfo = stat()
        guard Darwin.fstat(descriptor, &openedInfo) == 0,
              Self.isRegularFile(openedInfo.st_mode), openedInfo.st_size >= 0,
              openedInfo.st_size <= off_t(Limits.settingsFileMaxBytes),
              let data = Self.readBounded(descriptor, limit: Limits.settingsFileMaxBytes),
              data.count <= Limits.settingsFileMaxBytes else { throw ConfigSaveError.writeFailed }
        let settings: AppSettings
        do {
            settings = try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            throw ConfigSaveError.writeFailed
        }
        guard settings.schemaVersion == AppSettings.defaultSchemaVersion else { throw ConfigSaveError.writeFailed }
    }

    /// Removes only app-named, exact-0600 regular sibling temps from the already verified support directory.
    private static func removeStaleTemporaryFiles(
        in directoryFD: Int32,
        directoryURL: URL,
        fileManager: FileManager
    ) {
        guard let names = try? fileManager.contentsOfDirectory(atPath: directoryURL.path) else { return }
        for name in names where isAppTempName(name) && !hasLiveTempOwner(name) {
            var info = stat()
            let result = name.withCString {
                Darwin.fstatat(directoryFD, $0, &info, AT_SYMLINK_NOFOLLOW)
            }
            guard result == 0, isRegularFile(info.st_mode), info.st_mode & 0o7777 == 0o600 else { continue }
            _ = name.withCString { Darwin.unlinkat(directoryFD, $0, 0) }
        }
    }

    /// Reads at most `limit + 1` bytes so growth after the initial size check cannot cause unbounded allocation.
    private static func readBounded(_ descriptor: Int32, limit: Int) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            guard data.count <= limit - count else { return Data(repeating: 0, count: limit + 1) }
            data.append(contentsOf: buffer[0..<count])
        }
    }

    /// Tests the POSIX file-type bits without following a link.
    private static func isSymlink(_ mode: mode_t) -> Bool { mode & S_IFMT == S_IFLNK }

    /// Tests for a regular file using `lstat`/`fstatat` metadata.
    private static func isRegularFile(_ mode: mode_t) -> Bool { mode & S_IFMT == S_IFREG }

    /// Tests for a directory using `lstat`/`fstat` metadata.
    private static func isDirectory(_ mode: mode_t) -> Bool { mode & S_IFMT == S_IFDIR }

    /// Preserves an in-flight settings temp while its process is alive.
    private static func hasLiveTempOwner(_ name: String) -> Bool {
        let owner = name.dropFirst(tempPrefix.count).dropLast(tempSuffix.count).split(separator: ".", maxSplits: 1)
        guard owner.count == 2, let pid = pid_t(owner[0]), pid > 0 else { return false }
        // EPERM and any unexpected error cannot establish that the owner is gone.
        return Darwin.kill(pid, 0) == 0 || errno != ESRCH
    }

    /// Matches only config.json.<nonempty-name>.tmp with no path separators.
    private static func isAppTempName(_ name: String) -> Bool {
        name.hasPrefix(tempPrefix) && name.hasSuffix(tempSuffix) && name.count > tempPrefix.count + tempSuffix.count
    }
}
