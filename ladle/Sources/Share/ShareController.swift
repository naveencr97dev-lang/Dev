import UIKit
import UniformTypeIdentifiers

/// "Ladle" in other apps' Share menu. It hands the link to the app, which does the importing.
///
/// Re-signed apps can't count on a shared folder, so the link travels in the address that opens Ladle. iOS doesn't promise to
/// open it, so the link is put on the clipboard as well, and Ladle offers it when it's opened next.
final class ShareController: UIViewController {
    private let label = UILabel()
    private let button = UIButton(type: .system)
    private var address: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.09, green: 0.08, blue: 0.07, alpha: 1) : UIColor(red: 0.97, green: 0.97, blue: 0.95, alpha: 1) }
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Opening Ladle"
        button.configuration = .filled()
        button.configuration?.title = "Done"
        button.configuration?.buttonSize = .large
        button.configuration?.baseBackgroundColor = UIColor(red: 0.184, green: 0.435, blue: 0.788, alpha: 1)
        button.isHidden = true
        button.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [label, button])
        stack.axis = .vertical
        stack.spacing = 24
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor, constant: -16),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard address == nil else { return }
        Task { @MainActor in
            guard let text = await shared() else { return show("There's no link or text here that Ladle can use.") }
            UIPasteboard.general.string = text
            var c = URLComponents()
            c.scheme = "ladle"
            c.host = "import"
            c.queryItems = [URLQueryItem(name: "text", value: text)]
            // A bare "+" would arrive as it is, but "&" and the like must be wrapped.
            guard let url = c.url else { return show("Link copied. Open Ladle to finish.") }
            address = url
            if await open(url) { finish() } else { show("Link copied. Open Ladle and it offers to import it.") }
        }
    }

    /// The link if there is one, otherwise the text.
    private func shared() async -> String? {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? [], found = items.flatMap { $0.attachments ?? [] }
        for p in found where p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !u.isFileURL { return u.absoluteString }
        }
        for p in found where p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let s = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String, !s.isEmpty { return s }
        }
        return items.compactMap { $0.attributedContentText?.string }.first { !$0.isEmpty }
    }

    private func open(_ url: URL) async -> Bool {
        var r: UIResponder? = self
        while let now = r {
            if let app = now as? UIApplication { return await app.open(url, options: [:]) }
            r = now.next
        }
        return false
    }

    private func show(_ s: String) {
        label.text = s
        button.isHidden = false
        UIAccessibility.post(notification: .screenChanged, argument: label)
    }

    private func finish() { extensionContext?.completeRequest(returningItems: nil) }
}
