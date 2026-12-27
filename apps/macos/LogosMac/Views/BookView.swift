import SwiftUI

/// Chapter grid for a book chosen in the sidebar.
struct BookView: View {
    let order: Int
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let book = app.book(order) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        PageHeader(title: book.name,
                                   subtitle: "\(book.isOldTestament ? "Old" : "New") Testament · \(book.chapters) \(book.chapters == 1 ? "chapter" : "chapters")")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58, maximum: 72), spacing: 10)], alignment: .leading, spacing: 10) {
                            ForEach(1...book.chapters, id: \.self) { chapter in
                                let ref = ChapterRef(order: order, chapter: chapter)
                                Button { model.open(ref) } label: {
                                    Text("\(chapter)")
                                        .font(.title3.monospacedDigit())
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(ChapterTileStyle(current: app.lastChapter == ref))
                                .contextMenu {
                                    Button("Open in New Window") { openWindow(value: StudyWindowValue(chapter: ref)) }
                                }
                                .accessibilityLabel(book.order == 19 ? "Psalm \(chapter)" : "\(book.name) chapter \(chapter)")
                            }
                        }
                    }
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(36)
                    .frame(maxWidth: .infinity)
                }
                .navigationTitle(book.name)
            } else if let error = app.booksPhase.error {
                ContentUnavailableView {
                    Label("Couldn’t Load the Bible", systemImage: "exclamationmark.triangle")
                } description: { Text(error) } actions: {
                    Button("Try Again") { Task { await app.reloadBooks() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.paper)
    }
}

private struct ChapterTileStyle: ButtonStyle {
    let current: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(current ? Theme.paper : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(current ? AnyShapeStyle(Theme.lilac) : AnyShapeStyle(Theme.card))
            )
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
