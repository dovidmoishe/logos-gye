import AppKit
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preference.translation) private var translation = "KJV"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                PageHeader(title: "Today", subtitle: Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                dailyVerse
                readingPlan
                if let last = app.lastChapter {
                    continueReading(last)
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(36)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper)
        .navigationTitle("Today")
        .task(id: translation) { await app.loadDailyVerse() }
        .task(id: app.account.isSignedIn) {
            if app.account.isSignedIn && app.progressPhase == .idle { await app.loadProgress() }
        }
    }

    // MARK: Verse of the day

    @ViewBuilder private var dailyVerse: some View {
        VStack(alignment: .leading, spacing: 0) {
            HorizonImage(index: dayIndex)
                .frame(height: 150)
                .clipped()
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) {
                Label("Verse of the day", systemImage: "sun.max").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.lilac)
                if let daily = app.dailyVerse {
                    Text(ScriptureText.attributed(daily.verse.text))
                        .font(Theme.scripture(24))
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text("\(daily.verse.reference) · \(daily.verse.translation.code)")
                        .font(.headline).foregroundStyle(.secondary)
                    HStack {
                        Button("Read Chapter", systemImage: "book") {
                            if let ref = app.chapterRef(for: daily.verse) { model.open(ref, verse: daily.verse.verse) }
                        }
                        .keyboardShortcut(.defaultAction)
                        Button("Copy", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(ScriptureText.citation(for: [daily.verse]), forType: .string)
                        }
                        ShareLink(item: ScriptureText.citation(for: [daily.verse])) { Label("Share", systemImage: "square.and.arrow.up") }
                        Spacer()
                        Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                            openWindow(value: StudyWindowValue(chapter: app.chapterRef(for: daily.verse), verse: daily.verse.verse))
                        }
                        .labelStyle(.iconOnly)
                        .help("Open in New Window")
                    }
                    .controlSize(.large)
                } else if let error = app.dailyPhase.error {
                    Text(error).foregroundStyle(.secondary)
                    Button("Try Again") { Task { await app.loadDailyVerse(force: true) } }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
            }
            .padding(24)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator))
        .accessibilityElement(children: .contain)
    }

    private var dayIndex: Int { Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0 }

    // MARK: Reading plan

    @ViewBuilder private var readingPlan: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today’s reading").font(Theme.display(22, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            if !app.account.isSignedIn {
                SignInPrompt(message: "Sign in to follow a reading plan. Today’s chapters will appear here and in the menu bar.")
            } else if app.progressPhase == .loading && app.progress.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if let error = app.progressPhase.error {
                Text(error).foregroundStyle(.secondary)
                Button("Try Again") { Task { await app.loadProgress() } }
            } else if app.todaysReadings.isEmpty {
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(app.progress.isEmpty ? "You’re not following a plan yet." : "You’ve finished every plan you started.")
                            .font(.headline)
                        Text("Choose a plan to read a little every day.").foregroundStyle(.secondary)
                        Button("Browse Reading Plans") { model.select(.plans) }
                    }
                }
            } else {
                ForEach(app.todaysReadings, id: \.plan.id) { item in
                    PlanDayCard(plan: item.plan, day: item.day, progress: item.progress)
                }
            }
        }
    }

    private func continueReading(_ ref: ChapterRef) -> some View {
        Button { model.open(ref) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Continue reading").font(.headline)
                    Text(app.chapterTitle(ref)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Continue reading \(app.chapterTitle(ref))")
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }
}

/// One plan day with links to its chapters and a completion toggle. Used on Today and in plan details.
struct PlanDayCard: View {
    let plan: ReadingPlan
    let day: ReadingPlan.Day
    let progress: ReadingPlanProgress
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @State private var busy = false
    @State private var error: String?

    private var completed: Bool { progress.completedDays.contains(day.day) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.lilac)
                    Text("Day \(day.day) of \(plan.days.count) · \(day.label)").font(.headline)
                }
                Spacer()
                ProgressView(value: Double(progress.completedDays.count), total: Double(max(plan.days.count, 1)))
                    .frame(width: 90)
                    .accessibilityLabel("\(progress.completedDays.count) of \(plan.days.count) days complete")
            }
            HStack {
                ForEach(day.readings, id: \.self) { reading in
                    Button(reading.order == 19 ? "Psalm \(reading.chapter)" : "\(reading.book) \(reading.chapter)") {
                        model.open(ChapterRef(order: reading.order, chapter: reading.chapter))
                    }
                }
                Spacer()
                Button {
                    busy = true
                    Task {
                        defer { busy = false }
                        do { try await app.setDay(day.day, of: plan.id, completed: !completed) }
                        catch { self.error = error.localizedDescription }
                    }
                } label: {
                    Label(completed ? "Completed" : "Mark Complete", systemImage: completed ? "checkmark.circle.fill" : "circle")
                }
                .disabled(busy)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }
}
