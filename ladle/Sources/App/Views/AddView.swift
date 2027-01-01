import PhotosUI
import SwiftUI
import VisionKit
import WebKit

/// Add a recipe from a link, text, photos or by hand.
struct AddView: View {
    enum Start: Identifiable {
        case blank, text(String)
        var id: String { if case .text(let s) = self { return s } else { return "" } }
    }
    let start: Start
    let done: (Recipe) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var source = ""
    @State private var working: String?
    @State private var problem: String?
    @State private var blocked: URL?
    @State private var review: Found?
    @State private var photos: [PhotosPickerItem] = []
    @State private var scans = false
    @State private var job: Task<Void, Never>?
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Paste a link, a caption or a whole recipe", text: $source, axis: .vertical).lineLimit(3...10).focused($typing)
                        .padding(12).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius)).overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("source")
                    if let working {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(working).foregroundStyle(Theme.soft)
                            Spacer()
                            Button("Cancel") { job?.cancel(); self.working = nil }.frame(minHeight: 44)
                        }
                    } else if source.trimmed.isEmpty {
                        PasteButton(payloadType: String.self) { s in if let s = s.first { DispatchQueue.main.async { source = s; go() } } }.buttonBorderShape(.roundedRectangle(radius: Theme.radius)).controlSize(.large)
                    } else {
                        Button("Get recipe", action: go).buttonStyle(MainButton())
                    }
                    if let problem {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(problem).font(.subheadline)
                            if let blocked { NavigationLink("Open the page here") { PageView(url: blocked) { show($0, nil) } }.buttonStyle(QuietButton()) }
                            if let blocked { Button("Save only the link") { Task { await keepLink(blocked) } }.frame(minHeight: 44) }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.sand).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    }
                    Divider()
                    VStack(spacing: 8) {
                        if VNDocumentCameraViewController.isSupported {
                            Button { scans = true } label: { row("camera", "Scan a cookbook or card", "Several pages are fine") }
                        }
                        PhotosPicker(selection: $photos, maxSelectionCount: 6, matching: .images) { row("photo.on.rectangle", "Read screenshots or photos", "Up to six, in order") }
                        Button { review = Found(recipe: Recipe(), image: nil, isExact: false) } label: { row("square.and.pencil", "Write it yourself", "Type or dictate") }
                    }.buttonStyle(.plain)
                }.padding(16)
            }
            .background(Theme.paper).navigationTitle("Add recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(isPresented: Binding(get: { review != nil }, set: { if !$0 { review = nil } })) {
                if let review { EditView(recipe: review.recipe, found: review) { r in save(r) } }
            }
            .fullScreenCover(isPresented: $scans) { Scanner { images in scans = false; if !images.isEmpty { read(images) } }.ignoresSafeArea() }
        }
        .interactiveDismissDisabled(review != nil)
        .onAppear { if case .text(let s) = start, source.isEmpty { source = s; go() } }
        .onDisappear { job?.cancel() }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            working = "Reading your photos"
            job = Task {
                var images: [UIImage] = []
                for i in items { if let d = try? await i.loadTransferable(type: Data.self), let image = UIImage(data: d) { images.append(image) } }
                if !Task.isCancelled { read(images) }
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.title3).foregroundStyle(Theme.blue).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline).foregroundStyle(Theme.ink); Text(text).font(.subheadline).foregroundStyle(Theme.soft) }
            Spacer()
        }.padding(12).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: Theme.radius)).contentShape(Rectangle())
    }

    private func go() {
        typing = false
        problem = nil
        blocked = nil
        let text = source.trimmed
        // A short text with a link in it is about the link; a long one is a recipe that mentions one.
        if let url = Fetcher.link(in: text), text.count < 400 || Importer.text(text) == nil {
            if let have = app.saved(from: url.absoluteString) { app.say("You already have this one"); done(have); return }
            working = "Opening \(url.host ?? "the page")"
            job = Task {
                do {
                    let o = try await Fetcher.recipe(at: url)
                    guard !Task.isCancelled else { return }
                    switch o {
                    case .found(let f): show(f, text)
                    case .blocked: stuck("This site doesn't let apps read its pages directly. Open the page here, then tap Save recipe.", url)
                    case .nothing: stuck("There's no written recipe here. If it's only spoken or shown in the video, pause on the ingredients, take a screenshot and read that in below.", url)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    stuck("Couldn't open the page. \(error.localizedDescription)", url)
                }
            }
        } else {
            working = "Sorting it out"
            job = Task {
                let f = await Fetcher.text(text)
                guard !Task.isCancelled else { return }
                if let f { show(f, nil) } else { stuck("Ladle couldn't find ingredients in this text. They're easiest to find with one on each line.", nil) }
            }
        }
    }

    /// For videos without a written recipe: the link, its title and its picture.
    private func keepLink(_ url: URL) async {
        working = "Saving the link"
        problem = nil
        var r = Recipe(title: url.host ?? "Saved link")
        r.link = url.absoluteString
        r.tags = ["To try"]
        if let (d, status) = try? await Fetcher.get(url), status == 200 {
            let html = String(decoding: d, as: UTF8.self), name = Importer.title(Importer.pageTitle(html))
            if !name.isEmpty { r.title = name }
            if let u = Importer.meta(html, ["og:image"]).flatMap({ URL(string: $0) }), let (i, s) = try? await Fetcher.get(u), s == 200 { r.photo = await app.keep(i) }
        }
        save(r)
    }

    private func stuck(_ s: String, _ url: URL?) { working = nil; problem = s; blocked = url }

    private func read(_ images: [UIImage]) {
        working = images.count > 1 ? "Reading \(images.count) pages" : "Reading the page"
        job = Task {
            var text: [String] = []
            for i in images { text.append(await Smart.read(i)) }
            let all = text.joined(separator: "\n"), f = await Fetcher.text(all)
            guard !Task.isCancelled else { return }
            if let f { show(f, nil) } else if all.trimmed.isEmpty { stuck("There's no writing Ladle can read in this photo. Try again closer and with more light.", nil) } else {
                // Never throw away what was read.
                source = all
                stuck("Ladle read this, but couldn't tell which lines are ingredients. Correct it above and try again.", nil)
            }
        }
    }

    /// A recipe the site spelled out goes straight into the library. Anything Ladle had to work out is shown for checking.
    private func show(_ f: Found, _ link: String?) {
        job = Task {
            working = "Getting the photo"
            var f = f
            if let s = f.image, let u = URL(string: s), let (d, status) = try? await Fetcher.get(u), status == 200 { f.recipe.photo = await app.keep(d) }
            working = nil
            if f.isExact, f.isComplete, !f.servingsGuessed, !f.recipe.title.isEmpty { save(f.recipe) } else { review = f }
        }
    }

    private func save(_ r: Recipe) {
        app.put(r)
        app.flush()
        app.say("Recipe saved")
        done(r)
    }
}

