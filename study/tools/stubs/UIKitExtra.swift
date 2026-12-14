// Extra UIKit stand-ins used by Recall.
open class UIView { public init() {} }
public enum UIKeyboardType { case `default`, numberPad, decimalPad }
public class UIColor {
    public static let secondarySystemBackground = UIColor(), systemBackground = UIColor()
}
// Apple-only Foundation API (security-scoped files from the document picker).
extension URL {
    public func startAccessingSecurityScopedResource() -> Bool { false }
    public func stopAccessingSecurityScopedResource() {}
}
