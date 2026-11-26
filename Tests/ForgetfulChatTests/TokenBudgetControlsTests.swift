// TokenBudgetControlsTests.swift — provider metadata, user token controls and conservative context boundaries without live networking.
import Foundation
import Testing
@testable import ForgetfulChat

/// Verifies that discovered capacities and explicit limits affect actual request snapshots without changing retained history.
struct TokenBudgetControlsTests {
    /// Optional capacities/context overrides remain absent when decoding a pre-limit settings record.
    @Test func legacySettingsAndNewLimitsRoundTrip() throws {
        let params = try JSONDecoder().decode(ProviderParams.self, from: Data(#"{"stop":[],"extraJSON":""}"#.utf8))
        #expect(params.contextWindowTokens == nil)
        let model = try JSONDecoder().decode(ModelEntry.self, from: Data(#"{"id":"legacy","name":"Legacy","chat":"supported","vision":"unknown","imageGeneration":"unknown","isManual":true}"#.utf8))
        #expect(model.reportedContextWindow == nil && model.reportedMaxOutputTokens == nil)
        var provider = provider()
        provider.parameters.contextWindowTokens = 8192
        provider.models[0].reportedContextWindow = 32768
        provider.models[0].reportedMaxOutputTokens = 4096
        provider.modelOverrides["model"] = ModelOverride(outputLimitName: .maxTokens, outputLimitValue: 2048, contextWindowTokens: 6144)
        let decoded = try JSONDecoder().decode(ProviderConfig.self, from: JSONEncoder().encode(provider))
        #expect(decoded == provider)
    }

    /// Explicit discovery updates a manual model's capacities without replacing its identity, name or capabilities.
    @Test func discoveryAdoptsReportedLimitsButKeepsManualCapabilities() async throws {
        var provider = provider()
        provider.models[0].name = "Manual name"
        provider.models[0].chat = .supported
        provider.models[0].isManual = true
        let body = Data(#"{"data":[{"id":"model","name":"Server name","max_model_len":131072,"max_output_tokens":32768,"capabilities":{"chat":false}}]}"#.utf8)
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: ScriptedTransport.chunks(body, splitAt: [])))
        let result = try await ModelDiscovery(transport: transport).discover(provider: provider)
        #expect(result.models[0].name == "Manual name")
        #expect(result.models[0].chat == .supported && result.models[0].isManual)
        #expect(result.models[0].reportedContextWindow == 131072)
        #expect(result.models[0].reportedMaxOutputTokens == 32768)
        #expect(transport.requests.count == 1 && transport.requests[0].method == "GET")
        #expect(provider.models[0].reportedContextWindow == nil)
    }

    /// Unreported or malformed metadata is not inferred from an identifier, string, boolean, fraction or negative number.
    @Test func discoveryDoesNotInventMissingOrInvalidCapacities() async throws {
        let body = Data(#"{"data":[{"id":"model-128K","max_model_len":true,"max_output_tokens":"8192"},{"id":"fraction","context_length":1.5,"max_completion_tokens":-1},{"id":"valid","context_window":65536,"max_completion_tokens":4096}]}"#.utf8)
        let transport = ScriptedTransport(response: CoordinatorScriptedResponse(chunks: ScriptedTransport.chunks(body, splitAt: [])))
        var p = provider();p.models=[]
        let models = try await ModelDiscovery(transport: transport).discover(provider: p).models
        #expect(models[0].reportedContextWindow == nil && models[0].reportedMaxOutputTokens == nil)
        #expect(models[1].reportedContextWindow == nil && models[1].reportedMaxOutputTokens == nil)
        #expect(models[2].reportedContextWindow == 65536 && models[2].reportedMaxOutputTokens == 4096)
    }

    /// A reported server cap limits a larger manual budget, trimming a whole old exchange while preserving recent context and the source chat.
    @Test func contextTrimsOldestCompleteExchangeWithoutMutatingChat() throws {
        var p = provider();p.systemPrompt = "system always survives";p.parameters.contextWindowTokens=2000
        p.parameters.outputLimitName = .maxTokens;p.parameters.outputLimitValue=64;p.models[0].reportedContextWindow=500
        let messages=[message(.user,String(repeating:"old-user-",count:25)),message(.assistant,String(repeating:"old-answer-",count:22)),
                      message(.user,"keep recent"),message(.assistant,"recent answer"),message(.user,"latest request")]
        let (chat,settings)=fixture(p,messages:messages)
        let snapshot=try RequestBuilder().buildChatRequest(chat:chat,provider:p,settings:settings)
        let text=String(decoding:try RequestBuilder().encode(snapshot.body),as:UTF8.self)
        #expect(!text.contains("old-user-") && !text.contains("old-answer-"))
        #expect(text.contains("system always survives") && text.contains("keep recent") && text.contains("recent answer") && text.contains("latest request"))
        #expect(chat.messages.count==5 && chat.messages[0].answerText==messages[0].answerText)
        guard case .array(let turns)?=snapshot.body["messages"] else { Issue.record("Missing wire turns");return }
        #expect(turns.count==4)
        #expect(snapshot.body["max_tokens"] == .number(64))
        #expect(snapshot.body["contextWindowTokens"] == nil)
    }

    /// An essential latest request cannot be silently shortened to satisfy an insufficient context preference.
    @Test func essentialContentOverBudgetFailsActionably() throws {
        var p=provider();p.parameters.contextWindowTokens=128;p.systemPrompt="required system"
        let (chat,settings)=fixture(p,messages:[message(.user,String(repeating:"required-user-",count:30))])
        expectFailure(containing:"conservative context budget") { try RequestBuilder().buildChatRequest(chat:chat,provider:p,settings:settings) }
    }

    /// Generation reservation uses the final JSON/override precedence and reports impossible output or server capacities.
    @Test func outputLimitsRespectReportedCapsAndContextReservation() throws {
        var p=provider();p.parameters.contextWindowTokens=512;p.parameters.outputLimitName = .maxTokens;p.parameters.outputLimitValue=64
        p.models[0].reportedMaxOutputTokens=256
        p.modelOverrides["model"] = ModelOverride(outputLimitValue:128)
        var (chat,settings)=fixture(p,messages:[message(.user,"hello")])
        let snapshot=try RequestBuilder().buildChatRequest(chat:chat,provider:p,settings:settings)
        #expect(snapshot.body["max_tokens"] == .number(128))
        p.modelOverrides["model"]?.extraJSON = #"{"max_tokens":300}"#
        (chat,settings)=fixture(p,messages:[message(.user,"hello")])
        expectFailure(containing:"provider-reported maximum") { try RequestBuilder().buildChatRequest(chat:chat,provider:p,settings:settings) }
        p.modelOverrides["model"] = .empty;p.models[0].reportedMaxOutputTokens=nil;p.parameters.outputLimitValue=512
        (chat,settings)=fixture(p,messages:[message(.user,"hello")])
        expectFailure(containing:"leaves no input room") { try RequestBuilder().buildChatRequest(chat:chat,provider:p,settings:settings) }
    }

    /// An omitted generation parameter neither sends the inherited value nor reserves phantom output tokens.
    @Test func omittedOutputAndModelContextOverrideHaveEffectiveWireSemantics() throws {
        var p=provider();p.parameters.contextWindowTokens=64;p.parameters.outputLimitName = .maxTokens;p.parameters.outputLimitValue=64
        p.models[0].reportedMaxOutputTokens=32
        p.modelOverrides["model"] = ModelOverride(omittedParameterNames:["max_tokens"],contextWindowTokens:256)
        let (chat,settings)=fixture(p,messages:[message(.user,"hi")])
        let snapshot=try RequestBuilder().buildChatRequest(chat:chat,provider:p,settings:settings)
        #expect(snapshot.body["max_tokens"] == nil)
        #expect(snapshot.body["messages"] != nil)
    }

    /// Invalid token preferences reject locally; the longer Qwen preset never overwrites an existing saved limit.
    @Test func validationAndLongStoryPresetPreserveUserChoices() {
        var p=provider();p.parameters.contextWindowTokens=0
        #expect(!ConfigValidator.validateProvider(p).isEmpty)
        p.parameters.contextWindowTokens=TokenBudgetLimits.maximumTokens+1
        #expect(!ConfigValidator.validateProvider(p).isEmpty)
        #expect(LocalProviderPresets.chat.parameters.outputLimitValue==16384)
        var settings=LocalProviderPresets.settings
        let index=settings.providers.firstIndex { $0.id==LocalProviderPresets.chatID }!
        settings.providers[index].parameters.outputLimitValue=2048
        #expect(LocalProviderPresets.addingMissing(to:settings).providers[index].parameters.outputLimitValue==2048)
    }

    /// Produces one synthetic supported model with no network-required defaults or inferred token capacities.
    private func provider() -> ProviderConfig {
        var p=ProviderConfig(name:"Token budget fixture",baseURL:"https://tokens.example.test/v1")
        p.models=[ModelEntry(id:"model",chat:.supported,isManual:true)];p.selectedModelID="model";p.imageActionMode = .disabled
        return p
    }

    /// Couples an immutable synthetic chat and settings record without touching disk or provider state.
    private func fixture(_ provider:ProviderConfig,messages:[Message]) -> (Chat,AppSettings) {
        let chat=Chat(id:UUID(),title:"Token fixture",manuallyNamed:false,providerID:provider.id,modelID:"model",systemOverride:nil,messages:messages,draft:ComposerState(text:"",attachments:[],rejections:[]))
        var settings=AppSettings.initial;settings.providers=[provider]
        return (chat,settings)
    }

    /// Creates one completed visible turn whose text may participate in request context.
    private func message(_ role:Role,_ text:String) -> Message {
        Message(id:UUID(),role:role,parts:[.answer(text)],state:.completed,attachments:[])
    }

    /// Requires a stable corrective failure instead of accepting a silently altered request.
    private func expectFailure(containing text:String,_ build:() throws -> RequestSnapshot) {
        do { _=try build();Issue.record("Expected a local token-budget error") }
        catch { #expect(error.localizedDescription.contains(text)) }
    }
}
