import Foundation

/// Saves and loads `StudyData` as JSON.
public enum StudyFile {
    public enum LoadError: Error { case newerSchema(Int) }

    public static func encode(_ data: StudyData) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(data)
    }

    public static func decode(_ bytes: Data) throws -> StudyData {
        // Read the schema first so a future version can migrate older files here.
        struct Header: Decodable { var schema: Int }
        let header = try JSONDecoder().decode(Header.self, from: bytes)
        guard header.schema <= StudyData.currentSchema else { throw LoadError.newerSchema(header.schema) }
        return try JSONDecoder().decode(StudyData.self, from: bytes)
    }

    public static func load(_ url: URL) throws -> StudyData {
        try decode(Data(contentsOf: url))
    }

    public static func save(_ data: StudyData, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(data).write(to: url, options: .atomic)
    }
}

/// The starter deck shown on first launch, so there's something to review on day one.
public enum SampleDeck {
    public static let title = "How to learn anything"

    public static let cards: [(String, String)] = [
        ("What is active recall?",
         "Pulling an answer out of memory instead of rereading. Each effortful retrieval strengthens the memory (the testing effect)."),
        ("Why does spaced repetition beat cramming?",
         "Reviewing just as you're about to forget resets the forgetting curve at a higher level. Crammed facts fade within days."),
        ("The Feynman technique in one line?",
         "Explain it in plain words as if to a 12-year-old; wherever you reach for jargon, you've found a gap."),
        ("What is interleaving?",
         "Mixing topics or problem types in one session, so you practise choosing the right method, not just applying it."),
        ("What makes practice 'deliberate'?",
         "Working at the edge of your ability on one weakness, with fast feedback, then repeating."),
        ("What is elaboration?",
         "Asking why and how, and linking new ideas to what you already know, so the memory has more hooks."),
        ("What is dual coding?",
         "Pairing words with visuals (diagrams, timelines) so the idea is stored two ways."),
        ("What is the protégé effect?",
         "Preparing to teach something makes you organise and understand it better than studying for yourself."),
        ("Why are rereading and highlighting weak?",
         "They feel fluent (familiarity) but involve no retrieval, so little sticks: the illusion of competence."),
        ("How should you answer a flashcard in Recall?",
         "Say or type your answer before revealing, then grade honestly: Again if you missed it, Good if you got it."),
    ]

    public static func make(now: Date = Date()) -> (Source, [Card]) {
        let source = Source(title: title, kind: .deck, added: now)
        let cards = Self.cards.enumerated().map { i, qa in
            Card(front: qa.0, back: qa.1, sourceID: source.id, created: now.addingTimeInterval(Double(i)))
        }
        return (source, cards)
    }
}
