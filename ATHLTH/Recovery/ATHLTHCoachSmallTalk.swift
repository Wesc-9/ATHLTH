import Foundation

/// Greetings, thanks and "what can you do?" get a fixed, friendly answer.
/// A language model that only knows exercise turns "Hei" into a strange
/// question. Only a message that is nothing but small talk is answered here;
/// "Hei, hva bør jeg trene?" continues to the ordinary Coach.
enum ATHLTHCoachSmallTalk {
    enum Kind: Equatable {
        case greeting, howAreYou, thanks, goodbye, abilities
    }

    struct Reply: Equatable {
        let text: String
        let questions: [String]
    }

    private static let norwegianGreetings = [
        "god formiddag", "god ettermiddag", "god morgen", "god kveld", "god dag",
        "hei på deg", "hallo der", "hei der", "hei du", "hei hei", "heisann",
        "morgen", "hallo", "halla", "heia", "morn", "hei"
    ]
    private static let englishGreetings = [
        "good afternoon", "good morning", "good evening", "hello there", "hey there",
        "hi there", "hello", "hi"
    ]
    /// Used in both languages, so the app language decides.
    private static let sharedGreetings = ["hey", "yo"]

    private static let norwegianPhrases: [String: Kind] = [
        "hvordan går det": .howAreYou, "hvordan går det med deg": .howAreYou,
        "hvordan har du det": .howAreYou, "åssen går det": .howAreYou,
        "går det bra": .howAreYou, "hva skjer": .howAreYou, "alt bra": .howAreYou,
        "takk": .thanks, "tusen takk": .thanks, "takk skal du ha": .thanks,
        "mange takk": .thanks, "takk for hjelpen": .thanks, "tusen takk for hjelpen": .thanks,
        "supert takk": .thanks, "ok takk": .thanks, "flott takk": .thanks,
        "ha det": .goodbye, "ha det bra": .goodbye, "hade": .goodbye, "hadet": .goodbye,
        "god natt": .goodbye, "vi snakkes": .goodbye, "snakkes": .goodbye,
        "hjelp": .abilities, "hjelp meg": .abilities, "kan du hjelpe meg": .abilities,
        "kan du hjelpe": .abilities, "jeg trenger hjelp": .abilities,
        "hva kan du": .abilities, "hva kan du gjøre": .abilities,
        "hva kan du hjelpe med": .abilities, "hva kan du hjelpe meg med": .abilities,
        "hvem er du": .abilities, "hva er du": .abilities
    ]
    private static let englishPhrases: [String: Kind] = [
        "how are you": .howAreYou, "how are you doing": .howAreYou,
        "how is it going": .howAreYou, "how s it going": .howAreYou,
        "what s up": .howAreYou, "whats up": .howAreYou,
        "thanks": .thanks, "thank you": .thanks, "thank you so much": .thanks,
        "thanks a lot": .thanks, "many thanks": .thanks, "ok thanks": .thanks,
        "great thanks": .thanks, "thanks for the help": .thanks, "thanks for your help": .thanks,
        "bye": .goodbye, "goodbye": .goodbye, "good night": .goodbye, "see you": .goodbye,
        "help": .abilities, "help me": .abilities, "can you help me": .abilities,
        "can you help": .abilities, "i need help": .abilities,
        "what can you do": .abilities, "what can you help with": .abilities,
        "what can you help me with": .abilities, "who are you": .abilities,
        "what are you": .abilities
    ]

    static func isSmallTalk(_ message: String) -> Bool {
        match(message) != nil
    }

    static func reply(to message: String, appIsNorwegian: Bool) -> Reply? {
        guard let found = match(message) else { return nil }
        let norwegian = found.norwegian ?? appIsNorwegian
        func text(_ en: String, _ no: String) -> String { norwegian ? no : en }

        let suggestions = [
            text("Can you plan a workout for today?", "Kan du planlegge en økt for i dag?"),
            text("Can you create a training plan for me?", "Kan du lage en treningsplan til meg?")
        ]
        switch found.kind {
        case .greeting:
            return Reply(text: text(
                "Hi! Is there anything I can help you with? I can plan a workout, create a training plan or answer questions about training and recovery.",
                "Hei! Er det noe jeg kan hjelpe deg med? Jeg kan planlegge en økt, lage en treningsplan eller svare på spørsmål om trening og restitusjon."),
                questions: suggestions)
        case .howAreYou:
            return Reply(text: text(
                "Thanks for asking! I'm ready to help. What would you like to do today?",
                "Takk som spør! Jeg er klar til å hjelpe. Hva har du lyst til å gjøre i dag?"),
                questions: suggestions)
        case .thanks:
            return Reply(text: text(
                "You're welcome! Is there anything else I can help you with?",
                "Bare hyggelig! Er det noe mer jeg kan hjelpe deg med?"),
                questions: [])
        case .goodbye:
            return Reply(text: text(
                "Bye for now! Just write to me when you need help with your training.",
                "Ha det bra! Bare skriv til meg når du trenger hjelp med treningen."),
                questions: [])
        case .abilities:
            return Reply(text: text(
                "I'm your training coach in ATHLTH. I can plan a workout, create a training plan, go through your plan and goals, and answer questions about training and recovery. What do you need help with?",
                "Jeg er treningscoachen din i ATHLTH. Jeg kan planlegge en økt, lage en treningsplan, gå gjennom planen og målene dine og svare på spørsmål om trening og restitusjon. Hva trenger du hjelp med?"),
                questions: suggestions)
        }
    }

    /// `norwegian` is nil when the words are the same in both languages.
    private static func match(_ message: String) -> (kind: Kind, norwegian: Bool?)? {
        guard message.count <= 80 else { return nil }
        let ignored: Set<String> = ["coach", "athlth", "igjen", "again"]
        let words = message.precomposedStringWithCanonicalMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !ignored.contains($0) }
        var rest = words.joined(separator: " ")
        guard !rest.isEmpty else { return nil }

        // Whole phrases first: "god natt" and "hva skjer" are no greetings.
        if let kind = norwegianPhrases[rest] { return (kind, true) }
        if let kind = englishPhrases[rest] { return (kind, false) }

        let greetings: [(words: [String], norwegian: Bool?)] = [
            (norwegianGreetings, true), (englishGreetings, false), (sharedGreetings, nil)
        ]
        for group in greetings {
            // The lists hold the longest greetings first.
            guard let greeting = group.words.first(where: { rest == $0 || rest.hasPrefix($0 + " ") })
            else { continue }
            rest = String(rest.dropFirst(greeting.count)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return (.greeting, group.norwegian) }
            if let kind = norwegianPhrases[rest] { return (kind, true) }
            if let kind = englishPhrases[rest] { return (kind, false) }
            return nil
        }
        return nil
    }
}

/// A Coach answer must say something. The small on-device model sometimes
/// returns nothing but a question of its own.
enum ATHLTHCoachAnswerQuality {
    static func isOnlyQuestions(_ answer: String) -> Bool {
        var text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasSuffix("?") else { return false }
        // "Hei. Hvordan kan du …?" is still only a question.
        for greeting in ["Hei", "Hallo", "Hi", "Hello"] where text.hasPrefix(greeting) {
            let rest = text.dropFirst(greeting.count)
            if let first = rest.first, ".!,".contains(first) {
                text = rest.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        let sentences = text.replacingOccurrences(
            of: #"([.!?])\s+"#, with: "$1\n", options: .regularExpression)
            .split(whereSeparator: \.isNewline)
        return !sentences.isEmpty && sentences.allSatisfy { $0.hasSuffix("?") }
    }
}
