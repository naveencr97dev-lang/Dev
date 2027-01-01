import SwiftUI
import UniformTypeIdentifiers

/// Cream paper, one blue for everything you can tap, warm yellow for what's chosen.
enum Theme {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) })
    }
    static let paper = dynamic(0xF8F7F2, 0x171513)
    static let card = dynamic(0xFFFFFF, 0x24211E)
    static let sand = dynamic(0xEFEBE0, 0x322E29)
    static let ink = dynamic(0x1E1712, 0xF4EFE6)
    static let soft = dynamic(0x6B625A, 0xB3AAA0)
    static let line = dynamic(0xE4DFD3, 0x3A3530)
    /// Dark enough for white text on it and for small text on paper.
    static let blue = dynamic(0x2F6FC9, 0x7DB0F2)
    static let onBlue = dynamic(0xFFFFFF, 0x12243B)
    static let yellow = dynamic(0xFFDB6B, 0xE9BE3C)
    static let tiles = [dynamic(0xFFE08A, 0x6B5620), dynamic(0xBFD8F8, 0x2C4A70), dynamic(0xCBE8A4, 0x42592A), dynamic(0xF9C6A0, 0x6E4324), dynamic(0xDFC6F0, 0x533A68)]

    static func tint(_ m: Meal) -> Color {
        switch m { case .breakfast: return tiles[0]; case .lunch: return tiles[1]; case .dinner: return tiles[4]; case .snack: return tiles[2] }
    }
    static func title(_ style: Font.TextStyle) -> Font { .system(style, design: .serif).weight(.medium) }
    static let radius: CGFloat = 12
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).frame(maxWidth: .infinity, minHeight: 50).background(Theme.blue.opacity(on ? 1 : 0.4)).foregroundStyle(Theme.onBlue)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius)).opacity(c.isPressed ? 0.8 : 1)
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 44).background(Theme.sand).foregroundStyle(Theme.ink)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius)).opacity(c.isPressed ? 0.7 : 1)
    }
}

/// A choice that can be on or off.
struct Chip: View {
    let text: String, on: Bool, tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Text(text).font(.subheadline.weight(on ? .semibold : .regular)).padding(.horizontal, 14).frame(minHeight: 36)
                .background(on ? Theme.yellow : Theme.sand).foregroundStyle(on ? Color(UIColor(rgb: 0x1E1712)) : Theme.ink).clipShape(Capsule())
                .padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A recipe's photo, or its name on a coloured cover.
struct Cover: View {
    @EnvironmentObject private var app: AppModel
    let recipe: Recipe
    var small = false
    var body: some View {
        Color.clear.overlay {
            if let image = app.photo(recipe.photo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.tiles[Int(recipe.id.uuid.0) % Theme.tiles.count]
                    Text(small ? String(recipe.title.prefix(1)) : recipe.title).font(small ? Theme.title(.title2) : Theme.title(.title3)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center).minimumScaleFactor(0.6).padding(small ? 4 : 16)
                }
            }
        }.clipped().accessibilityHidden(true)
    }
}

struct Empty: View {
    let icon: String, title: String, text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.largeTitle).foregroundStyle(Theme.soft)
            Text(title).font(Theme.title(.title3)).foregroundStyle(Theme.ink)
            Text(text).font(.subheadline).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
        }.padding(24).frame(maxWidth: 420)
    }
}

/// Lays chips out in rows.
struct Flow: Layout {
    var spacing: CGFloat = 8
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, wide: CGFloat = 0, at: [CGPoint] = []
        for s in subviews {
            let size = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += tall + spacing; tall = 0 }
            at.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            wide = max(wide, x - spacing)
            tall = max(tall, size.height)
        }
        return (CGSize(width: wide, height: y + tall), at)
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { rows(p.width ?? 320, subviews).0 }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, at) in zip(subviews, rows(b.width, subviews).1) {
            s.place(at: CGPoint(x: b.minX + at.x, y: b.minY + at.y), proposal: ProposedViewSize(width: b.width, height: nil))
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// The system file picker, asked for copies: re-signed apps may not open files in place.
struct FilePicker: UIViewControllerRepresentable {
    let types: [UTType], onPick: ([URL]) -> Void
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(_ onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onPick(urls) }
    }
    func makeCoordinator() -> Coordinator { Coordinator(onPick) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let c = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIDocumentPickerViewController, context: Context) {}
}

struct Shared: Identifiable { let id = UUID(); let items: [Any] }
