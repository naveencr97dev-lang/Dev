import Foundation

/// FSRS-4.5 spaced-repetition scheduler (Free Spaced Repetition Scheduler, open-spaced-repetition).
/// It models each card's memory with a stability (days until recall drops to 90%) and a
/// difficulty (1...10), and schedules the next review for the desired retention.
public struct FSRS: Sendable {
    /// Default FSRS-4.5 weights.
    public var w: [Double] = [0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474,
                              0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755]
    public var desiredRetention: Double
    public var maximumInterval: Int = 36500

    /// Same-day steps for cards still being learned.
    public static let againStep: TimeInterval = 60          // 1 minute
    public static let hardStep: TimeInterval = 5 * 60       // 5 minutes
    public static let relearnStep: TimeInterval = 10 * 60   // 10 minutes

    static let decay = -0.5
    static let factor = 19.0 / 81.0

    public init(desiredRetention: Double = 0.9) {
        self.desiredRetention = desiredRetention
    }

    // MARK: Memory model

    /// Chance of recall after `days` with stability `s`.
    public func retrievability(days: Double, stability s: Double) -> Double {
        guard s > 0 else { return 0 }
        return pow(1 + Self.factor * days / s, Self.decay)
    }

    /// Whole days until recall falls to the desired retention.
    public func interval(stability s: Double) -> Int {
        let i = s / Self.factor * (pow(desiredRetention, 1 / Self.decay) - 1)
        return min(max(Int(i.rounded()), 1), maximumInterval)
    }

    func initStability(_ r: Rating) -> Double { max(w[r.rawValue - 1], 0.1) }

    func initDifficulty(_ r: Rating) -> Double { clampD(w[4] - Double(r.rawValue - 3) * w[5]) }

    func nextDifficulty(_ d: Double, _ r: Rating) -> Double {
        let next = d - w[6] * Double(r.rawValue - 3)
        return clampD(w[7] * w[4] + (1 - w[7]) * next)   // mean reversion
    }

    func recallStability(d: Double, s: Double, r: Double, rating: Rating) -> Double {
        let hardPenalty = rating == .hard ? w[15] : 1
        let easyBonus = rating == .easy ? w[16] : 1
        return s * (1 + exp(w[8]) * (11 - d) * pow(s, -w[9]) * (exp((1 - r) * w[10]) - 1) * hardPenalty * easyBonus)
    }

    func forgetStability(d: Double, s: Double, r: Double) -> Double {
        w[11] * pow(d, -w[12]) * (pow(s + 1, w[13]) - 1) * exp((1 - r) * w[14])
    }

    private func clampD(_ d: Double) -> Double { min(max(d, 1), 10) }

    // MARK: Scheduling

    /// What the card becomes for each of the four answers. Intervals are kept in order
    /// (Hard ≤ Good < Easy) so the buttons never contradict each other.
    public func preview(_ card: Card, now: Date) -> [Rating: Card] {
        var out: [Rating: Card] = [:]
        for r in Rating.allCases { out[r] = raw(card, rating: r, now: now) }

        // Keep day intervals ordered for the graduated answers.
        func days(_ c: Card) -> Int { Int((c.due.timeIntervalSince(now) / 86400).rounded()) }
        if var hard = out[.hard], var good = out[.good], var easy = out[.easy], good.state == .review {
            if hard.state == .review, days(hard) > days(good) {
                hard.due = now.addingTimeInterval(Double(days(good)) * 86400)
                out[.hard] = hard
            }
            let floorGood = hard.state == .review ? days(hard) + 1 : 1
            if days(good) < floorGood {
                good.due = now.addingTimeInterval(Double(floorGood) * 86400)
                out[.good] = good
            }
            if days(easy) <= days(good) {
                easy.due = now.addingTimeInterval(Double(days(good) + 1) * 86400)
                out[.easy] = easy
            }
        }
        return out
    }

    /// The card after answering `rating` at `now`.
    public func schedule(_ card: Card, rating: Rating, now: Date) -> Card {
        preview(card, now: now)[rating] ?? card
    }

    private func raw(_ card: Card, rating: Rating, now: Date) -> Card {
        var c = card
        if card.state == .new {
            c.stability = initStability(rating)
            c.difficulty = initDifficulty(rating)
        } else {
            let elapsed = card.lastReview.map { max(0, now.timeIntervalSince($0) / 86400) } ?? 0
            let r = retrievability(days: elapsed, stability: card.stability)
            if rating == .again {
                c.stability = min(forgetStability(d: card.difficulty, s: card.stability, r: r), card.stability)
                if card.state == .review { c.lapses += 1 }
            } else {
                c.stability = recallStability(d: card.difficulty, s: card.stability, r: r, rating: rating)
            }
            c.difficulty = nextDifficulty(card.difficulty, rating)
        }
        c.reps += 1
        c.lastReview = now

        switch (card.state, rating) {
        case (.review, .again), (.relearning, .again):
            c.state = .relearning
            c.due = now.addingTimeInterval(Self.relearnStep)
        case (_, .again):
            c.state = .learning
            c.due = now.addingTimeInterval(Self.againStep)
        case (.new, .hard):
            c.state = .learning
            c.due = now.addingTimeInterval(Self.hardStep)
        default:
            c.state = .review
            c.due = now.addingTimeInterval(Double(interval(stability: c.stability)) * 86400)
        }
        return c
    }
}

/// Short label for a wait: "1m", "10m", "3h", "4d", "2mo", "1.5y".
public func intervalLabel(from now: Date, to due: Date) -> String {
    let s = max(0, due.timeIntervalSince(now))
    if s < 3600 { return "\(max(1, Int((s / 60).rounded())))m" }
    if s < 86400 { return "\(Int((s / 3600).rounded()))h" }
    let d = s / 86400
    if d < 30 { return "\(Int(d.rounded()))d" }
    if d < 365 { return "\(Int((d / 30).rounded()))mo" }
    let y = (d / 365 * 10).rounded() / 10
    return y == y.rounded() ? "\(Int(y))y" : "\(y)y"
}
