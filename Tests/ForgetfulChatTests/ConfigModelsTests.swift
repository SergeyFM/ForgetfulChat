// ConfigModelsTests.swift — settings validation, serialization and endpoint construction regressions.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies semantic settings validation and bounded endpoint/header normalization.
struct ConfigModelsTests {
    @Test func testBaseURLNormalizationAndOperationAppend() throws {
        let base = try resolveBase(" https://example.com:8443/v1/// ")
        #expect((base.absoluteString) == ("https://example.com:8443/v1"))
        #expect((try resolveOperation(base:base,relative:"chat/completions").absoluteString) == ("https://example.com:8443/v1/chat/completions"))
        #expect((try resolveOperation(base:base,relative:"custom%20path/models").path) == ("/v1/custom path/models"))
        for url in ["httpx://example.com/v1","https://user:secret@example.com","https://example.com?x=1","https://example.com#x","file:///tmp","https://example.com:99999"] {
            #expect(throws: (any Error).self) { try resolveBase(url) }
        }
    }
    /// Explicit HTTP URLs work for local and remote providers without a separate acknowledgement.
    @Test func testConfiguredHTTPNeedsNoAcknowledgement() throws {
        for host in ["localhost", "127.0.0.1", "127.0.0.2", "[::1]", "example.com", "192.0.2.10"] {
            #expect(throws: Never.self) { try resolveBase("http://\(host):8000/v1") }
        }
        let endpoint = ProviderConfig(baseURL: "http://example.com/v1")
        #expect(ConfigValidator.validateProvider(endpoint).isEmpty)
    }
    @Test func testPathTraversalAndDuplicateSuffix() throws {
        let base = try resolveBase("https://example.com/v1")
        for path in ["/models","../models","a/./models","a/%2e%2e/models","a//models","https://other.com/models","models?x=1","models#x","a\\models","a/%5c/models",""] {
            #expect(throws: (any Error).self, "path: \(path)") { try resolveOperation(base:base,relative:path) }
        }
        let duplicated = try resolveBase("https://example.com/v1/chat/completions/")
        #expect(throws: (any Error).self) { try resolveOperation(base:duplicated,relative:"chat/completions") }
        #expect((ConfigValidator.firstPathProblem(base:"https://example.com",relative:"../models")) != nil)
    }
    @Test func testCaseInsensitiveHeaderReplacementAndDuplicates() throws {
        let auth = AuthConfig(mode:.bearer,headerName:"Authorization",secret:"synthetic-default")
        let headers = try mergedRequestHeaders(auth:auth,custom:[CustomHeader(name:"authorization",value:"synthetic-custom"),CustomHeader(name:"accept",value:"application/json")])
        #expect((headers.filter { $0.key.lowercased() == "authorization" }.count) == (1))
        #expect((headers["authorization"]) == ("synthetic-custom"))
        #expect((headers.filter { $0.key.lowercased() == "accept" }.count) == (1))
        #expect(throws: (any Error).self) { try mergedRequestHeaders(auth:.none,custom:[CustomHeader(name:"X-Key",value:"a"),CustomHeader(name:"x-key",value:"b")]) }
    }
    @Test func testAllTransportHeadersProtectedAndInjectionRejected() {
        for name in ProtectedHeaders.names {
            #expect(throws: (any Error).self) { try mergedRequestHeaders(auth:.none,custom:[CustomHeader(name:name,value:"x")]) }
            #expect(throws: (any Error).self) { try mergedRequestHeaders(auth:AuthConfig(mode:.header,headerName:name,secret:"synthetic"),custom:[]) }
        }
        for auth in [AuthConfig(mode:.bearer,headerName:"",secret:""),AuthConfig(mode:.bearer,headerName:"",secret:"x\r\nInjected: yes"),AuthConfig(mode:.header,headerName:"not a token",secret:"synthetic")] {
            #expect(throws: (any Error).self) { try mergedRequestHeaders(auth:auth,custom:[]) }
        }
        #expect(throws: (any Error).self) { try mergedRequestHeaders(auth:.none,custom:[CustomHeader(name:"X-Test",value:"a\nInjected: yes")]) }
    }
    @Test func testSensitiveHeaderDefaults() {
        for name in ["Authorization","Cookie","X-API-Key","X-Token"] { #expect(CustomHeader(name:name).sensitive) }
        #expect(!(CustomHeader(name:"Accept").sensitive))
        #expect(CustomHeader.isSensitive("X-Custom",authHeaderName:"x-custom"))
    }
    @Test func testParametersValidateAllOverridesAndBoundaryValues() {
        var e = ProviderConfig()
        e.parameters.temperature = 0; e.parameters.topP = 0
        #expect((ConfigValidator.validateProvider(e)) == ([]))
        e.parameters.temperature = .nan
        #expect(!(ConfigValidator.validateProvider(e).isEmpty))
        e.parameters.temperature = nil
        var override = ModelOverride.empty; override.topP = 2
        e.modelOverrides["model"] = override
        #expect(!(ConfigValidator.validateProvider(e).isEmpty))
        override.topP = 1; override.outputLimitValue = 64
        e.parameters.outputLimitName = .maxTokens; e.parameters.outputLimitValue = 32
        e.modelOverrides["model"] = override
        #expect((ConfigValidator.validateProvider(e)) == ([]))
        override.omittedParameterNames = ["messages"]; e.modelOverrides["model"] = override
        #expect(!(ConfigValidator.validateProvider(e).isEmpty))
    }
    @Test func testExtraJSONReservedFieldsTypesAndSizeDepth() {
        for key in ConfigValidator.forbiddenExtraKeys {
            #expect((ConfigValidator.extraJSONProblem("{\"\(key)\":true}")) != nil, "key: \(key)")
        }
        #expect((ConfigValidator.extraJSONProblem(#"{"prompt":"override"}"#,image:true)) != nil)
        #expect((ConfigValidator.extraJSONProblem(#"{"reasoning_effort":"xhigh","top_p":0,"temperature":1}"#)) == nil)
        for bad in [#"{"temperature":true}"#,#"{"top_p":"0.5"}"#,#"{"seed":0.5}"#,#"{"max_tokens":0}"#,#"{"max_tokens":1,"max_completion_tokens":1}"#,#"{"stop":[1]}"#,"[]",String(repeating:" ",count:4) + String(repeating:"x",count:Limits.extraJSONMaxBytes)] {
            #expect((ConfigValidator.extraJSONProblem(bad)) != nil)
        }
        #expect((ConfigValidator.extraJSONProblem(String(repeating:"{\"a\":",count:10) + "0" + String(repeating:"}",count:10))) != nil)
    }
    @Test func testThoughtProfileValidationAndWireFormats() {
        #expect(ConfigValidator.thoughtProblems(.default).isEmpty)
        #expect((ThoughtProfile.default.markerPairs.first?.open) == ("<thinking>"))
        #expect((ImageResponseFormat.b64json.requestValue) == ("b64_json"))
        #expect((ImageResponseFormat.omit.requestValue) == nil)
        #expect(ThoughtMode.allCases.contains(.both))
        for path in ["a..b","a.b.c.d.e","$.a","a[0]",".a","a.","1a"] { #expect(!(isValidNativeFieldPath(path))) }
        #expect(isValidNativeFieldPath("delta.reasoning_content"))
        #expect(!(ConfigValidator.thoughtProblems(ThoughtProfile(mode:.both,nativeFieldPaths:[],markerPairs:[MarkerPair(open:"same",close:"same")])).isEmpty))
        #expect(!ConfigValidator.thoughtProblems(ThoughtProfile(mode:.auto,nativeFieldPaths:["reasoning", "reasoning"],markerPairs:[])).isEmpty)
        #expect(!ConfigValidator.thoughtProblems(ThoughtProfile(mode:.markers,nativeFieldPaths:[],markerPairs:[MarkerPair(open:"<a>",close:"</a>"),MarkerPair(open:"<a>",close:"</b>")])).isEmpty)
    }
    @Test func testBackwardCompatibleModelOverrideDecodeAndSettingsRoundTrip() throws {
        let old = Data(#"{"extraJSON":""}"#.utf8)
        let override = try JSONDecoder().decode(ModelOverride.self,from:old)
        #expect((override.thoughtProfile) == nil); #expect((override.omittedParameterNames) == nil)
        var settings = AppSettings.initial; var e = ProviderConfig()
        var rich = ModelOverride.empty; rich.thoughtProfile = .default; rich.omittedParameterNames = ["temperature"]
        rich.capabilities = ModelCapabilities(chat:.supported,vision:.unsupported,imageGeneration:nil)
        e.modelOverrides["synthetic-model"] = rich; settings.providers = [e]
        settings.imageProvider = ImageProviderConfig()
        #expect((try JSONDecoder().decode(AppSettings.self,from:JSONEncoder().encode(settings))) == (settings))
    }
    /// Verifies the new setting's default, encoded value and backward-compatible fallback.
    @Test func testModelListPathDefaultsRoundTripsAndDecodesOldSettings() throws {
        var provider = ProviderConfig()
        #expect(provider.modelListPath == "data")
        provider.modelListPath = "$"
        let encodedProvider = try JSONEncoder().encode(provider)
        #expect(try JSONDecoder().decode(ProviderConfig.self, from: encodedProvider).modelListPath == "$")

        var settings = AppSettings.initial
        settings.providers = [provider]
        let encodedSettings = try JSONEncoder().encode(settings)
        var document = try #require(JSONSerialization.jsonObject(with: encodedSettings) as? [String: Any])
        var providers = try #require(document["providers"] as? [[String: Any]])
        providers[0].removeValue(forKey: "modelListPath")
        document["providers"] = providers
        let legacyData = try JSONSerialization.data(withJSONObject: document)
        let decodedSettings = try JSONDecoder().decode(AppSettings.self, from: legacyData)
        #expect(decodedSettings.providers.first?.modelListPath == "data")
    }

    /// Confirms provider validation permits only the documented model-list envelope paths.
    @Test func testModelListPathValidation() {
        var provider = ProviderConfig()
        for validPath in ["data", "$"] {
            provider.modelListPath = validPath
            #expect(ConfigValidator.validateProvider(provider).isEmpty)
        }
        for invalidPath in ["", "items", "$.data", "DATA", " data", "data "] {
            provider.modelListPath = invalidPath
            #expect(!ConfigValidator.validateProvider(provider).isEmpty)
        }
    }

    /// Image profiles accept custom sizes within provider bounds without a fixed-size allowlist.
    @Test func testGlobalImageProviderValidation() {
        var image = ImageProviderConfig()
        image.modelID = ""
        #expect(!(ConfigValidator.validateImageProvider(image).isEmpty))
        image.modelID = "synthetic-image-model"
        image.baseURL = "http://example.com/v1"
        #expect((ConfigValidator.validateImageProvider(image)) == ([]))
        image.defaultSize = "512x512"
        #expect((ConfigValidator.validateImageProvider(image)) == ([]))
        image.resolutionStep = 16
        image.maximumResolution = "1024x768"
        image.defaultSize = "1024x512"
        #expect((ConfigValidator.validateImageProvider(image)) == ([]))
        image.defaultSize = "1025x512"
        #expect(!(ConfigValidator.validateImageProvider(image).isEmpty))
        image.defaultSize = nil
        image.maximumResolution = "4096x2160"
        #expect((ConfigValidator.validateImageProvider(image)) == ([]))
        image.maximumResolution = "not-a-resolution"
        #expect(!(ConfigValidator.validateImageProvider(image).isEmpty))
    }

    /// Legacy local profiles acquire safe resolution defaults when their new fields are absent.
    @Test func testImageResolutionSettingsMigration() throws {
        for (profile, expectedStep, expectedMaximum) in [
            (LocalProviderPresets.image, 8, "2048x2048"),
            (LocalProviderPresets.zImage, 16, "2048x2048")
        ] {
            var document = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
            document.removeValue(forKey: "resolutionStep")
            document.removeValue(forKey: "maximumResolution")
            let legacy = try JSONDecoder().decode(ImageProviderConfig.self, from: JSONSerialization.data(withJSONObject: document))
            #expect(legacy.resolutionStep == expectedStep)
            #expect(legacy.maximumResolution == expectedMaximum)
            #expect(ConfigValidator.validateImageProvider(legacy).isEmpty)
        }
    }
    @Test func testAppearanceValidationAndSettingsAggregate() {
        #expect(ConfigValidator.appearanceIssues(.default).isEmpty)
        var a = AppearanceConfig.default
        a.uiSize = 18
        a.messageFont = "helvetica"
        #expect(ConfigValidator.appearanceIssues(a).count >= 2)
        var settings = AppSettings.initial
        settings.schemaVersion = 99
        #expect(!(ConfigValidator.validateSettings(settings).isEmpty))
        #expect(ConfigValidator.validateSettings(AppSettings.initial).isEmpty)
    }
}
