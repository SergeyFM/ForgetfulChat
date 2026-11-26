// ConversationalImageIntent.swift — local, deterministic routing of explicit
// image requests; it never calls a model or reads content outside the current chat.
import Foundation

/// A user-requested image operation with either its own subject or an explicit reference to the last answer.
enum ConversationalImageIntent: Equatable {
    case prompt(String)
    case previousDescription(additionalInstructions: String)

    /// Recognizes image counts, explicit subjects and story/chat references without consuming text-only discussion.
    /// Bare commands use the preceding answer; a direct subject with an explicit count becomes its own preparation task.
    static func contextualRequest(_ text: String) throws -> ContextualImageRequest? {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        let numberWords = "zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty"
        let headPattern = #"^(?:(?:please|now|can you|could you)\s+)*(?:generate|create|draw|make)\s+(?:(-?\d+|"# +
            numberWords + #"|a|an|the)\s+)?(?:(different|varied|distinct|separate)\s+)?(?:images?|pictures?|photos?|photographs?|illustrations?)(?:\s+(.*))?$"#
        let head = try NSRegularExpression(pattern: headPattern, options: [.caseInsensitive])
        guard let match = head.firstMatch(in: command, range: NSRange(command.startIndex..., in: command)) else { return nil }
        let countText = substring(command, match: match, group: 1)?.lowercased() ?? "one"
        let explicitCount = substring(command, match: match, group: 1).map {
            !["a", "an", "the"].contains($0.lowercased())
        } ?? false
        let explicitlyVaried = substring(command, match: match, group: 2) != nil
        var remainder = (substring(command, match: match, group: 3) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerRemainder = remainder.lowercased()
        guard !lowerRemainder.hasPrefix("prompt"), !lowerRemainder.hasPrefix("description") else { return nil }

        let source: ContextualImageRequest.Source
        let instructions: String
        if remainder.isEmpty {
            source = .story
            instructions = ""
        } else if let reference = try leadingContextReference(remainder) {
            source = reference.source
            instructions = reference.instructions
        } else if let reference = try trailingContextReference(remainder) {
            source = reference.source
            instructions = reference.instructions
        } else {
            // Preserve existing single-subject routing and do not reinterpret misspelled context references.
            guard explicitCount || explicitlyVaried else { return nil }
            guard !["based on ", "from ", "using "].contains(where: lowerRemainder.hasPrefix) else { return nil }
            if lowerRemainder.hasPrefix("of ") { remainder.removeFirst(3) }
            remainder = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remainder.isEmpty else { return nil }
            source = .subject(remainder)
            instructions = ""
        }
        let count = try imageCount(countText)
        let sceneText = instructions.isEmpty ? remainder : instructions
        let scenes = try locationScenes(in: sceneText)
        let variedWord = sceneText.range(of: #"\b(different|varied|distinct|separate)\b"#,
                                        options: [.regularExpression, .caseInsensitive]) != nil
        return ContextualImageRequest(source: source, count: count, additionalInstructions: instructions,
            requiresDistinctPrompts: count > 1 && (explicitlyVaried || variedWord || scenes.count > 1),
            sceneDescriptions: scenes)
    }

    /// Reads one optional regex group without splitting a Unicode scalar or treating an absent capture as empty input.
    private static func substring(_ text: String, match: NSTextCheckingResult, group: Int) -> String? {
        guard let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    /// Validates numeric and common written counts before any model request is admitted.
    private static func imageCount(_ text: String) throws -> Int {
        let words = ["zero": 0, "a": 1, "an": 1, "the": 1, "one": 1, "two": 2, "three": 3,
                     "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                     "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
                     "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
                     "nineteen": 19, "twenty": 20]
        guard let count = words[text] ?? Int(text), (1...ContextualImageRequest.maximumCount).contains(count) else {
            throw ContextualImageRequestError.invalidCount
        }
        return count
    }

    /// Preserves explicit instructions following a leading story/chat reference.
    private static func leadingContextReference(_ text: String) throws -> (source: ContextualImageRequest.Source, instructions: String)? {
        let pattern = #"^(?:based on|from|using)\s+(?:(?:the|this|that|our|entire|whole|full)\s+)*(chat|conversation|story)\b(?:\s*[,.:]\s*|\s+)?(.*)$"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let name = substring(text, match: match, group: 1) else { return nil }
        let source: ContextualImageRequest.Source = name.lowercased() == "story" ? .story : .chat
        return (source, substring(text, match: match, group: 2) ?? "")
    }

    /// Retains subject/location wording before a trailing “from the story” or corresponding chat reference.
    private static func trailingContextReference(_ text: String) throws -> (source: ContextualImageRequest.Source, instructions: String)? {
        let pattern = #"\s+(?:based on|from|using)\s+(?:(?:the|this|that|our|entire|whole|full)\s+)*(chat|conversation|story)\s*$"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let name = substring(text, match: match, group: 1),
              let range = Range(match.range, in: text) else { return nil }
        var instructions = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        if instructions.lowercased().hasPrefix("of ") { instructions.removeFirst(3) }
        let source: ContextualImageRequest.Source = name.lowercased() == "story" ? .story : .chat
        return (source, instructions)
    }

    /// Identifies parallel location clauses while keeping compound subjects such as “a dog and a cat” in one scene.
    private static func locationScenes(in text: String) throws -> [String] {
        let location = #"(?:in|at|on|by|near|beside|inside|outside|under|over)"#
        let pattern = #"\b"# + location + #"\s+.+?(?=\s+and\s+"# + location + #"\b|[,;]|$)"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Separates an explicit prompt-writing command from its final image-generation instruction.
    /// Ordinary prompt requests and quoted or negated commands never acquire an automatic image step.
    static func promptCompositionRequest(_ text: String) -> String? {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        let lower = command.lowercased()
        let endings = [", then generate an image", ", then generate image", ", and generate an image",
                       ", and generate image", ", generate an image", ", generate image",
                       "; generate an image", "; generate image", " and generate an image", " and generate image"]
        guard let ending = endings.first(where: { lower.hasSuffix($0) }) else { return nil }
        let request = String(command.dropLast(ending.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = String(request.prefix(160)).lowercased()
        guard prefix.range(of: #"^(generate|create|write|make) (one |a single |single |a |an )?(image |picture |detailed |good )?prompt( for | about | of |:)"#,
                           options: .regularExpression) != nil else { return nil }
        return request
    }

    /// Recognizes a small documented English command grammar without treating description-writing as generation.
    static func parse(_ text: String) -> ConversationalImageIntent? {
        var command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Inspect only a bounded command prefix. The full prompt remains subject to the normal request-body cap.
        for prefix in ["please ", "now ", "can you ", "could you ", "please ", "now "] {
            if command.prefix(512).lowercased().hasPrefix(prefix) { command.removeFirst(prefix.count) }
        }
        guard let verb = ["generate ", "create ", "draw ", "make "].first(where: {
            command.prefix(512).lowercased().hasPrefix($0)
        }) else { return nil }
        command.removeFirst(verb.count)
        var refersToPrevious = false
        for reference in ["this ", "that "] where command.prefix(512).lowercased().hasPrefix(reference) {
            command.removeFirst(reference.count)
            refersToPrevious = true
            break
        }
        for article in ["a ", "an ", "the "] where command.prefix(512).lowercased().hasPrefix(article) {
            command.removeFirst(article.count)
            break
        }
        let nouns = ["picture", "image", "photo", "illustration"]
        guard let noun = nouns.first(where: {
            let prefix = command.prefix(512).lowercased()
            return prefix == $0 || prefix.hasPrefix($0 + " ") || prefix.hasPrefix($0 + ":") ||
                prefix.hasPrefix($0 + ",") || prefix.hasPrefix($0 + ".") ||
                prefix.hasPrefix($0 + "!") || prefix.hasPrefix($0 + "?")
        }) else { return nil }
        command.removeFirst(noun.count)
        var subject = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if subject.hasPrefix(":") { subject.removeFirst() }
        subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = subject.prefix(512).lowercased()
        // "Generate an image prompt/description" asks the chat model for text.
        guard !lower.hasPrefix("description"), !lower.hasPrefix("prompt") else { return nil }
        if refersToPrevious {
            let extra = subject.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.!?")))
            return .previousDescription(additionalInstructions: extra)
        }
        let references = [
            "from this description", "from that description", "from the description",
            "using this description", "using that description", "using the description",
            "based on this description", "based on that description", "based on the description",
            "from your description", "from the above description", "from this", "from that",
            "based on this", "based on that", "of it"
        ]
        if let reference = references.first(where: {
            lower == $0 || lower.hasPrefix($0 + " ") || lower.hasPrefix($0 + ",") ||
                lower.hasPrefix($0 + ".") || lower.hasPrefix($0 + "?") || lower.hasPrefix($0 + "!")
        }) {
            let extra = String(subject.dropFirst(reference.count))
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.!?")))
            return .previousDescription(additionalInstructions: extra)
        }
        if lower.hasPrefix("of ") { subject.removeFirst(3) }
        guard !subject.isEmpty else { return nil }
        return .prompt(subject)
    }
}

/// A bounded explicit image batch prepared from a subject or eligible conversation text.
struct ContextualImageRequest {
    static let maximumCount = 99
    let source: Source
    let count: Int
    let additionalInstructions: String
    var requiresDistinctPrompts: Bool = false
    var sceneDescriptions: [String] = []

    /// Distinguishes the latest completed answer/story, full eligible conversation, or a new explicit subject.
    enum Source: Equatable { case story, chat, subject(String) }
}

/// Explains unsupported counts without invoking a model or consuming a draft.
enum ContextualImageRequestError: LocalizedError {
    case invalidCount
    /// Gives the explicit operation limit without echoing arbitrary user input.
    var errorDescription: String? { "Request between 1 and \(ContextualImageRequest.maximumCount) images at a time." }
}