struct Scanner: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(_ done: @escaping ([UIImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) { done((0..<scan.pageCount).map(scan.imageOfPage)) }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController { let c = VNDocumentCameraViewController(); c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}
}

/// The page in a browser, for sites that only open there or need you to sign in.
struct PageView: View {
    let url: URL
    let found: (Found) -> Void
    @State private var web = WKWebView()
    @State private var message: String?
    @State private var working = false
    @Environment(\.dismiss) private var dismiss

    struct Web: UIViewRepresentable {
        let view: WKWebView, url: URL
        func makeUIView(context: Context) -> WKWebView {
            view.allowsBackForwardNavigationGestures = true
            if view.url == nil { view.load(URLRequest(url: url)) }
            return view
        }
        func updateUIView(_ v: WKWebView, context: Context) {}
    }

    var body: some View {
        Web(view: web, url: url).ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let message { Text(message).font(.subheadline).multilineTextAlignment(.center) }
                    Button(working ? "Reading the page" : "Save recipe") { Task { await save() } }.buttonStyle(MainButton()).disabled(working)
                }.padding(12).background(Theme.paper)
            }
            .navigationTitle(url.host ?? "").navigationBarTitleDisplayMode(.inline)
    }

    private func save() async {
        working = true
        defer { working = false }
        let link = (web.url ?? url).absoluteString
        let html = (try? await web.evaluateJavaScript("document.documentElement.outerHTML")) as? String ?? ""
        var f = await Fetcher.read(html, link)
        if f?.isComplete != true {
            // Selected text wins over the whole page.
            let text = (try? await web.evaluateJavaScript("String(getSelection()).length > 40 ? String(getSelection()) : (document.querySelector('article, main') || document.body).innerText")) as? String ?? ""
            if let t = await Fetcher.text(text), f == nil || t.isComplete {
                let (image, title) = (f?.image, f?.recipe.title)
                f = t
                f?.image = image ?? Importer.meta(html, ["og:image"])
                f?.recipe.title = title ?? Importer.tidyTitle(Importer.pageTitle(html))
                f?.recipe.link = link
            }
        }
        guard let f else { message = "No recipe found here. Select its text on the page, then tap Save recipe again."; return }
        dismiss()
        found(f)
    }
}
