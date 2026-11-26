// ConfigurationCommand.swift — offline, agent-discoverable settings commands sharing the app's JSON and validator.
// Never probes providers or reads session content. Import requires the GUI app to be closed.
import AppKit
import Darwin
import ForgetfulChat
import Foundation

/// Small explicit-file CLI; errors exclude settings payloads and credentials.
@main
struct ConfigurationCommand {
    /// Prints help or runs one command, returning a nonzero exit for invalid input or a refused write.
    static func main() async {
        do { try await run(Array(CommandLine.arguments.dropFirst())) }
        catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            Darwin.exit(1)
        }
    }

    /// Uses optional isolated storage for fixtures; ordinary invocations use the same repository as the app.
    private static func run(_ arguments: [String]) async throws {
        var args = arguments
        var directory: URL?
        if args.first == "--config-dir" {
            guard args.count >= 3 else { throw failure("--config-dir requires a directory and command.") }
            directory = URL(fileURLWithPath: args[1], isDirectory: true)
            args.removeFirst(2)
        }
        let command = args.first ?? "help"
        if ["help", "--help", "-h"].contains(command) {
            print("""
            ForgetfulChatConfig — complete settings JSON; no network requests.
            Usage: ForgetfulChatConfig [--config-dir DIRECTORY] COMMAND [FILE]
              template FILE   Write credential-free first-launch settings.
              export FILE     Export complete saved settings, INCLUDING CREDENTIALS.
              validate FILE   Validate without writing or contacting providers.
              import FILE     Atomically REPLACE all settings; quit ForgetfulChat first.
            Default config: ~/Library/Application Support/ForgetfulChat/config.json
            JSON: export/template provides every field; schemaVersion must be supported.
            Providers: providers (chat), imageProvider + additionalImageProviders (images),
            audioProviders (kind tts/stt). Keep UUID identities unique and default IDs valid.
            Models, endpoints, auth, paths, parameters and prompts are editable JSON.
            Use auth.mode none/bearer/header; secret is a plaintext credential.
            Import does not merge or restore presets. Reopen the app to use the result.
            Unknown JSON keys are ignored; use the template's exact field names.
            Files are bounded and validated; exports are private mode 0600. No chats exported.
            """)
            return
        }
        guard args.count == 2, ["template", "export", "validate", "import"].contains(command) else {
            throw failure("Expected template/export/validate/import and one file path. Use --help.")
        }
        let file = URL(fileURLWithPath: args[1])
        let repository = FileConfigRepository(supportDirectory: directory)
        switch command {
        case "template":
            try SettingsTransfer.write(LocalProviderPresets.settings, to: file)
        case "export":
            let settings: AppSettings
            switch repository.load() {
            case .absent: settings = LocalProviderPresets.settings
            case .loaded(let loaded): settings = loaded
            case .recovery: throw failure("Saved settings need external repair; export refused.")
            }
            try SettingsTransfer.write(settings, to: file)
        case "validate":
            _ = try SettingsTransfer.read(from: file)
            print("Settings valid.")
        case "import":
            let running = await MainActor.run {
                NSWorkspace.shared.runningApplications.contains {
                    $0.executableURL?.lastPathComponent == "ForgetfulChatApp"
                }
            }
            guard !running else { throw failure("Quit ForgetfulChat before importing settings.") }
            let settings = try SettingsTransfer.read(from: file)
            try await repository.save(settings)
            print("Settings replaced. Reopen ForgetfulChat.")
        default: break
        }
    }

    /// Creates a fixed actionable error without embedding input, endpoint or credential values.
    private static func failure(_ message: String) -> NSError {
        NSError(domain: "ForgetfulChatConfig", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
