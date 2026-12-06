// LocalProviderPresets.swift — credential-free loopback provider templates and bounded Stable Diffusion parameters.
// The app supplements missing presets at startup or explicitly in Settings; no network or settings write occurs here.
import Foundation

/// Supplies the local providers requested for UAT while preserving existing user configuration.
public enum LocalProviderPresets {
    /// Stable identity for the bundled local chat provider.
    public static let chatID = UUID(uuidString: "B5353DC2-49E7-419A-A001-000000000001")!
    /// Stable identity for the bundled local image provider.
    public static let imageID = UUID(uuidString: "B5353DC2-49E7-419A-A001-000000000002")!
    /// Stable identity for the bundled Z-Image Turbo image provider.
    public static let zImageID = UUID(uuidString: "B5353DC2-49E7-419A-A001-000000000003")!

    /// A loopback Qwen profile; this local service accepts unauthenticated requests and no secret ships in the app.
    public static var chat: ProviderConfig {
        var value = ProviderConfig(id: chatID, name: "Local Qwen", baseURL: "http://127.0.0.1:1235/v1")
        let model = "Qwen3.8-27B-U-MLX-8bit"
        value.models = [ModelEntry(id: model, name: "Qwen 3.8 27B", chat: .supported,
                                  vision: .unsupported, imageGeneration: .unsupported, isManual: true)]
        value.selectedModelID = model
        value.imageActionMode = .nativeTools
        value.firstByteTimeoutSeconds = 120
        value.chatTotalTimeoutSeconds = 600
        value.parameters = ProviderParams(outputLimitName: .maxTokens, outputLimitValue: 16384)
        return value
    }

    /// A loopback Stable Diffusion profile using the server's currently loaded checkpoint.
    public static var image: ImageProviderConfig {
        var value = ImageProviderConfig(id: imageID, name: "Stable Diffusion", baseURL: "http://127.0.0.1:1237")
        value.apiFormat = .stableDiffusion
        value.imagePath = "sdapi/v1/txt2img"
        value.sizes = ["512x512", "768x768", "1024x1024"]
        value.defaultSize = "512x512"
        value.resolutionStep = 8
        value.maximumResolution = "2048x2048"
        value.firstByteTimeoutSeconds = 120
        value.totalTimeoutSeconds = 600
        return value
    }

    /// Native mfluxible loopback profile whose steps affect the user's guidance-distilled Z-Image Turbo model.
    public static var zImage: ImageProviderConfig {
        var value = ImageProviderConfig(id: zImageID, name: "Z-Image Turbo", baseURL: "http://127.0.0.1:8420")
        value.apiFormat = .mflux
        value.imagePath = "mfluxible/v1/images/generations"
        value.generationControls = .init(stepsKey: "steps")
        value.modelID = "z-image-turbo"
        value.sizes = ["512x512"]
        value.defaultSize = "512x512"
        value.resolutionStep = 16
        value.maximumResolution = "2048x2048"
        value.extraJSON = "{\"steps\":9}"
        value.firstByteTimeoutSeconds = 120
        value.totalTimeoutSeconds = 600
        return value
    }

    /// Creates the first-launch UAT defaults without altering the ordinary empty schema defaults.
    public static var settings: AppSettings { addingMissing(to: .initial) }

    /// Matches both saved legacy /v1 endpoints and native roots without duplicating customized image profiles.
    private static func imageServiceRoot(_ baseURL: String) -> String {
        let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.hasSuffix("/v1") ? String(trimmed.dropLast(3)) : trimmed
    }

    /// Adds missing loopback profiles and absent default references, preserving configured profiles and explicit defaults.
    public static func addingMissing(to settings: AppSettings) -> AppSettings {
        var updated = settings
        if !updated.providers.contains(where: { $0.id == chatID || $0.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == chat.baseURL }) {
            updated.providers.append(chat)
        }
        if !updated.allImageProviders.contains(where: { $0.id == imageID ||
            $0.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == image.baseURL }) {
            if updated.imageProvider == nil { updated.imageProvider = image }
            else { updated.additionalImageProviders.append(image) }
        }
        if !updated.allImageProviders.contains(where: { $0.id == zImageID ||
            imageServiceRoot($0.baseURL) == zImage.baseURL }) {
            updated.additionalImageProviders.append(zImage)
        }
        if updated.defaultChatProviderID == nil {
            updated.defaultChatProviderID = updated.resolvedDefaultChatProviderID
        }
        if updated.defaultImageProviderID == nil {
            updated.defaultImageProviderID = updated.allImageProviders.first(where: { $0.id == zImageID ||
                imageServiceRoot($0.baseURL) == zImage.baseURL })?.id
                ?? updated.resolvedDefaultImageProviderID
        }
        return updated
    }
}

/// Validates a small Stable Diffusion parameter surface so plugins and server-side persistence cannot be requested.
enum StableDiffusionParameters {
    /// Parses bounded dimensions, rejecting values that could allocate excessive provider output.
    static func dimensions(_ size: String) -> (width: Int, height: Int)? {
        let pieces = size.split(separator: "x", omittingEmptySubsequences: false)
        guard pieces.count == 2, let width = Int(pieces[0]), let height = Int(pieces[1]),
              (64...2048).contains(width), (64...2048).contains(height), width % 8 == 0, height % 8 == 0 else { return nil }
        return (width, height)
    }

    /// Accepts supported generation controls only; persistence and extension/script controls are never overridable.
    static func validationProblem(_ raw: String) -> String? {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let object = try? JsonHelpers.decodeObjectLimiting(raw, maxBytes: Limits.extraJSONMaxBytes,
                                                               maxDepth: Limits.extraJSONMaxDepth) else {
            return "Stable Diffusion parameters must be a bounded JSON object."
        }
        let allowed: Set<String> = ["steps", "cfg_scale", "seed", "negative_prompt", "sampler_name"]
        guard Set(object.keys).isSubset(of: allowed) else {
            return "Stable Diffusion parameters support only steps, cfg_scale, seed, negative_prompt and sampler_name."
        }
        for (key, value) in object {
            switch key {
            case "steps":
                guard case .number(let number) = value, let integer = Int(exactly: number), (1...100).contains(integer) else {
                    return "Stable Diffusion steps must be an integer between 1 and 100."
                }
            case "cfg_scale":
                guard case .number(let number) = value, number.isFinite, (0...30).contains(number) else {
                    return "Stable Diffusion cfg_scale must be between 0 and 30."
                }
            case "seed":
                guard case .number(let number) = value, Int(exactly: number) != nil else {
                    return "Stable Diffusion seed must be an integer."
                }
            default:
                guard case .string(let text) = value, text.utf8.count <= Limits.extraJSONMaxBytes else {
                    return "Stable Diffusion text parameters must be bounded strings."
                }
            }
        }
        return nil
    }
}
