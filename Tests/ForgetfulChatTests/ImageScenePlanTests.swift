// ImageScenePlanTests.swift — direct subjects, story scene variations and strict bounded image-prompt plans.
import Foundation
import Testing
@testable import ForgetfulChat

/// Checks command meaning and atomic prompt-plan admission without model requests or persisted content.
struct ImageScenePlanTests {
    /// The reported counted dog command has its own subject and shares one prepared scene across both images.
    @Test func countedDirectSubjectDoesNotRequirePriorConversation() throws {
        let parsed = try ConversationalImageIntent.contextualRequest("generate 2 pictures of a dog walking in the forest")
        let request = try #require(parsed)
        #expect(request.source == .subject("a dog walking in the forest"))
        #expect(request.count == 2)
        #expect(!request.requiresDistinctPrompts)
        #expect(request.additionalInstructions.isEmpty)
        let shared = try ImagePromptPlan.parse(answer: "  A dog walking beneath forest trees.\n", count: request.count,
                                               distinct: request.requiresDistinctPrompts)
        #expect(shared == ["A dog walking beneath forest trees.", "A dog walking beneath forest trees."])
    }

    /// A trailing story reference preserves both requested locations and asks for different scene prompts.
    @Test func storySubjectAndParallelLocationsRemainInThePreparationRequest() throws {
        let parsed = try ConversationalImageIntent.contextualRequest(
            "generate 2 pictures of the butterfly in the forest and in the field from the story")
        let request = try #require(parsed)
        #expect(request.source == .story)
        #expect(request.count == 2)
        #expect(request.additionalInstructions == "the butterfly in the forest and in the field")
        #expect(request.requiresDistinctPrompts)
        #expect(request.sceneDescriptions == ["in the forest", "in the field"])
        let explicit = try ConversationalImageIntent.contextualRequest("make 3 different photos of a dog")
        #expect(explicit?.source == .subject("a dog"))
        #expect(explicit?.requiresDistinctPrompts == true)
        let compoundSubject = try ConversationalImageIntent.contextualRequest("make 2 pictures of a dog and a cat in a forest")
        #expect(compoundSubject?.requiresDistinctPrompts == false)
    }

    /// Existing exact built-in instructions adopt the 99-image bound without replacing custom prompt policy.
    @Test func previousDefaultInstructionsUpgradeWithoutChangingCustomText() throws {
        var settings = AppSettings.initial
        let previous = AppSettings.defaultImageActionInstructions.replacingOccurrences(of: "99", with: "16")
        settings.imageActionInstructions = previous
        let migrated = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(migrated.imageActionInstructions == AppSettings.defaultImageActionInstructions)
        settings.imageActionInstructions = previous + "\nSynthetic custom policy."
        let custom = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(custom.imageActionInstructions == settings.imageActionInstructions)
        guard case .object(let tool) = ImageActionPlan.tool,
              case .object(let function)? = tool["function"],
              case .object(let parameters)? = function["parameters"],
              case .object(let properties)? = parameters["properties"],
              case .object(let images)? = properties["images"],
              case .object(let count)? = properties["count"] else {
            Issue.record("Missing image tool schema")
            return
        }
        #expect(images["maxItems"] == .number(99))
        #expect(count["maximum"] == .number(99))
    }

    /// Existing bare/referenced commands remain available while only counts 1 through99 admit a batch.
    @Test func ninetyNineImagesAndWrittenCountsRespectTheBoundary() throws {
        for command in ["make 99 images", "generate 99 photos of a dog"] {
            let parsed = try ConversationalImageIntent.contextualRequest(command)
            let request = try #require(parsed)
            #expect(request.count == 99)
        }
        for command in ["make 0 images", "make -1 images", "make 100 images",
                        "generate 999999999999999999999 pictures of a dog"] {
            #expect(throws: ContextualImageRequestError.self) { try ConversationalImageIntent.contextualRequest(command) }
        }
        #expect(try ConversationalImageIntent.contextualRequest("make seventeen images")?.count == 17)
        let previous = try ConversationalImageIntent.contextualRequest("make three images")
        #expect(previous?.source == .story && previous?.count == 3)
        let chat = try ConversationalImageIntent.contextualRequest("make two images based on the chat")
        #expect(chat?.source == .chat && chat?.count == 2)
        for text in ["\"generate 2 pictures of a dog\"", "Do not make 3 different photos", "How can I make two images?",
                     "make an image prompt for a dog", "make 2 image descriptions", "make 2 pictures based on the storybook"] {
            #expect(try ConversationalImageIntent.contextualRequest(text) == nil)
        }
        #expect(try ConversationalImageIntent.contextualRequest("make an image of an ant") == nil)
        #expect(ConversationalImageIntent.parse("make an image of an ant") == .prompt("an ant"))
    }

    /// Shared plans trim only their edges, preserve internal text and support the full99-image count.
    @Test func sharedPlanIsOneBoundedPromptRepeated() throws {
        let prompt = "A blue butterfly.\n\nSoft afternoon light."
        #expect(try ImagePromptPlan.parse(answer: "\n" + prompt + "\n", count: 99, distinct: false) == Array(repeating: prompt, count: 99))
        #expect(throws: ImagePromptPlanError.emptyPrompt) { try ImagePromptPlan.parse(answer: " \n", count: 2, distinct: false) }
        #expect(throws: ImagePromptPlanError.tooLarge) {
            try ImagePromptPlan.parse(answer: String(repeating: "x", count: ImagePromptPlan.maximumPromptBytes + 1), count: 2, distinct: false)
        }
        #expect(throws: ImagePromptPlanError.invalidCount) { try ImagePromptPlan.parse(answer: prompt, count: 100, distinct: false) }
    }

    /// Different scenes require an exact complete JSON array, with a normal optional JSON code fence.
    @Test func distinctPlanAcceptsOnlyTheRequestedNumberOfNonemptyDifferentPrompts() throws {
        let expected = ["A butterfly in a forest.", "The same butterfly in a field."]
        let json = String(decoding: try JSONEncoder().encode(expected), as: UTF8.self)
        #expect(try ImagePromptPlan.parse(answer: json, count: 2, distinct: true) == expected)
        #expect(try ImagePromptPlan.parse(answer: "```json\n" + json + "\n```", count: 2, distinct: true) == expected)
        for invalid in ["[\"forest\"]", "[\"forest\",\"field\",\"lake\"]", "[\"forest\",7]",
                        "[\"forest\",\" \n\"]", "[\"forest\",\"FOREST\"]", "[\"forest\",",
                        "Here are the images: " + json, "{\"prompts\":" + json + "}", "```json\n" + json] {
            #expect(throws: ImagePromptPlanError.self) { try ImagePromptPlan.parse(answer: invalid, count: 2, distinct: true) }
        }
        #expect(throws: ImagePromptPlanError.tooLarge) {
            try ImagePromptPlan.parse(answer: String(repeating: "x", count: ImagePromptPlan.maximumAnswerBytes + 1), count: 2, distinct: true)
        }
    }
}
