// Minimal WebKit stand-in for the Linux type-check.
@_exported import Foundation
#if canImport(FoundationNetworking)
@_exported import FoundationNetworking
#endif
import UIKit

public enum WKUserScriptInjectionTime { case atDocumentStart, atDocumentEnd }
open class WKUserScript: NSObject {
    public init(source: String, injectionTime: WKUserScriptInjectionTime, forMainFrameOnly: Bool) {}
}
open class WKScriptMessage: NSObject { open var body: Any { 0 } }
public protocol WKScriptMessageHandler: NSObjectProtocol {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}
open class WKUserContentController: NSObject {
    public override init() {}
    open func addUserScript(_ s: WKUserScript) {}
    open func add(_ handler: WKScriptMessageHandler, name: String) {}
    open func removeScriptMessageHandler(forName name: String) {}
}
public struct WKDataDetectorTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
}
open class WKWebViewConfiguration: NSObject {
    public override init() {}
    open var userContentController = WKUserContentController()
    open var dataDetectorTypes: WKDataDetectorTypes = []
}
open class WKNavigation: NSObject {}
public enum WKNavigationType { case linkActivated, formSubmitted, backForward, reload, formResubmitted, other }
public enum WKNavigationActionPolicy { case cancel, allow }
open class WKNavigationAction: NSObject {
    open var navigationType: WKNavigationType { .other }
    open var request: URLRequest { URLRequest(url: URL(fileURLWithPath: "/")) }
}
public protocol WKNavigationDelegate: NSObjectProtocol {}
open class WKWebView: UIView {
    public init(frame: CGRect, configuration: WKWebViewConfiguration) { super.init() }
    open var configuration: WKWebViewConfiguration { WKWebViewConfiguration() }
    open weak var navigationDelegate: WKNavigationDelegate?
    open var url: URL? { nil }
    open var allowsLinkPreview = true
    open var scrollView = UIScrollView()
    @discardableResult open func loadFileURL(_ url: URL, allowingReadAccessTo: URL) -> WKNavigation? { nil }
    open func evaluateJavaScript(_ js: String, completionHandler: ((Any?, Error?) -> Void)? = nil) {}
}
