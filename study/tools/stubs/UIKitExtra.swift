// Extra UIKit stand-ins used by Recall.
open class UIView: NSObject {
    public override init() {}
    open var backgroundColor: UIColor?
    open var isOpaque = true
}
public enum UIKeyboardType { case `default`, numberPad, decimalPad }
public class UIColor {
    public init() {}
    public static let secondarySystemBackground = UIColor(), systemBackground = UIColor()
}
// Apple-only Foundation API (security-scoped files from the document picker).
extension URL {
    public func startAccessingSecurityScopedResource() -> Bool { false }
    public func stopAccessingSecurityScopedResource() {}
}
open class UIScrollView: UIView {
    public enum ContentInsetAdjustmentBehavior { case automatic, never, always, scrollableAxes }
    public enum IndicatorStyle { case `default`, black, white }
    open var contentInsetAdjustmentBehavior: ContentInsetAdjustmentBehavior = .automatic
    open var indicatorStyle: IndicatorStyle = .default
}
open class UIImage {
    public init?(data: Data) {}
    public init?(contentsOfFile: String) {}
    open var size: CGSize { .zero }
    open func draw(in rect: CGRect) {}
    open func jpegData(compressionQuality: CGFloat) -> Data? { nil }
}
open class UIGraphicsImageRendererFormat { public init() {}; open var scale: CGFloat = 1 }
open class UIGraphicsImageRendererContext {}
open class UIGraphicsImageRenderer {
    public init(size: CGSize, format: UIGraphicsImageRendererFormat) {}
    open func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage { fatalError() }
}
extension UIColor {
    public static let systemYellow = UIColor(), systemGreen = UIColor(), systemBlue = UIColor()
    public static let systemPink = UIColor(), systemPurple = UIColor()
    public func withAlphaComponent(_ a: CGFloat) -> UIColor { self }
}
extension UIApplication {
    public func open(_ url: URL, options: [String: Any] = [:], completionHandler: ((Bool) -> Void)? = nil) {}
}
