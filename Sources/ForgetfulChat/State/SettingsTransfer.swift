// SettingsTransfer.swift — bounded, validated JSON interchange for explicit settings saves and agent configuration.
// This boundary accepts settings only; it never reads or serializes session content.
import Darwin
import Foundation

/// Shared JSON format and safe regular-file access for UI and command-line configuration.
public enum SettingsTransfer {
    /// Decodes the supported schema and validates references, ranges, identities and transport fields before adoption.
    public static func decode(_ data: Data) throws -> AppSettings {
        guard data.count <= Limits.settingsFileMaxBytes else { throw ConfigSaveError.tooLarge }
        let settings: AppSettings
        do { settings = try JSONDecoder().decode(AppSettings.self, from: data) }
        catch { throw ConfigSaveError.validation("Invalid settings JSON. Export a template with the current app version.") }
        let issues = ConfigValidator.validateSettings(settings)
        guard issues.isEmpty else { throw ConfigSaveError.validation(issues.joined(separator: "\n")) }
        return settings
    }

    /// Encodes a complete validated configuration, including credentials, within the settings byte cap.
    public static func encode(_ settings: AppSettings) throws -> Data {
        let issues = ConfigValidator.validateSettings(settings)
        guard issues.isEmpty else { throw ConfigSaveError.validation(issues.joined(separator: "\n")) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(settings)
        guard data.count <= Limits.settingsFileMaxBytes else { throw ConfigSaveError.tooLarge }
        return data
    }

    /// Reads a bounded regular file without following symlinks or blocking on FIFOs and devices.
    public static func read(from url: URL) throws -> AppSettings {
        guard url.isFileURL else { throw ConfigSaveError.writeFailed }
        let descriptor = url.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) }
        guard descriptor >= 0 else { throw ConfigSaveError.validation("Cannot open settings as a regular file.") }
        defer { _ = Darwin.close(descriptor) }
        var info = stat()
        guard Darwin.fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size >= 0 else { throw ConfigSaveError.validation("Settings must be a regular file.") }
        guard info.st_size <= Limits.settingsFileMaxBytes else { throw ConfigSaveError.tooLarge }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                throw ConfigSaveError.validation("Could not read the settings file.")
            }
            guard data.count <= Limits.settingsFileMaxBytes - count else { throw ConfigSaveError.tooLarge }
            data.append(contentsOf: buffer.prefix(count))
        }
        return try decode(data)
    }

    /// Atomically exports to a chosen file using a fresh 0600 sibling, refusing nonregular existing targets.
    public static func write(_ settings: AppSettings, to url: URL) throws {
        let data = try encode(settings)
        guard url.isFileURL else { throw ConfigSaveError.writeFailed }
        let parent = url.deletingLastPathComponent()
        let temporary = parent.appendingPathComponent(".forgetfulchat-export-\(UUID().uuidString).tmp")
        let descriptor = temporary.path.withCString {
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        }
        guard descriptor >= 0 else { throw ConfigSaveError.writeFailed }
        defer { _ = temporary.path.withCString { Darwin.unlink($0) } }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            guard Darwin.fchmod(descriptor, mode_t(0o600)) == 0 else { throw ConfigSaveError.writeFailed }
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            var info = stat()
            let existing = url.path.withCString { Darwin.lstat($0, &info) }
            guard (existing == 0 && info.st_mode & S_IFMT == S_IFREG) || (existing != 0 && errno == ENOENT) else {
                throw ConfigSaveError.writeFailed
            }
            let renamed = temporary.path.withCString { source in
                url.path.withCString { target in Darwin.rename(source, target) }
            }
            guard renamed == 0 else { throw ConfigSaveError.writeFailed }
        } catch {
            try? handle.close()
            throw ConfigSaveError.writeFailed
        }
    }
}
