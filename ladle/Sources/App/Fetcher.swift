import AppIntents
import Foundation

enum Fetcher {
    enum Outcome { case found(Found), blocked, nothing }

    static let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// The first web address in some text. Apps often share "Look at this! https://…".
    static func link(in s: String) -> URL? {
        let t = s.trimmed
        if let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
           let u = d.firstMatch(in: t, range: NSRange(t.startIndex..., in: t))?.url, ["http", "https"].contains(u.scheme ?? "") {
            // Addresses typed without https:// are found as http://, which iOS refuses.
            var c = URLComponents(url: u, resolvingAgainstBaseURL: false)
            c?.scheme = "https"
            return c?.url
        }
        return nil
    }

    private static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        r.setValue("text/html,application/xhtml+xml,*/*;q=0.8", forHTTPHeaderField: "Accept")
        return r
    }

    static func get(_ url: URL) async throws -> (Data, Int) {
        let (d, resp) = try await URLSession.shared.data(for: request(url))
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Saves from a link: the page's own recipe data first, then the caption.
    static func recipe(at url: URL) async throws -> Outcome {
        if url.host?.contains("tiktok.com") == true, let f = await tiktok(url) { return .found(f) }
        if url.host?.contains("instagram.com") == true, let o = await instagram(url) { return o }
        let (data, status) = try await get(url)
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if let f = await read(html, url.absoluteString) {
            if f.isComplete { return .found(f) }
            return .found(await follow(Importer.caption(html)?.text, url) ?? f)
        }
        if let f = await follow(Importer.caption(html)?.text, url) { return .found(f) }
        return status == 200 ? .nothing : .blocked
    }

    /// Nothing on the page itself, but "full recipe: https://…" in the caption.
    private static func follow(_ caption: String?, _ from: URL) async -> Found? {
        for l in Importer.links(caption ?? "").prefix(3) {
            guard let u = URL(string: l), u.host != from.host, let (d, s) = try? await get(u), s == 200 else { continue }
            let html = String(decoding: d, as: UTF8.self)
            if let f = await Task.detached(operation: { Importer.page(html, url: l) }).value, f.isComplete { return f }
        }
        return nil
    }

    /// Instagram: the caption on the embed page, then the one on the post's own page. Nothing when neither gives a caption.
    private static func instagram(_ url: URL) async -> Outcome? {
        var link = url.absoluteString, pages: [String] = []
        if Importer.instagramEmbed(link) == nil {
            // "instagram.com/share/…" only says where the post is once it's opened.
            guard let (d, r) = try? await URLSession.shared.data(for: request(url)), let real = r.url?.absoluteString, Importer.instagramEmbed(real) != nil else { return nil }
            link = real
            pages.append(String(decoding: d, as: UTF8.self))
        }
        link = link.components(separatedBy: "?")[0]
        if let u = Importer.instagramEmbed(link).flatMap({ URL(string: $0) }), let (d, s) = try? await get(u), s == 200 { pages.insert(String(decoding: d, as: UTF8.self), at: 0) }
        var said = false
        for n in 0..<2 {
            if n == 1, pages.count < 2, let u = URL(string: link), let (d, s) = try? await get(u), s == 200 { pages.append(String(decoding: d, as: UTF8.self)) }
            guard pages.indices.contains(n), let c = Importer.caption(pages[n]) else { continue }
            said = true
            if var f = await text(c.text) {
                f.recipe.link = link
                f.image = c.image
                return .found(f)
            }
            if let f = await follow(c.text, url) { return .found(f) }
        }
        return said ? .nothing : nil
    }

    /// TikTok gives a video's caption to other sites on request.
    private static func tiktok(_ url: URL) async -> Found? {
        var c = URLComponents(string: "https://www.tiktok.com/oembed")!
        c.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let u = c.url, let (d, s) = try? await get(u), s == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let caption = j["title"] as? String else { return nil }
        guard var f = await text(caption) else { return nil }
        f.recipe.link = url.absoluteString
        f.image = j["thumbnail_url"] as? String
        return f
    }

    static func read(_ html: String, _ link: String?) async -> Found? {
        // Long pages take a moment to go through, so not on the main thread.
        let page = await Task.detached(priority: .userInitiated) { Importer.page(html, url: link) }.value
        if let page, page.isComplete { return page }
        if let c = Importer.caption(html), var f = await text(c.text), f.isComplete || page == nil {
            f.recipe.link = link
            f.image = c.image
            return f
        }
        return page
    }

    /// The rules first: they never invent anything. The model only gets what the rules can't sort.
    static func text(_ s: String) async -> Found? {
        let plain = Importer.text(s)
        if let plain, plain.isComplete { return plain }
        guard s.count > 60, let smart = await Smart.recipe(from: s) else { return plain }
        return plain == nil || smart.isComplete ? smart : plain
    }
}

/// For the Shortcuts app: a shortcut with this action can sit in every app's Share menu.
struct SaveRecipe: AppIntent {
    static let title: LocalizedStringResource = "Save Recipe to Ladle"
    static let description = IntentDescription("Saves a recipe from a link or from text, such as a caption.")
    static let openAppWhenRun = true
    @Parameter(title: "Link or text") var source: String
    static var parameterSummary: some ParameterSummary { Summary("Save \(\.$source) to Ladle") }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.incoming = source
        return .result()
    }
}
