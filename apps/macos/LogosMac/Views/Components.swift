import AppKit
import SwiftUI

/// Large title used at the top of each sidebar section.
struct PageHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.display(34)).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.title3).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A verse in a list (search results, saved verses, highlights), opening its chapter on click.
struct VerseListRow: View {
    let verse: ReadingVerse
    var text: AttributedString?
    var mark: VerseMark?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(mark?.color.map(Theme.color) ?? Theme.lilac.opacity(0.35))
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(verse.reference).font(.headline).foregroundStyle(Theme.lilac)
                Text(text ?? ScriptureText.attributed(verse.text))
                    .font(Theme.scripture(15))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = mark?.note, !note.isEmpty {
                    Label(note, systemImage: "note.text")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Standard copy/open/new-window menu for a verse shown outside the reader.
    func verseContextMenu(_ verse: ReadingVerse, open: @escaping () -> Void, newWindow: @escaping () -> Void) -> some View {
        verseContextMenu(verse, open: open, newWindow: newWindow) { EmptyView() }
    }

    func verseContextMenu<Extra: View>(_ verse: ReadingVerse, open: @escaping () -> Void, newWindow: @escaping () -> Void,
                                       @ViewBuilder extra: () -> Extra) -> some View {
        let extra = extra()
        return contextMenu {
            Button("Open Chapter", action: open)
            Button("Open in New Window", action: newWindow)
            Divider()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(ScriptureText.citation(for: [verse]), forType: .string)
            }
            Button("Copy Reference") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(verse.reference, forType: .string)
            }
            ShareLink("Share…", item: ScriptureText.citation(for: [verse]))
            Divider()
            extra
        }
    }
}

/// Wide horizon artwork from the iPhone app, behind the verse of the day.
struct HorizonImage: View {
    let index: Int
    var body: some View {
        if let image = Theme.horizon(index) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            LinearGradient(colors: [Theme.plum, Theme.lilac], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
