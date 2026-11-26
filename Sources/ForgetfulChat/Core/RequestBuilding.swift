// RequestBuilding.swift — pure request-serialization contract
// (SPEC §7, Request serialization; R-04/R-07/R-10).
//
// Pure functions over in-memory state: no network, filesystem or UI side
// effects, deterministic and fully unit-testable. ChatsStore (MainActor)
// calls it at Send / Retry / Regenerate time and stores the resulting
// snapshot on the assistant message (Message.requestSnapshot). Any thrown
// failure is local: the draft is untouched and no request is made.
import Foundation

/// Builds fully resolved request payloads from chat state plus committed
/// provider settings. Failures are local validation/limit errors
/// (ConfigError family); they never consume the draft.
public protocol RequestBuilding: Sendable {
    /// Chat request (SPEC.md §7 steps 1–7): global plus scoped system
    /// instructions (chat override → provider default; explicit "" suppresses
    /// only the provider default), retained context turns (chat-kind, completed
    /// assistants only; image turns, stopped/failed partials, thoughts and file
    /// cards excluded), string vs image-part content, attachment blocks with
    /// fence selection and truncation notes, advisory capability metadata,
    /// parameter precedence
    /// (provider defaults → model overrides → extra JSON → explicit UI
    /// values), omitted-parameter removal, fixed model/stream/n, and the
    /// 10 MiB encoded-body cap enforced before returning.
    func buildChatRequest(chat: Chat, provider: ProviderConfig, settings: AppSettings) throws -> RequestSnapshot

    /// Image request against the chat's selected image profile (R-07): selected
    /// model, the composer prompt only (never chat history/attachments),
    /// n:1, optional size (nil when the provider requests omission) and
    /// response_format per ImageResponseFormat, plus image extra JSON.
    /// The snapshot's baseURL/operationPath identify the images operation;
    /// `chatID` is the owning chat for state routing.
    func buildImageRequest(chatID: UUID, prompt: String, size: String?, imageProvider: ImageProviderConfig, settings: AppSettings) throws -> RequestSnapshot
}
