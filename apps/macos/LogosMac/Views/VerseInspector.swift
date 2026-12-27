import AppKit
import SwiftUI

/// Trailing inspector for the selected verses: highlight colour, a note, copy and share.
struct VerseInspector: View {
    let verses: [ReadingVerse]

    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @State private var draft = ""
    /// The note as it stood when editing began or last synced, so edits elsewhere don't look like local edits.
    @State private var baseline = ""
    @State private var editing: ReadingVerse?
    @State private var saving = false
    @State private var error: String?
    @FocusState private var noteFocused: Bool

    private var primary: ReadingVerse? { verses.count == 1 ? verses[0] : nil }
    private var savedNote: String { editing.flatMap { app.mark(for: $0.id)?.note } ?? "" }
    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var dirty: Bool { trimmedDraft != baseline }

    var body: some View {
        Group {
            if verses.isEmpty {
                ContentUnavailableView("No Verse Selected", systemImage: "text.cursor",
                                       description: Text("Click a verse to highlight it or add a note. Use ↑ and ↓ to move between verses."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        passage
                        if app.account.isSignedIn {
                            highlightSection
                            if primary != nil { noteSection } else {
                                Text("Select a single verse to write a note.").font(.callout).foregroundStyle(.secondary)
                            }
                        } else {
                            SignInPrompt(message: "Sign in to highlight verses and keep private notes that sync across your devices.")
                        }
                        actions
                    }
                    .padding(18)
                }
            }
        }
        .onAppear { begin(primary) }
        .onChange(of: primary?.id) { _, _ in
            commitIfNeeded()
            begin(primary)
        }
        .onChange(of: savedNote) { _, note in
            // Adopt saves from another window or a late load unless this inspector has its own unsaved edit.
            if !dirty { draft = note }
            if !dirty || trimmedDraft == note { baseline = note }
        }
        .onDisappear { commitIfNeeded() }
    }

    private var passage: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ScriptureText.reference(for: verses))
                .font(Theme.display(22, relativeTo: .title2))
                .accessibilityAddTraits(.isHeader)
            Text(verses.first?.translation.name ?? "").font(.caption).foregroundStyle(.secondary)
            if verses.count <= 3 {
                Text(verses.map { ScriptureText.plain($0.text) }.joined(separator: " "))
                    .font(Theme.scripture(14))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }
        }
    }

    private var highlightSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Highlight").font(.headline)
            let current = Set(verses.map { app.mark(for: $0.id)?.color })
            HStack(spacing: 10) {
                ForEach(Array(HighlightColor.allCases.enumerated()), id: \.element) { index, color in
                    Button { apply(color) } label: {
                        Circle()
                            .fill(Theme.color(color))
                            .frame(width: 26, height: 26)
                            .overlay {
                                if current == [color] {
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.black.opacity(0.7))
                                }
                            }
                            .overlay { Circle().strokeBorder(.primary.opacity(0.15)) }
                    }
                    .buttonStyle(.plain)
                    .help("\(color.label) (\(index + 1))")
                    .accessibilityLabel("\(color.label) highlight")
                    .accessibilityAddTraits(current == [color] ? .isSelected : [])
                }
                Button { apply(nil) } label: {
                    Image(systemName: "circle.slash").font(.system(size: 22)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove highlight (Delete)")
                .accessibilityLabel("Remove highlight")
                .disabled(current == [nil])
            }
        }
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Note").font(.headline)
            TextEditor(text: $draft)
                .font(.body)
                .focused($noteFocused)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 140)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                .accessibilityLabel("Note for \(primary?.reference ?? "verse")")
            HStack {
                Text("\(draft.count) / 5000").font(.caption.monospacedDigit())
                    .foregroundStyle(draft.count > 5000 ? .red : .secondary)
                Spacer()
                if !savedNote.isEmpty {
                    Button("Delete", role: .destructive) { draft = ""; saveNote() }
                }
                Button("Save Note") { saveNote() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!dirty || saving || draft.count > 5000)
            }
            .controlSize(.small)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Text("Notes are private to your account. Saved automatically when you select another verse.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        HStack {
            Button("Copy", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(ScriptureText.citation(for: verses), forType: .string)
            }
            ShareLink(item: ScriptureText.citation(for: verses)) { Label("Share", systemImage: "square.and.arrow.up") }
            if app.account.isSignedIn, let verse = primary {
                let saved = app.isSaved(verse.id)
                Button(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark") {
                    Task { try? await app.setSaved(verse, !saved) }
                }
                .help(saved ? "Remove from Saved" : "Save this verse")
            }
        }
        .controlSize(.small)
    }

    private func begin(_ verse: ReadingVerse?) {
        editing = verse
        draft = verse.flatMap { app.mark(for: $0.id)?.note } ?? ""
        baseline = draft
        error = nil
    }

    private func commitIfNeeded() {
        guard app.account.isSignedIn, let verse = editing, dirty, draft.count <= 5000 else { return }
        let note = draft
        let color = app.mark(for: verse.id)?.color
        Task { try? await app.annotate(verse, color: color, note: note) }
    }

    private func saveNote() {
        guard let verse = editing else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do { try await app.annotate(verse, color: app.mark(for: verse.id)?.color, note: draft) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func apply(_ color: HighlightColor?) {
        // Keep an unsaved note when the colour changes on the verse being edited.
        let targets = verses
        Task {
            do {
                for verse in targets {
                    let note = verse.id == editing?.id && dirty ? draft : app.mark(for: verse.id)?.note
                    try await app.annotate(verse, color: color, note: note)
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct SignInPrompt: View {
    let message: String
    @Environment(StudyWindowModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Personal study", systemImage: "person.crop.circle").font(.headline).foregroundStyle(Theme.lilac)
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Sign In…") { model.signInPresented = true }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
    }
}
