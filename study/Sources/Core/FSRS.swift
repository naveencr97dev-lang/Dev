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
    /// Spreads day intervals by a few percent (deterministic per card and review), so cards
    /// learned together don't stay bunched on the same days. Ranges as in Anki.
    public var fuzz = true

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

    /// Days (unrounded) until recall falls to the desired retention.
    public func exactInterval(stability s: Double) -> Double {
        s / Self.factor * (pow(desiredRetention, 1 / Self.decay) - 1)
    }

    /// Whole days until recall falls to the desired retention.
    public func interval(stability s: Double) -> Int {
        min(max(Int(exactInterval(stability: s).rounded()), 1), maximumInterval)
    }

    // MARK: Fuzz

    /// How far either side an interval may move: none under 2.5 days, then 1 day plus 15% of the
    /// days from 2.5 to 7, 10% from 7 to 20, and 5% beyond 20.
    public static func fuzzDelta(_ interval: Double) -> Double {
        guard interval >= 2.5 else { return 0 }
        let ranges: [(Double, Double, Double)] = [(2.5, 7, 0.15), (7, 20, 0.1), (20, .greatestFiniteMagnitude, 0.05)]
        return ranges.reduce(1.0) { d, r in d + r.2 * max(0, min(interval, r.1) - r.0) }
    }

    /// The fuzzed whole-day interval for a factor in 0..<1.
    public static func fuzzed(_ interval: Double, factor: Double, maximum: Int) -> Int {
        let ivl = min(max(interval, 1), Double(maximum))
        let delta = fuzzDelta(ivl)
        let lower = min(max(Int((ivl - delta).rounded()), 1), maximum)
        var upper = min(max(Int((ivl + delta).rounded()), 1), maximum)
        if upper == lower && upper > 2 && upper < maximum { upper = lower + 1 }
        return lower + Int((factor * Double(1 + upper - lower)).rounded(.down))
    }

    /// A stable 0..<1 factor from the card and its review count, so a preview and the answer agree.
    static func fuzzFactor(_ card: Card) -> Double {
        var seed: UInt64 = UInt64(truncatingIfNeeded: card.reps) &* 0x9E3779B97F4A7C15
        withUnsafeBytes(of: card.id.uuid) { for b in $0 { seed = (seed ^ UInt64(b)) &* 0x100000001B3 } }
        // SplitMix64 finaliser.
        var z = seed &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z >> 11) / Double(UInt64(1) << 53)
    }

    func dayInterval(_ stability: Double, card: Card) -> Int {
        guard fuzz else { return interval(stability: stability) }
        return Self.fuzzed(exactInterval(stability: stability), factor: Self.fuzzFactor(card), maximum: maximumInterval)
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
            c.due = now.addingTimeInterval(Double(dayInterval(c.stability, card: card)) * 86400)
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
