// SaveCoordinator.swift — explicit, panel-approved session-asset saves with bounded URL transfer and atomic output.
// It owns no history; bytes are released after the panel succeeds, is canceled, or fails.
import AppKit
import Darwin
import ForgetfulChat
import UniformTypeIdentifiers

/// Sendable deferred source materialization, invoked only after a Save reservation is held.
struct FileCardSource: Sendable {
    private let loader: @Sendable () -> String

    /// Keeps immutable message data without joining or decoding its body on the UI thread.
    init(_ loader: @escaping @Sendable () -> String) { self.loader = loader }

    /// Materializes the captured source on the caller's detached task.
    func load() -> String { loader() }
}

/// Safe save failures that remain next to the asset control and never include source bodies or queries.
enum AssetSaveError: Error, LocalizedError {
    case unsupportedAsset
    case unsafeURL
    case unsafeDestination
    case writeFailed
    case tooLarge
    case sessionMemoryLimit
    case remoteFailure(String)

    /// Describes a stable local save failure without exposing private bytes or paths.
    var errorDescription: String? {
        switch self {
        case .unsupportedAsset: "This item is not available for saving."
        case .unsafeURL: "The file URL does not meet the external download policy."
        case .unsafeDestination: "Choose a regular file destination."
        case .writeFailed: "The file could not be saved. The previous file was kept."
        case .tooLarge: "The file exceeds the 32 MiB asset limit."
        case .sessionMemoryLimit: "There is not enough free session memory to prepare this file for saving."
        case .remoteFailure(let message): message
        }
    }
}

/// One save path that reads the canonical resource caps from core API facades.
private enum AssetSaveLimits {
    static let maximumBytes = ImagePart.maximumSaveBytes
    static let maximumInlineBytes = FileCardParser.maximumDecodedBytes
    static let maximumSourceBytes = FileCardParser.maximumSourceBytes
    static let maximumDownloadBytes = FileCardParser.maximumRemoteDownloadBytes
    static let maximumFileNameCharacters = FileCardParser.maximumFileNameCharacters
}

/// Presents a native Save panel only after a user action and writes approved bytes atomically.
@MainActor
final class SaveCoordinator {
    private let requestCoordinator: RequestCoordinator
    private let memoryBudget: MemoryBudget

    /// Uses the app's request coordinator so URL fetches share its ephemeral transfer and memory account.
    init(requestCoordinator: RequestCoordinator, memoryBudget: MemoryBudget) {
        self.requestCoordinator = requestCoordinator
        self.memoryBudget = memoryBudget
    }

    /// Saves a decoded image using its validated actual extension and MIME.
    func save(_ image: ImagePart, chatName: String? = nil) async throws {
        guard !image.data.isEmpty, image.data.count <= AssetSaveLimits.maximumBytes else { throw AssetSaveError.tooLarge }
        let name = chatName.map { ExportFileName.make(chatName: $0, extension: image.fileExtension) }
            ?? "generated-image.\(image.fileExtension)"
        try await presentSavePanel(data: image.data, fileName: name, mimeType: image.mimeType)
    }

    /// Saves exactly the selected text after an explicit native-panel confirmation.
    func saveText(_ text: String, chatName: String, fileExtension: String = "txt") async throws {
        guard text.utf8.count <= AssetSaveLimits.maximumBytes else { throw AssetSaveError.tooLarge }
        let reservation = try await memoryBudget.reserveSaveMaterialization(bytes: Int64(max(1, text.utf8.count)))
        do {
            try await presentSavePanel(data: Data(text.utf8),
                fileName: ExportFileName.make(chatName: chatName, extension: fileExtension), mimeType: nil)
            await memoryBudget.release(reservation)
        } catch { await memoryBudget.release(reservation); throw error }
    }

    /// Reserves the snapshot's encoding peak and saves the entire offline document without sidecar files.
    func exportChat(_ chat: Chat) async throws {
        let estimate = try ChatHTMLExporter.maximumMaterializationBytes(for: chat)
        let reservation = try await memoryBudget.reserveSaveMaterialization(bytes: estimate * 2)
        do {
            let encoding = Task.detached(priority: .utility) { try ChatHTMLExporter.data(for: chat) }
            let data = try await withTaskCancellationHandler { try await encoding.value }
                onCancel: { encoding.cancel() }
            try Task.checkCancellation()
            try await presentSavePanel(data: data,
                fileName: ExportFileName.make(chatName: chat.title, extension: "html"),
                mimeType: "text/html", maximumBytes: ChatHTMLExporter.maximumBytes)
            await memoryBudget.release(reservation)
        } catch { await memoryBudget.release(reservation); throw error }
    }

