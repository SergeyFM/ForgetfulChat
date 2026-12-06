// RequestBuilderTests.swift — deterministic tests for pure chat/image payload serialization.
import Foundation
import Testing
@testable import ForgetfulChat

/// Exercises the visible request contract without invoking transport or persistence.
struct RequestBuilderTests {
    /// Verifies system prompt precedence, explicit suppression and provider defaults.
    @Test func testSystemOverrideAndProviderDefault() throws {
        var provider = Self.provider()
        provider.systemPrompt = "provider system"
        let builder = RequestBuilder()
        let (chat, settings) = Self.chat(provider: provider, systemOverride: "chat system")
        let overridden = try builder.buildChatRequest(chat: chat, provider: provider, settings: settings)
        #expect(Self.messageRoles(overridden) == ["system"])
        #expect(Self.messageContent(overridden, at: 0) == .string("chat system"))

        let (suppressedChat, suppressedSettings) = Self.chat(provider: provider, systemOverride: "")
        let suppressed = try builder.buildChatRequest(chat: suppressedChat, provider: provider, settings: suppressedSettings)
        #expect(Self.messageRoles(suppressed).isEmpty)

        let (defaultChat, defaultSettings) = Self.chat(provider: provider, systemOverride: nil)
        let defaulted = try builder.buildChatRequest(chat: defaultChat, provider: provider, settings: defaultSettings)
        #expect(Self.messageContent(defaulted, at: 0) == .string("provider system"))
    }

    /// Verifies retained user context and excludes incomplete, thought-only and image-kind assistant turns.
    @Test func testContextFilteringKeepsUsersAndOnlyCompletedAnswers() throws {
        let provider = Self.provider()
        let (baseChat, settings) = Self.chat(provider: provider)
        var chat = baseChat
        chat.messages = [
            Self.message(.user, "before stopped"),
            Self.message(.assistant, "stopped partial", state: .stopped),
            Self.message(.user, "before failed"),
            Self.message(.assistant, "failed partial", state: .failed),
            Self.message(.user, "after failed"),
            Self.message(.assistant, "", thought: "private thought"),
            Self.message(.user, "image prompt", imagePrompt: "hidden image prompt"),
            Self.message(.assistant, "image result", imagePrompt: "hidden image result"),
            Self.message(.assistant, "completed answer", thought: "completed reasoning must not be replayed")
        ]
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        #expect(Self.messageRoles(snapshot) == ["user", "user", "user", "assistant"])
        #expect(Self.messageContent(snapshot, at: 0) == .string("before stopped"))
        #expect(Self.messageContent(snapshot, at: 1) == .string("before failed"))
        #expect(Self.messageContent(snapshot, at: 2) == .string("after failed"))
        #expect(Self.messageContent(snapshot, at: 3) == .string("completed answer"))
    }

