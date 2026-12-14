import SwiftUI
import PDFKit

/// Holds the live PDFView so SwiftUI buttons can read the page and the selected text.
@MainActor
final class ReaderController: ObservableObject {
    weak var pdfView: PDFView?
    @Published var page = 0
    var observer: NSObjectProtocol?

    var selectedText: String {
        (pdfView?.currentSelection?.string ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func go(to index: Int) {
        guard let v = pdfView, let p = v.document?.page(at: index) else { return }
        v.go(to: p)
    }
}

/// Wraps PDFKit's PDFView.
struct PDFKitView: UIViewRepresentable {
    let url: URL
    let startPage: Int
    let controller: ReaderController

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.document = PDFDocument(url: url)
        controller.pdfView = v
        let c = controller
        controller.observer = NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged, object: v, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                guard let view = c.pdfView, let page = view.currentPage, let doc = view.document else { return }
                c.page = doc.index(for: page)
            }
        }
        // Jump after the first layout pass, or PDFView ignores it.
        DispatchQueue.main.async { c.go(to: startPage) }
        return v
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

/// Read a PDF and make cards from it.
struct ReaderView: View {
    @EnvironmentObject var store: StudyStore
    let source: Source
    let url: URL
    @StateObject private var controller = ReaderController()
    @State private var editing: Card?
    @State private var showCards = false
    @State private var jumping = false
    @State private var jumpText = ""

    var body: some View {
        PDFKitView(url: url, startPage: source.lastPage, controller: controller)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(source.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button { jumpText = ""; jumping = true } label: {
                        Text("\(controller.page + 1) / \(source.pageCount)")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                    .accessibilityLabel("Go to page")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCards = true } label: { Image(systemName: "rectangle.stack") }
                        .accessibilityLabel("Cards from this book")
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        editing = Card(front: "", back: controller.selectedText, sourceID: source.id, page: controller.page + 1)
                    } label: {
                        Label("Make a card", systemImage: "plus.rectangle.on.rectangle")
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
            .toolbar(.visible, for: .bottomBar)
            .toolbar(.hidden, for: .tabBar)
            .onAppear {
                controller.page = source.lastPage
                store.update { $0.markOpened(source.id) }
            }
            .onChange(of: controller.page) { p in store.setPage(p, of: source.id) }
            .onDisappear {
                store.save()
                if let o = controller.observer { NotificationCenter.default.removeObserver(o) }
            }
            .sheet(item: $editing) { card in
                CardEditor(card: card, isNew: true, selectionHint: card.back.isEmpty
                           ? "Tip: long-press text in the page first to copy it into the answer." : nil)
            }
            .sheet(isPresented: $showCards) {
                NavigationStack {
                    DeckView(sourceID: source.id, onOpenPage: { page in
                        showCards = false
                        controller.go(to: page - 1)
                    })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showCards = false } }
                    }
                }
            }
            .alert("Go to page", isPresented: $jumping) {
                TextField("1–\(source.pageCount)", text: $jumpText)
                    .keyboardType(.numberPad)
                Button("Cancel", role: .cancel) {}
                Button("Go") {
                    if let n = Int(jumpText), n >= 1 { controller.go(to: min(n, source.pageCount) - 1) }
                }
            }
    }
}
