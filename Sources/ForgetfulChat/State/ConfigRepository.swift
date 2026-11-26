// ConfigRepository.swift — settings-only persistence contract (SPEC §8/§9,
// CFG-01/04, PRIV-01). One of exactly two app-controlled write capabilities
// (the other is SaveCoordinator); session content never passes through it.
//
// File layout (FileConfigRepository, separate file):
//   ~/Library/Application Support/ForgetfulChat/   (mode 0700, created on Save)
//   .../config.json                                (mode 0600)
// Absence means defaults and creates no file. A malformed config is never
// overwritten, backed up or copied into logs; the app starts with networking
// disabled plus a recovery notice. Symlinks at the directory or file are
// refused so secret writes cannot be redirected.
import Foundation

/// Launch-time load outcome. Networking stays disabled until `.loaded`
/// (or the user explicitly resets) — SPEC §8.
public enum ConfigLoadState: Sendable {
    /// No file exists: run with defaults; nothing is written yet.
    case absent
    /// Valid v1 settings; the in-memory committed settings update to this.
    case loaded(AppSettings)
    /// Broken file: retain on disk, show the Settings recovery notice.
    case recovery(ConfigProblem)
}

/// Why a config file could not be adopted (recovery notice content).
public enum ConfigProblem: Sendable, Equatable {
    case malformedJSON
    case invalidSettings
    case oversized
    case unknownSchemaVersion(Int)
    case unreadable
    case symlinked
}

/// Terminal failures of a save/reset (previous good file stays intact).
enum ConfigSaveError: Error, Sendable, Equatable {
    /// Defensive: the draft should have been validated before Save.
    case validation(String)
    /// I/O failure of the atomic write; temp file removed.
    case writeFailed
    /// A symlink appeared at the directory or file path.
    case symlinked
    /// Encoded settings exceeded Limits.settingsFileMaxBytes.
    case tooLarge
}

/// Settings-only persistence. Save is serialized internally; a failed save
/// retains the last good config so the draft can be corrected.
public protocol ConfigRepository: Sendable {
    /// Launch-time load. Read-only: never creates, writes, backs up or
    /// copies the config file. Absent file ⇒ `.absent`.
    func load() -> ConfigLoadState
    /// Atomically commits a fully validated draft: sibling temp created
    /// 0600, written, flushed, renamed over the target, then the in-memory
    /// committed settings update. The support directory is created 0700 if
    /// missing. On any failure the previous file is intact and any temp is
    /// removed.
    func save(_ settings: AppSettings) async throws
    /// Explicit user-confirmed "Reset Settings" (SPEC §8): replaces the
    /// (possibly broken) file with defaults through the same atomic path.
    func resetToDefaults() async throws
    /// PRIV-05: on the next launch after a force quit, remove only stale
    /// app-owned settings temp files inside the verified support directory.
    /// Never touches user files or anything outside the support directory.
    func cleanStaleTempFiles()
}
