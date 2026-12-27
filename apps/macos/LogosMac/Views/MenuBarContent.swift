import AppKit
import SwiftUI

/// Window-style menu bar extra: verse of the day, today's reading and a quick lookup field.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image("BrandMark").resizable().frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .accessibilityHidden(true)
                Text("Logos").font(Theme.display(17, relativeTo: .headline))
                Spacer()
                Text(Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.caption).foregroundStyle(.secondary)
            }

            verseOfTheDay

            if app.account.isSignedIn, let today = app.todaysReadings.first {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("TODAY’S READING").font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(.secondary)
                    Text("\(today.plan.title) · Day \(today.day.day)").font(.subheadline.weight(.semibold))
                    HStack {
                        ForEach(today.day.readings, id: \.self) { reading in
                            Button(reading.order == 19 ? "Psalm \(reading.chapter)" : "\(reading.book) \(reading.chapter)") {
                                go(.chapter(ChapterRef(order: reading.order, chapter: reading.chapter), verse: nil))
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Divider()
            LookupView(style: .menu) { destination in go(destination) }

            Divider()
            HStack {
                Button("Open Logos") { go(nil) }
                Spacer()
                Button("Settings…") {
                    dismiss()
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(16)
        .frame(width: 360)
        .task {
            app.openWindow = app.openWindow ?? openWindow
            await app.loadBooks()
            await app.loadDailyVerse()
            if app.account.isSignedIn && app.progress.isEmpty { await app.loadProgress() }
        }
    }

    @ViewBuilder private var verseOfTheDay: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("VERSE OF THE DAY").font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(Theme.lilac)
            if let daily = app.dailyVerse {
                Text(ScriptureText.attributed(daily.verse.text))
                    .font(Theme.scripture(15))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack {
                    Text(daily.verse.reference).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ScriptureText.citation(for: [daily.verse]), forType: .string)
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    }
                    Button("Open in Logos", systemImage: "book") {
                        if let ref = app.chapterRef(for: daily.verse) { go(.chapter(ref, verse: daily.verse.verse)) }
                    }
                }
                .controlSize(.small)
            } else if let error = app.dailyPhase.error {
                Text(error).font(.callout).foregroundStyle(.secondary)
                Button("Try Again") { Task { await app.loadDailyVerse(force: true) } }.controlSize(.small)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private func go(_ destination: LookupDestination?) {
        dismiss()
        if let destination { WindowRouter.open(destination) }
        else if let model = app.activeWindow, let window = model.window, window.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(value: StudyWindowValue())
        }
    }
}
