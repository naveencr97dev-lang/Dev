import AudioToolbox
import AVFoundation
import SwiftUI

/// One step at a time, in type you can read from across the counter. The screen stays on.
struct CookView: View {
    let recipe: Recipe, scale: Double
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var step = 0
    @State private var showsList = false
    @State private var used: Set<UUID> = []
    /// Reads each step out, for when hands are full of dough.
    @AppStorage("readsAloud") private var reads = false
    @State private var voice = AVSpeechSynthesizer()

    private var steps: [(part: String?, line: Line)] {
        var part: String?, out: [(String?, Line)] = []
        for l in recipe.steps { if l.isHeading { part = l.text } else { out.append((part, l)) } }
        return out
    }

    /// The ingredients a step mentions, with their amounts.
    private func needed(_ text: String) -> [Line] {
        let said = Set(Food.words(text))
        return recipe.ingredients.filter { l in
            guard !l.isHeading else { return false }
            let i = Ingredient(l.text), names = ([i.food?.name].compactMap { $0 } + [i.name]).map { Food.words($0) }
            guard i.amount != nil else { return false }
            return names.contains { n in !n.isEmpty && (n.allSatisfy(said.contains) || (n.last.map { said.contains($0) && $0.count > 3 && Food.find($0) != nil } ?? false)) }
        }
    }

    var body: some View {
        let all = steps, now = all[min(step, all.count - 1)]
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }.accessibilityLabel("Stop cooking")
                Spacer()
                Text("Step \(step + 1) of \(all.count)").font(.subheadline.weight(.medium)).monospacedDigit()
                Spacer()
                Button { reads.toggle(); speak() } label: { Image(systemName: reads ? "speaker.wave.2.fill" : "speaker.slash").font(.headline).frame(width: 44, height: 44) }.accessibilityLabel("Read steps aloud").accessibilityAddTraits(reads ? .isSelected : [])
                Button { showsList = true } label: { Image(systemName: "list.bullet").font(.headline).frame(width: 44, height: 44) }.accessibilityLabel("All ingredients")
            }.padding(.horizontal, 8)
            ProgressView(value: Double(step + 1), total: Double(all.count)).tint(Theme.blue).padding(.horizontal, 16).accessibilityHidden(true)
            TimerBar()
            TabView(selection: $step) {
                ForEach(Array(all.enumerated()), id: \.offset) { n, s in page(s.part, s.line).tag(n) }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 12) {
                Button { withAnimation { step -= 1 } } label: { Image(systemName: "chevron.left").font(.headline).frame(width: 64, height: 56).background(Theme.sand).clipShape(RoundedRectangle(cornerRadius: Theme.radius)) }.disabled(step == 0).accessibilityLabel("Previous step")
                Button(step == all.count - 1 ? "Done cooking" : "Next step") {
                    if step == all.count - 1 { app.update(recipe.id) { $0.cooked.append(Date()) }; app.say("Enjoy your meal"); dismiss() } else { withAnimation { step += 1 } }
                }.buttonStyle(MainButton())
            }.padding(.horizontal, 16).padding(.vertical, height == .compact ? 4 : 12)
        }
        .foregroundStyle(Theme.ink).background(Theme.paper)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; step = min(UserDefaults.standard.integer(forKey: key), all.count - 1); speak() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; voice.stopSpeaking(at: .immediate) }
        // Coming back after a phone call starts where you were.
        .onChange(of: step) { _, n in speak(); UserDefaults.standard.set(n == all.count - 1 ? 0 : n, forKey: key) }
        .sensoryFeedback(.selection, trigger: step)
        .sheet(isPresented: $showsList) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(recipe.ingredients) { l in
                            if l.isHeading { Text(l.text).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12) } else { IngredientRow(line: l, scale: scale, on: used.contains(l.id)) { if used.remove(l.id) == nil { used.insert(l.id) } }; Divider() }
                        }
                    }.padding(16)
                }.background(Theme.paper).navigationTitle("Ingredients").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { showsList = false } }
            }.presentationDetents([.medium, .large])
        }
        .accessibilityIdentifier("cook \(now.line.id)")
    }

    private func speak() {
        voice.stopSpeaking(at: .immediate)
        guard reads, steps.indices.contains(step) else { return }
        // Heard over the extractor fan even with the ring switch off.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        voice.speak(AVSpeechUtterance(string: Measures.temperatures(steps[step].line.text, system: app.system)))
    }

    private var key: String { "step " + recipe.id.uuidString }

    private func page(_ part: String?, _ line: Line) -> some View {
        let uses = needed(line.text), timers = Measures.timers(line.text)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let part { Text(part).font(.headline).foregroundStyle(Theme.soft) }
                Text(Measures.temperatures(line.text, system: app.system)).font(.system(height == .compact ? .title3 : .title2, design: .serif)).lineSpacing(6)
                if !timers.isEmpty {
                    Flow { ForEach(timers, id: \.self) { t in Button { app.start(t.seconds, label(line.text)) } label: { Label("Start \(t.label)", systemImage: "timer") }.buttonStyle(QuietButton()) } }
                }
                if !uses.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(uses) { l in
                            let (a, rest) = Ingredient(l.text).parts(scale: scale, system: app.system)
                            (Text(a).fontWeight(.semibold) + Text(" " + rest)).font(.body)
                        }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                }
            }.padding(height == .compact ? 16 : 24).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func label(_ s: String) -> String { let w = s.split(separator: " "); return w.prefix(5).joined(separator: " ") + (w.count > 5 ? "…" : "") }
}

/// Running timers, each with its step's first words.
struct TimerBar: View {
    @EnvironmentObject private var app: AppModel
    @State private var rung: Set<UUID> = []
    var body: some View {
        if !app.timers.isEmpty {
            TimelineView(.periodic(from: .now, by: 1)) { c in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(app.timers) { t in
                            let left = Int(t.ends.timeIntervalSince(c.date).rounded(.up))
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(left > 0 ? Clock.countdown(left) : "Done").font(.headline).monospacedDigit()
                                    Text(t.label).font(.caption).lineLimit(1)
                                }
                                Button { app.stop(t) } label: { Image(systemName: "xmark").frame(width: 36, height: 44) }.accessibilityLabel("Stop timer")
                            }.padding(.leading, 12).background(Theme.yellow).foregroundStyle(Color(UIColor(rgb: 0x1E1712))).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        }
                    }.padding(.horizontal, 16)
                }
                .onChange(of: c.date) { _, d in
                    for t in app.timers where t.ends <= d && !rung.contains(t.id) { rung.insert(t.id); AudioServicesPlayAlertSound(1005) }
                }
            }.frame(height: 48).padding(.top, 8)
        }
    }
}
