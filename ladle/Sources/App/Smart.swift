import Foundation
import Vision
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's language model on the iPhone itself. Free, private, and works offline. Needs iOS 26 and Apple Intelligence.
enum Smart {
    enum State { case ready, off(String) }

    static var state: State {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case .unavailable(.appleIntelligenceNotEnabled): return .off("Turn on Apple Intelligence in the Settings app to use this.")
            case .unavailable(.modelNotReady): return .off("Apple Intelligence is still downloading. Try again later.")
            case .unavailable: return .off("This iPhone doesn't support Apple Intelligence.")
            }
        }
        #endif
        return .off("Needs iOS 26 or newer with Apple Intelligence.")
    }
    static var isReady: Bool { if case .ready = state { return true } else { return false } }

    /// Sorts a messy caption or page into a recipe. Anything that isn't in the source is thrown away.
    static func recipe(from text: String) async -> Found? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), isReady {
            // The model reads about 4,000 tokens at once, its answer included.
            let source = String(text.prefix(6500))
            let session = LanguageModelSession(instructions: """
            You copy recipes out of messy text. Copy the ingredients and steps that the text gives, in its own words and amounts. \
            Never add an ingredient, amount or step that the text doesn't mention. If the text has no recipe, return empty lists.
            """)
            guard let out = try? await session.respond(to: "Text:\n" + source, generating: Draft.self).content else { return nil }
            let said = Set(words(source))
            func isThere(_ s: String, _ share: Double) -> Bool {
                let w = words(s)
                return !w.isEmpty && Double(w.filter(said.contains).count) >= Double(w.count) * share
            }
            var r = Recipe(title: out.title)
            r.ingredients = out.ingredients.filter { isThere($0, 0.99) }.map { Line($0) }
            r.steps = out.steps.filter { isThere($0, 0.7) }.map { Line($0) }
            if let n = out.servings, n > 0, n < 100, said.contains(String(n)) { r.servings = Double(n) }
            return r.ingredients.isEmpty ? nil : Found(recipe: r, image: nil, isExact: false, servingsGuessed: out.servings == nil)
        }
        #endif
        return nil
    }

    private static func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// A conversation about one recipe.
    @MainActor
    final class Helper: ObservableObject {
        @Published var said: [(question: String, answer: String?)] = []
        @Published var isThinking = false
        private let recipe: String
        private var session: Any?
        init(_ r: Recipe, system: UnitSystem) { recipe = String(r.plainText(system: system).prefix(5000)) }

        func ask(_ q: String) async {
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *), isReady {
                isThinking = true
                defer { isThinking = false }
                said.append((q, nil))
                let s = session as? LanguageModelSession ?? LanguageModelSession(instructions: """
                You help someone who is cooking this recipe. Answer in at most three short sentences. Say so if you aren't sure. \
                For food safety, give the cautious answer.

                \(recipe)
                """)
                session = s
                do { said[said.count - 1].answer = try await s.respond(to: q).content } catch {
                    // Usually a conversation that got too long, so the next question starts afresh.
                    session = nil
                    said[said.count - 1].answer = "That didn't work. Ask it again in other words."
                }
            }
            #endif
        }
    }

    /// Reads the writing in a photo, top to bottom.
    static func read(_ image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        let turn = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(cgImage: cg, orientation: turn).perform([request])
            let lines = (request.results ?? []).compactMap { o in o.topCandidates(1).first.map { (text: $0.string, box: o.boundingBox) } }
            return order(lines).joined(separator: "\n")
        }.value
    }

    /// Puts pieces on one height together, so "2 cups" and "flour" in two columns make one line. Two real columns of text are read one after the other.
    static func order(_ lines: [(text: String, box: CGRect)]) -> [String] {
        guard !lines.isEmpty else { return [] }
        // The middle line that the fewest pieces cross.
        let middle = stride(from: 0.36, through: 0.64, by: 0.02).min { a, b in
            func crossing(_ x: CGFloat) -> Int { lines.filter { $0.box.minX < x && $0.box.maxX > x }.count }
            return (crossing(a), abs(a - 0.5)) < (crossing(b), abs(b - 0.5))
        }!
        let left = lines.filter { $0.box.maxX <= middle }, right = lines.filter { $0.box.minX >= middle }, across = lines.filter { $0.box.minX < middle && $0.box.maxX > middle }
        // A column of amounts ("2 cups") beside one of foods is a table, to be read across.
        func length(_ l: [(text: String, box: CGRect)]) -> Int { l.reduce(0) { $0 + $1.text.count } / max(1, l.count) }
        if left.count > 2, right.count > 2, across.count * 4 < lines.count, length(left) > 9, length(right) > 9 {
            let top = across.map(\.box.minY).max() ?? 1, heads = lines.filter { $0.box.minY >= top - 0.001 }, rest = lines.filter { $0.box.minY < top - 0.001 }
            return rows(heads) + rows(rest.filter { $0.box.midX < middle }) + rows(rest.filter { $0.box.midX >= middle })
        }
        return rows(lines)
    }

    private static func rows(_ lines: [(text: String, box: CGRect)]) -> [String] {
        var out: [[(text: String, box: CGRect)]] = []
        for l in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = out.last?.last, abs(last.box.midY - l.box.midY) < min(last.box.height, l.box.height) * 0.5 { out[out.count - 1].append(l) } else { out.append([l]) }
        }
        return out.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct Draft {
    @Guide(description: "The dish's name, a few words") var title: String
    @Guide(description: "How many people it serves, only if the text says so") var servings: Int?
    @Guide(description: "Every ingredient with its amount, one per entry, copied from the text") var ingredients: [String]
    @Guide(description: "The cooking steps in order, copied from the text") var steps: [String]
}
#endif

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up; case .down: self = .down; case .left: self = .left; case .right: self = .right
        case .upMirrored: self = .upMirrored; case .downMirrored: self = .downMirrored; case .leftMirrored: self = .leftMirrored; case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
