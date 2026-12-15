// Minimal PDFKit stand-in for the Linux type-check.
@_exported import Foundation
import UIKit

public struct PDFDocumentAttribute: Hashable, Sendable {
    public static let titleAttribute = PDFDocumentAttribute(), authorAttribute = PDFDocumentAttribute()
}
public enum PDFDisplayBox { case mediaBox, cropBox }
public struct PDFAnnotationSubtype: Hashable { public static let highlight = PDFAnnotationSubtype() }
open class PDFAnnotation {
    public init(bounds: CGRect, forType: PDFAnnotationSubtype, withProperties: [AnyHashable: Any]?) {}
    open var color: UIColor = UIColor()
    open var userName: String?
}
open class PDFPage {
    open var string: String? { nil }
    open func selection(for range: NSRange) -> PDFSelection? { nil }
    open func thumbnail(of size: CGSize, for box: PDFDisplayBox) -> UIImage { fatalError() }
    open func addAnnotation(_ a: PDFAnnotation) {}
    open func removeAnnotation(_ a: PDFAnnotation) {}
}
open class PDFSelection {
    open var string: String? { nil }
    open var pages: [PDFPage] { [] }
    open func bounds(for page: PDFPage) -> CGRect { .zero }
    open func selectionsByLine() -> [PDFSelection] { [] }
}
open class PDFDestination { open var page: PDFPage? { nil } }
open class PDFOutline {
    open var numberOfChildren: Int { 0 }
    open func child(at i: Int) -> PDFOutline? { nil }
    open var label: String? { nil }
    open var destination: PDFDestination? { nil }
}
open class PDFDocument {
    public init?(url: URL) {}
    open var pageCount: Int { 0 }
    open var documentAttributes: [AnyHashable: Any]? { nil }
    open func page(at index: Int) -> PDFPage? { nil }
    open func index(for page: PDFPage) -> Int { 0 }
    open var outlineRoot: PDFOutline? { nil }
}
public enum PDFDisplayMode { case singlePage, singlePageContinuous, twoUp, twoUpContinuous }
public enum PDFDisplayDirection { case vertical, horizontal }
open class PDFView: UIView {
    public override init() {}
    open var document: PDFDocument?
    open var autoScales = false
    open var displayMode: PDFDisplayMode = .singlePageContinuous
    open var displayDirection: PDFDisplayDirection = .vertical
    open var currentPage: PDFPage? { nil }
    open var currentSelection: PDFSelection? { nil }
    open func go(to page: PDFPage) {}
    open func go(to selection: PDFSelection) {}
    open func usePageViewController(_ use: Bool, withViewOptions: [AnyHashable: Any]?) {}
    open func clearSelection() {}
    open func setCurrentSelection(_ s: PDFSelection?, animate: Bool) {}
}
extension Notification.Name {
    public static let PDFViewPageChanged = Notification.Name("PDFViewPageChanged")
    public static let PDFViewSelectionChanged = Notification.Name("PDFViewSelectionChanged")
    public static let PDFViewAnnotationHit = Notification.Name("PDFViewAnnotationHit")
}
