// Extra SwiftUI stand-ins used by Recall (added on top of tools/typecheck/SwiftUI.swift).
// Signatures follow Apple's iOS 17 SDK closely enough to catch our own mistakes.
import UIKit
import UniformTypeIdentifiers

public struct TabView<SelectionValue: Hashable, C: View>: View {
    public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError() }
}

public struct UIViewRepresentableContext<R> {}
@MainActor public protocol UIViewRepresentable: View where Body == Never {
    associatedtype UIViewType: UIView
    typealias Context = UIViewRepresentableContext<Self>
    func makeUIView(context: Context) -> UIViewType
    func updateUIView(_ uiView: UIViewType, context: Context)
}
extension UIViewRepresentable { public var body: Never { fatalError() } }

public struct LabeledContent<L: View, C: View>: View { public var body: Never { fatalError() } }
extension LabeledContent where L == Text, C == Text {
    public init(_ title: String, value: String) {}
}

extension ProgressView {
    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) {}
}

extension TextField {
    public init(_ title: String, text: Binding<String>, axis: Axis) {}
}

@propertyWrapper public struct FocusState<Value: Hashable> {
    public init() where Value == Bool {}
    public var wrappedValue: Value { get { fatalError() } nonmutating set {} }
    public var projectedValue: FocusBinding<Value> { fatalError() }
}
public struct FocusBinding<Value: Hashable> {}

public struct ScrollDismissesKeyboardMode { public static let interactively = Self(), immediately = Self(), never = Self() }

public protocol LabelStyle {}
public struct TitleAndIconLabelStyle: LabelStyle {}
extension LabelStyle where Self == TitleAndIconLabelStyle { public static var titleAndIcon: TitleAndIconLabelStyle { .init() } }

public struct BorderedButtonStyle: PrimitiveButtonStyle {}
public struct BorderedProminentButtonStyle: PrimitiveButtonStyle {}
extension PrimitiveButtonStyle where Self == BorderedButtonStyle { public static var bordered: BorderedButtonStyle { .init() } }
extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle { public static var borderedProminent: BorderedProminentButtonStyle { .init() } }

extension ToolbarItemPlacement {
    public static let cancellationAction = ToolbarItemPlacement.automatic
    public static let confirmationAction = ToolbarItemPlacement.automatic
}

extension Color {
    public init(_ c: UIColor) { self.init(white: 0) }
}





extension View {
    public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> _Mod { _Mod() }
    public func swipeActions<C: View>(edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true,
                                      @ViewBuilder content: () -> C) -> _Mod { _Mod() }
    public func searchable(text: Binding<String>, prompt: String) -> _Mod { _Mod() }
    public func focused(_ condition: FocusBinding<Bool>) -> _Mod { _Mod() }
    public func scrollDismissesKeyboard(_ m: ScrollDismissesKeyboardMode) -> _Mod { _Mod() }
    public func labelStyle<S: LabelStyle>(_ s: S) -> _Mod { _Mod() }
    public func background<S: ShapeStyle, T: Shape>(_ s: S, in shape: T) -> _Mod { _Mod() }
    public func monospacedDigit() -> _Mod { _Mod() }
    public func lineLimit(_ r: ClosedRange<Int>) -> _Mod { _Mod() }
    public func keyboardType(_ k: UIKeyboardType) -> _Mod { _Mod() }
    public func sheet<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                   @ViewBuilder content: @escaping (Item) -> C) -> _Mod { _Mod() }
    public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ action: @escaping (V, V) -> Void) -> _Mod { _Mod() }
    public func ignoresSafeArea(edges: Edge.Set) -> _Mod { _Mod() }
    public func accessibilityLabel(_ s: String) -> _Mod { _Mod() }
    public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
                             onCompletion: @escaping (Result<[URL], any Error>) -> Void) -> _Mod { _Mod() }
}
public enum HorizontalEdge { case leading, trailing }

// MARK: - Added for the EPUB/PDF reader (v0.2)

public protocol ToolbarContent {}
public struct _ToolbarContentWrap: ToolbarContent {}
@resultBuilder public struct ToolbarContentBuilder {
    public static func buildExpression<V: View>(_ v: V) -> _ToolbarContentWrap { _ToolbarContentWrap() }
    public static func buildBlock<each C: ToolbarContent>(_ c: repeat each C) -> _ToolbarContentWrap { _ToolbarContentWrap() }
}
public struct ToolbarItemGroup<C: View>: View {
    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C) {}
    public var body: Never { fatalError() }
}
extension Menu {
    public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L, primaryAction: @escaping () -> Void) {}
}
extension List {
    public init<D: RandomAccessCollection, R: View>(_ data: D, @ViewBuilder rowContent: @escaping (D.Element) -> R)
        where D.Element: Identifiable, C == ForEach<D, D.Element.ID, R> {}
}
extension Image {
    public init(uiImage: UIImage) { self.init("") }
    public func resizable() -> Image { self }
}
public enum ContentMode { case fit, fill }
public struct PresentationDetent: Hashable {
    public static let medium = PresentationDetent(), large = PresentationDetent()
    public static func height(_ h: CGFloat) -> PresentationDetent { PresentationDetent() }
}
public protocol ListStyle {}
public struct PlainListStyle: ListStyle {}
extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { .init() } }
public struct SubmitTriggers { public static let search = SubmitTriggers(), text = SubmitTriggers() }
extension UIColor {
    public convenience init(_ c: Color) { self.init() }
}
extension View {
    public func toolbar<C: ToolbarContent>(content: () -> C) -> _Mod { _Mod() }
    public func onOpenURL(perform: @escaping (URL) -> Void) -> _Mod { _Mod() }
    public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> _Mod { _Mod() }
    public func presentationDetents(_ d: Set<PresentationDetent>) -> _Mod { _Mod() }
    public func listStyle<S: ListStyle>(_ s: S) -> _Mod { _Mod() }
    public func onSubmit(of triggers: SubmitTriggers = .text, _ action: @escaping () -> Void) -> _Mod { _Mod() }
    public func scaledToFill() -> _Mod { _Mod() }
    public func scaledToFit() -> _Mod { _Mod() }
    public func aspectRatio(_ r: CGFloat? = nil, contentMode: ContentMode) -> _Mod { _Mod() }
}
extension EnvironmentValues {
    public var colorScheme: ColorScheme { get { .light } set {} }
}

// MARK: - Layout protocol pieces (v0.3)

public struct ProposedViewSize: Hashable {
    public var width: CGFloat?
    public var height: CGFloat?
    public static let unspecified = ProposedViewSize(width: nil, height: nil)
}
public struct LayoutSubview {
    public func sizeThatFits(_ p: ProposedViewSize) -> CGSize { .zero }
    public func place(at: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {}
}
public struct LayoutSubviews: RandomAccessCollection {
    public var startIndex: Int { 0 }
    public var endIndex: Int { 0 }
    public subscript(i: Int) -> LayoutSubview { LayoutSubview() }
}
extension Layout {
    public typealias Subviews = LayoutSubviews
    public func callAsFunction<V: View>(@ViewBuilder _ content: () -> V) -> _Mod { _Mod() }
}
extension UIColor {
    public static let tertiarySystemFill = UIColor()
}
// SwiftUI's attribute scope on AttributedString (foreground colour, font).
extension AttributedString {
    public var foregroundColor: Color? { get { nil } set {} }
    public var font: Font? { get { nil } set {} }
}
extension Text {
    public init(_ a: AttributedString) { self.init("") }
}