    /// Verifies plain strings, image-part arrays, data URLs and omission of empty image text.
    @Test func testStringAndImageArrayContent() throws {
        let provider = Self.provider(vision: .unknown)
        let (baseChat, settings) = Self.chat(provider: provider)
        var chat = baseChat
        chat.messages = [
            Self.message(.user, "typed text"),
            Self.message(.user, "caption", attachments: [
                Self.attachment(.image(fileName: "picture.png", bytes: Data([0, 1, 255]), mime: "image/png"))
            ]),
            Self.message(.user, "", attachments: [
                Self.attachment(.image(fileName: "only.webp", bytes: Data([2, 3]), mime: "image/webp"))
            ])
        ]
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        #expect(Self.messageContent(snapshot, at: 0) == .string("typed text"))
        guard case .array(let parts)? = Self.messageContent(snapshot, at: 1) else {
            Issue.record("Expected mixed image content parts")
            return
        }
        #expect(parts.count == 2)
        #expect(parts[0] == .object(["type": .string("text"), "text": .string("caption")]))
        #expect(parts[1] == .object([
            "type": .string("image_url"),
            "image_url": .object(["url": .string("data:image/png;base64,AAH/")])
        ]))
        guard case .array(let imageOnly)? = Self.messageContent(snapshot, at: 2) else {
            Issue.record("Expected image-only array content")
            return
        }
        #expect(imageOnly.count == 1)
        #expect(imageOnly[0] == .object([
            "type": .string("image_url"),
            "image_url": .object(["url": .string("data:image/webp;base64,AgM=")])
        ]))
    }

    /// Verifies fence selection exceeds embedded backtick runs and truncation stays visible.
    @Test func testTextAttachmentFenceAndTruncationNote() throws {
        let provider = Self.provider()
        let (baseChat, settings) = Self.chat(provider: provider)
        var chat = baseChat
        chat.messages = [Self.message(.user, "", attachments: [
            Self.attachment(.text(fileName: "folder/code.md", text: "one\n```\ntwo", truncated: true))
        ])]
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        guard case .string(let content)? = Self.messageContent(snapshot, at: 0) else {
            Issue.record("Expected a string user content")
            return
        }
        #expect(content.contains("File: code.md\n````\none\n```\ntwo\n````"))
        #expect(content.contains("[Text truncated at the configured attachment limit.]"))
    }

    /// Verifies binary base64 blocks and exact oversized attachment size notes.
    @Test func testBinaryBlockAndOversizedNote() throws {
        let provider = Self.provider()
        let (baseChat, settings) = Self.chat(provider: provider)
        var chat = baseChat
        chat.messages = [Self.message(.user, "typed", attachments: [
            Self.attachment(.binary(fileName: "small.bin", base64: "AP8=")),
            Self.attachment(.note(fileName: "large.dat", sizeBytes: 2_345_678))
        ])]
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        guard case .string(let content)? = Self.messageContent(snapshot, at: 0) else {
            Issue.record("Expected a string user content")
            return
        }
        #expect(content.contains("File: small.bin\n```base64\nAP8=\n```"))
        #expect(content.contains("File: large.dat (2345678 bytes; too large to include)"))
        #expect(content.hasPrefix("typed\n\n"))
    }

    /// Sends image parts even when legacy capability metadata says unsupported; the provider reports incompatibility.
    @Test func testVisionMetadataDoesNotBlockImages() throws {
        var unsupportedProvider = Self.provider(vision: .unsupported)
        unsupportedProvider.models[0].chat = .unsupported
        var legacyOverride = ModelOverride.empty
        legacyOverride.capabilities = ModelCapabilities(chat: .unsupported, vision: .unsupported, imageGeneration: .unsupported)
        unsupportedProvider.modelOverrides[unsupportedProvider.models[0].id] = legacyOverride
        let (baseChat, _) = Self.chat(provider: unsupportedProvider)
        var chat = baseChat
        chat.messages = [Self.message(.user, "", attachments: [
            Self.attachment(.image(fileName: "photo.jpg", bytes: Data([1]), mime: "image/jpeg"))
        ])]
        var settings = AppSettings.initial
        settings.providers = [unsupportedProvider]
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: unsupportedProvider, settings: settings)
        let body = String(decoding: try RequestBuilder().encode(snapshot.body), as: UTF8.self)
        #expect(body.contains("image_url"))
        guard case .array(let parts)? = Self.messageContent(snapshot, at: 0) else {
            Issue.record("Image content was not preserved"); return
        }
        #expect(parts.contains(.object(["type": .string("image_url"),
            "image_url": .object(["url": .string("data:image/jpeg;base64,AQ==")])])))

        let unknownProvider = Self.provider(vision: .unknown)
        let (unknownChat, unknownSettings) = Self.chat(provider: unknownProvider, messages: chat.messages)
        #expect(throws: Never.self) {
            try RequestBuilder().buildChatRequest(chat: unknownChat, provider: unknownProvider, settings: unknownSettings)
        }
    }

    /// Verifies typed, override and extra-JSON precedence plus omission and stop handling.
    @Test func testParameterPrecedenceStopAndOmission() throws {
        var provider = Self.provider()
        provider.parameters.temperature = 0.4
        provider.parameters.topP = 0.6
        provider.parameters.seed = 7
        provider.parameters.stop = ["typed-stop"]
        provider.parameters.extraJSON = #"{"temperature":0.9,"stop":"provider-extra","provider_flag":true}"#
        var override = ModelOverride.empty
        override.temperature = 0.7
        override.topP = 0.8
        override.extraJSON = #"{"temperature":1.1,"stop":["override-extra"],"custom_flag":"kept"}"#
        override.stop = ["override-typed"]
        override.omittedParameterNames = ["seed", "custom_flag"]
        provider.modelOverrides["synthetic-chat-model"] = override
        let (chat, settings) = Self.chat(provider: provider)
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        #expect(snapshot.body["temperature"] == .number(1.1))
        #expect(snapshot.body["top_p"] == .number(0.8))
        #expect(snapshot.body["stop"] == .array([.string("override-extra")]))
        #expect(snapshot.body["provider_flag"] == .bool(true))
        #expect(snapshot.body["custom_flag"] == nil)
        #expect(snapshot.body["seed"] == nil)
    }

    /// Verifies post-omission conflicts fail when both output-limit names survive.
    @Test func testBothOutputLimitsFail() throws {
        var provider = Self.provider()
        provider.parameters.outputLimitName = .maxTokens
        provider.parameters.outputLimitValue = 100
        var override = ModelOverride.empty
        override.extraJSON = #"{"max_completion_tokens":200}"#
        provider.modelOverrides["synthetic-chat-model"] = override
        let (chat, settings) = Self.chat(provider: provider)
        #expect(throws: RequestBuildError.self) {
            try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        }
    }

    /// Verifies the fixed model, stream and n fields in every chat body.
    @Test func testFixedModelStreamAndChoiceCount() throws {
        let provider = Self.provider()
        let (chat, settings) = Self.chat(provider: provider)
        let snapshot = try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        #expect(snapshot.body["model"] == .string("synthetic-chat-model"))
        #expect(snapshot.body["stream"] == .bool(true))
        #expect(snapshot.body["n"] == .number(1))
    }

    /// Verifies JSON escaping/base64 expansion is rejected at the encoded 10 MiB boundary.
    @Test func testEncodedRequestBodyLimit() throws {
        let provider = Self.provider()
        let (baseChat, settings) = Self.chat(provider: provider)
        var chat = baseChat
        chat.messages = [Self.message(.user, "", attachments: [
            Self.attachment(.text(fileName: "large.txt", text: String(repeating: "x", count: Limits.requestBodyMaxBytes + 1_024), truncated: false))
        ])]
        #expect(throws: RequestBuildError.self) {
            try RequestBuilder().buildChatRequest(chat: chat, provider: provider, settings: settings)
        }
    }

    /// Verifies image body options, fresh configured seeds, JSON Accept and prompt-only serialization.
    @Test func testImageRequestBodyAndAccept() throws {
        var image = ImageProviderConfig()
        image.baseURL = "https://images.example.invalid/v1"
        image.modelID = "synthetic-image-model"
        image.defaultSize = nil
        image.responseFormat = .b64json
        image.extraJSON = #"{"quality":"high","seed":12}"#
        image.customHeaders = [CustomHeader(name: "accept", value: "text/event-stream")]
        var settings = AppSettings.initial
        settings.imageProvider = image
        let snapshot = try RequestBuilder().buildImageRequest(
            chatID: UUID(), prompt: "  synthetic prompt  ", size: nil, imageProvider: image, settings: settings
        )
        #expect(snapshot.body["model"] == .string("synthetic-image-model"))
        #expect(snapshot.body["prompt"] == .string("  synthetic prompt  "))
        #expect(snapshot.body["n"] == .number(1))
        #expect(snapshot.body["size"] == nil)
        #expect(snapshot.body["response_format"] == .string("b64_json"))
        #expect(snapshot.body["quality"] == .string("high"))
        guard case .number(let seed) = snapshot.body["seed"] else {
            Issue.record("An explicitly supported image seed must be refreshed")
            return
        }
        #expect(seed != 12 && seed >= 0 && seed <= Double(Int32.max))
        #expect(snapshot.headers.filter { $0.key.caseInsensitiveCompare("Accept") == .orderedSame }.count == 1)
        #expect(snapshot.headers["Accept"] == "application/json")
        #expect(snapshot.operationPath == image.imagePath)
    }

    /// Applies the captured default or requested OpenAI-compatible size after additional JSON parameters.
    @Test func testImageResolutionOverrideAndProviderDefault() throws {
        var image = ImageProviderConfig()
        image.baseURL = "https://images.example.invalid/v1"
        image.modelID = "synthetic-image-model"
        image.defaultSize = "1024x768"
        image.resolutionStep = 16
        image.maximumResolution = "1024x768"
        image.extraJSON = #"{"quality":"high","size":"512x512","width":256,"height":256}"#
        var settings = AppSettings.initial
        settings.imageProvider = image

        let custom = try RequestBuilder().buildImageRequest(
            chatID: UUID(), prompt: "synthetic wide image", size: "1024x512", imageProvider: image, settings: settings
        )
        #expect(custom.body["size"] == .string("1024x512"))
        #expect(custom.body["width"] == nil && custom.body["height"] == nil)
        #expect(custom.body["quality"] == .string("high"))

        image.defaultSize = nil
        settings.imageProvider = image
        let providerDefault = try RequestBuilder().buildImageRequest(
            chatID: UUID(), prompt: "synthetic provider-default image", size: nil, imageProvider: image, settings: settings
        )
        #expect(providerDefault.body["size"] == nil)
        #expect(providerDefault.body["width"] == nil && providerDefault.body["height"] == nil)

        #expect(throws: RequestBuildError.self) {
            try RequestBuilder().buildImageRequest(
                chatID: UUID(), prompt: "invalid step", size: "1025x512", imageProvider: image, settings: settings
            )
        }
        #expect(throws: RequestBuildError.self) {
            try RequestBuilder().buildImageRequest(
                chatID: UUID(), prompt: "above maximum", size: "1024x784", imageProvider: image, settings: settings
            )
        }
    }

    /// Omits Stable Diffusion dimensions for provider defaults and encodes bounded custom dimensions as width and height.
    @Test func testStableDiffusionResolutionOverrideAndProviderDefault() throws {
        var image = LocalProviderPresets.image
        image.defaultSize = nil
        var settings = AppSettings.initial
        settings.imageProvider = image

        let providerDefault = try RequestBuilder().buildImageRequest(
            chatID: UUID(), prompt: "synthetic default image", size: nil, imageProvider: image, settings: settings
        )
        #expect(providerDefault.body["width"] == nil && providerDefault.body["height"] == nil)

        let custom = try RequestBuilder().buildImageRequest(
            chatID: UUID(), prompt: "synthetic wide image", size: "1024x512", imageProvider: image, settings: settings
        )
        #expect(custom.body["width"] == .number(1024))
        #expect(custom.body["height"] == .number(512))
        #expect(custom.imageResolutionPolicy == ImageResolutionPolicy(provider: image))

        #expect(throws: RequestBuildError.self) {
            try RequestBuilder().buildImageRequest(
                chatID: UUID(), prompt: "invalid increment", size: "1026x512", imageProvider: image, settings: settings
            )
        }
    }

    /// Creates a minimal valid synthetic provider for serializer tests.
    private static func provider(vision: Capability = .supported) -> ProviderConfig {
        var provider = ProviderConfig(baseURL: "https://api.example.invalid/v1")
        provider.models = [ModelEntry(id: "synthetic-chat-model", chat: .unknown, vision: vision)]
        return provider
    }

    /// Creates a chat and committed settings pair sharing the supplied provider.
    private static func chat(
        provider: ProviderConfig,
        systemOverride: String? = nil,
        messages: [Message] = []
    ) -> (Chat, AppSettings) {
        let chat = Chat(
            id: UUID(), title: "Synthetic", manuallyNamed: false, providerID: provider.id,
            modelID: "synthetic-chat-model", systemOverride: systemOverride, messages: messages,
            draft: ComposerState(text: "", attachments: [], rejections: [])
        )
        var settings = AppSettings.initial
        settings.providers = [provider]
        return (chat, settings)
    }

    /// Creates a message with optional thought text, state, image-kind tag and attachments.
    private static func message(
        _ role: Role,
        _ text: String,
        state: MessageState = .completed,
        thought: String? = nil,
        imagePrompt: String? = nil,
        attachments: [ForgetfulChat.Attachment] = []
    ) -> Message {
        var parts: [MessagePart] = []
        if let thought { parts.append(.thought(thought)) }
        if !text.isEmpty { parts.append(.answer(text)) }
        return Message(
            id: UUID(), role: role, parts: parts, state: state, imagePrompt: imagePrompt,
            requestSnapshot: nil, attachments: attachments
        )
    }

    /// Creates one attachment wrapper for a synthetic attachment kind.
    private static func attachment(_ kind: AttachmentKind) -> ForgetfulChat.Attachment {
        ForgetfulChat.Attachment(id: UUID(), kind: kind, reservedBytes: 0)
    }

    /// Extracts message role strings from a request snapshot.
    private static func messageRoles(_ snapshot: RequestSnapshot) -> [String] {
        guard case .array(let messages)? = snapshot.body["messages"] else { return [] }
        return messages.compactMap { item in
            guard case .object(let fields) = item, case .string(let role)? = fields["role"] else { return nil }
            return role
        }
    }

    /// Extracts the content value at an index from a snapshot's message list.
    private static func messageContent(_ snapshot: RequestSnapshot, at index: Int) -> JSONValue? {
        guard case .array(let messages)? = snapshot.body["messages"], messages.indices.contains(index),
              case .object(let fields) = messages[index] else { return nil }
        return fields["content"]
    }
}