    /// Saves inline bytes or fetches an allowlisted URL only after the user clicks the card's Save button.
    func save(_ card: FileCard, sourceText: FileCardSource, permitsInsecureHTTP: Bool, originatingEndpoint: URL?, chatName: String? = nil) async throws {
        let fileName = chatName.map {
            ExportFileName.make(chatName: $0, extension: URL(fileURLWithPath: card.fileName).pathExtension)
        } ?? card.fileName
        switch card.kind {
        case .inlineSource(_, _, let mimeType):
            guard let size = card.sizeBytes, size >= 0, size <= Int64(AssetSaveLimits.maximumInlineBytes),
                  card.sourceByteCount >= 0, card.sourceByteCount <= AssetSaveLimits.maximumSourceBytes else {
                throw AssetSaveError.tooLarge
            }
            let (materializationPeak, overflow) = Int64(card.sourceByteCount).addingReportingOverflow(max(1, size))
            guard !overflow else { throw AssetSaveError.tooLarge }
            let reservation: Reservation
            do { reservation = try await memoryBudget.reserveSaveMaterialization(bytes: max(1, materializationPeak)) }
            catch let error as BudgetError { throw Self.saveBudgetError(error) }
            do {
                try Task.checkCancellation()
                let materialization = Task.detached(priority: .utility) {
                    try Task.checkCancellation()
                    let selectedSource = sourceText.load()
                    try Task.checkCancellation()
                    return try FileCardParser.decodeInline(card, from: selectedSource)
                }
                let data = try await withTaskCancellationHandler {
                    try await materialization.value
                } onCancel: {
                    materialization.cancel()
                }
                try Task.checkCancellation()
                try await presentSavePanel(data: data, fileName: fileName, mimeType: mimeType)
                await memoryBudget.release(reservation)
            } catch {
                await memoryBudget.release(reservation)
                if error is FileCardDecodeError { throw AssetSaveError.unsupportedAsset }
                throw error
            }
        case .remote(let url):
            try Self.validateRemoteURL(url, permitsInsecureHTTP: permitsInsecureHTTP, originatingEndpoint: originatingEndpoint)
            let fetched: SaveAssetResult
            do {
                fetched = try await requestCoordinator.fetchAssetForSave(
                    url: url,
                    maxBytes: AssetSaveLimits.maximumDownloadBytes,
                    originatingEndpoint: originatingEndpoint
                )
            } catch let error as SaveAssetError {
                throw AssetSaveError.remoteFailure(error.notice.message)
            } catch let error as BudgetError {
                throw Self.saveBudgetError(error)
            }
            do {
                try await presentSavePanel(data: fetched.bytes, fileName: fileName, mimeType: fetched.contentType)
                await requestCoordinator.releaseAssetForSave(fetched)
            } catch {
                await requestCoordinator.releaseAssetForSave(fetched)
                throw error
            }
        case .invalid:
            throw AssetSaveError.unsupportedAsset
        }
    }

    /// Validates URL structure and transport opt-in before handing it to the isolated asset fetcher.
    private static func validateRemoteURL(_ url: URL, permitsInsecureHTTP: Bool, originatingEndpoint: URL?) throws {
        guard RequestCoordinator.isValidSaveAssetURL(
            url, originatingEndpoint: originatingEndpoint, permitsInsecureHTTP: permitsInsecureHTTP
        ) else { throw AssetSaveError.unsafeURL }
    }

    /// Maps shared-memory admission errors to a bounded local explanation.
    private static func saveBudgetError(_ error: BudgetError) -> AssetSaveError {
        switch error {
        case .overBudget: .sessionMemoryLimit
        case .invalidReservation, .overReservation: .tooLarge
        }
    }

    /// Opens NSSavePanel after the explicit action and writes only the selected destination.
    private func presentSavePanel(data: Data, fileName: String, mimeType: String?, maximumBytes: Int = AssetSaveLimits.maximumBytes) async throws {
        guard data.count <= maximumBytes else { throw AssetSaveError.tooLarge }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Self.safePanelName(fileName)
        panel.canCreateDirectories = false
        panel.isExtensionHidden = false
        let fileExtension = URL(fileURLWithPath: fileName).pathExtension
        let mimeTypeValue = mimeType.flatMap { UTType(mimeType: $0) }
        if !fileExtension.isEmpty {
            panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? mimeTypeValue ?? .data]
        } else if let mimeTypeValue {
            panel.allowedContentTypes = [mimeTypeValue]
        }

        let response = await withCheckedContinuation { continuation in
            if let viewer = ImagePreviewController.shared.window, viewer.isVisible {
                panel.beginSheetModal(for: viewer) { response in
                    viewer.makeKeyAndOrderFront(nil)
                    continuation.resume(returning: response)
                }
            } else {
                panel.begin { continuation.resume(returning: $0) }
            }
        }
        guard response == .OK, let destination = panel.url else { throw CancellationError() }
        try AtomicAssetWriter.write(data, to: destination, maximumBytes: maximumBytes)
    }

    /// Removes path separators and control characters before placing a suggested name in the native panel.
    private static func safePanelName(_ source: String) -> String {
        let base = source.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        let safe = String(base.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return safe.isEmpty || safe == "." || safe == ".." ? "download.bin" : String(safe.prefix(AssetSaveLimits.maximumFileNameCharacters))
    }
}

