// Minimal PDFKit stand-in for the Linux type-check.
@_exported import Foundation
import UIKit

public struct PDFDocumentAttribute: Hashable, Sendable {
    public static let titleAttribute = PDFDocumentAttribute()
}
open class PDFPage {}
open class PDFSelection { open var string: String? { nil } }
open class PDFDocument {
    public init?(url: URL) {}
    open var pageCount: Int { 0 }
    open var documentAttributes: [AnyHashable: Any]? { nil }
    open func page(at index: Int) -> PDFPage? { nil }
    open func index(for page: PDFPage) -> Int { 0 }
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
}
extension Notification.Name {
    public static let PDFViewPageChanged = Notification.Name("PDFViewPageChanged")
}