/// Writes one explicitly chosen asset to a same-directory 0600 temporary file before atomic replacement.
enum AtomicAssetWriter {
    /// Commits complete bounded bytes with descriptor-relative operations and removes any failed sibling temp.
    static func write(_ data: Data, to destination: URL, maximumBytes: Int = ImagePart.maximumSaveBytes) throws {
        guard destination.isFileURL, !destination.lastPathComponent.isEmpty else { throw AssetSaveError.unsafeDestination }
        guard maximumBytes > 0, maximumBytes <= ChatHTMLExporter.maximumBytes,
              data.count <= maximumBytes else { throw AssetSaveError.tooLarge }
        let directoryFD = open(destination.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard directoryFD >= 0 else { throw AssetSaveError.unsafeDestination }
        defer { _ = close(directoryFD) }
        var directoryInfo = stat()
        guard fstat(directoryFD, &directoryInfo) == 0, (directoryInfo.st_mode & S_IFMT) == S_IFDIR else {
            throw AssetSaveError.unsafeDestination
        }

        let targetName = destination.lastPathComponent
        var targetInfo = stat()
        let targetStatus = fstatat(directoryFD, targetName, &targetInfo, AT_SYMLINK_NOFOLLOW)
        if targetStatus == 0 {
            guard (targetInfo.st_mode & S_IFMT) == S_IFREG else { throw AssetSaveError.unsafeDestination }
        } else if errno != ENOENT {
            throw AssetSaveError.unsafeDestination
        }

        let tempName = ".forgetfulchat-save-\(UUID().uuidString).tmp"
        let fileFD = openat(
            directoryFD, tempName,
            O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
            mode_t(S_IRUSR | S_IWUSR)
        )
        guard fileFD >= 0 else { throw AssetSaveError.writeFailed }
        var shouldRemoveTemp = true
        var isOpen = true
        defer {
            if isOpen { _ = close(fileFD) }
            if shouldRemoveTemp { _ = unlinkat(directoryFD, tempName, 0) }
        }

        try writeAll(data, to: fileFD)
        guard fsync(fileFD) == 0 else { throw AssetSaveError.writeFailed }
        guard close(fileFD) == 0 else { isOpen = false; throw AssetSaveError.writeFailed }
        isOpen = false

        // Recheck the target at commit time; rename replaces a symlink itself and never follows it.
        targetInfo = stat()
        let finalStatus = fstatat(directoryFD, targetName, &targetInfo, AT_SYMLINK_NOFOLLOW)
        if finalStatus == 0 {
            guard (targetInfo.st_mode & S_IFMT) == S_IFREG else { throw AssetSaveError.unsafeDestination }
        } else if errno != ENOENT {
            throw AssetSaveError.unsafeDestination
        }
        guard renameat(directoryFD, tempName, directoryFD, targetName) == 0 else { throw AssetSaveError.writeFailed }
        shouldRemoveTemp = false
        _ = fsync(directoryFD)
    }

    /// Handles short writes and interruption without allocating a second copy of the asset.
    private static func writeAll(_ data: Data, to descriptor: Int32) throws {
        try data.withUnsafeBytes { buffer in
            guard let baseAddress = buffer.baseAddress else {
                if data.isEmpty { return }
                throw AssetSaveError.writeFailed
            }
            var written = 0
            while written < buffer.count {
                let result = Darwin.write(descriptor, baseAddress.advanced(by: written), buffer.count - written)
                if result < 0, errno == EINTR { continue }
                guard result > 0 else { throw AssetSaveError.writeFailed }
                written += result
            }
        }
    }
}

/// Chooses a safe conventional extension for exact source saves without executing generated content.
enum CodeBlockFile {
    /// Recognizes SVG content even when the model labels it XML or omits its language.
    static func fileExtension(language: String?, source: String) -> String {
        if source.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500).contains("<svg") { return "svg" }
        let name = (language ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let aliases = ["python":"py", "javascript":"js", "typescript":"ts", "shell":"sh", "bash":"sh", "c++":"cpp", "c#":"cs", "markdown":"md", "yml":"yaml", "rust":"rs", "ruby":"rb", "kotlin":"kt", "plaintext":"txt", "csharp":"cs"]
        let value = aliases[name] ?? name
        return ["svg","xml","html","css","js","ts","py","swift","json","csv","yaml","sh","sql","md","c","cpp","cs","java","rs","go","rb","kt","php","jsx","tsx","txt"].contains(value) ? value : "txt"
    }
}
