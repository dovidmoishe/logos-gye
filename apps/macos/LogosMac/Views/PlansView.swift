import SwiftUI

struct PlansView: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model

    var body: some View {
        Group {
            if app.plansPhase.isLoading && app.plans.isEmpty {
                ProgressView("Loading plans…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = app.plansPhase.error, app.plans.isEmpty {
                ContentUnavailableView {
                    Label("Couldn’t Load Reading Plans", systemImage: "exclamationmark.triangle")
                } description: { Text(error) } actions: {
                    Button("Try Again") { Task { await app.reloadPlans() } }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        PageHeader(title: "Reading Plans", subtitle: "Read a little every day. Progress syncs with your iPhone.")
                        if !app.account.isSignedIn {
                            SignInPrompt(message: "You can preview any plan. Sign in to start one and track your progress.")
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                            ForEach(app.plans) { plan in
                                NavigationLink(value: Route.plan(plan.id)) { PlanTile(plan: plan, progress: app.progress(for: plan.id)) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: 860, alignment: .leading)
                    .padding(36)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(Theme.paper)
        .navigationTitle("Reading Plans")
        .task {
            await app.loadPlans()
            if app.account.isSignedIn { await app.loadProgress() }
        }
    }
}

private struct PlanTile: View {
    let plan: ReadingPlanSummary
    let progress: ReadingPlanProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(plan.length) days").font(.caption.weight(.semibold)).foregroundStyle(Theme.lilac)
                Spacer()
                if let progress {
                    Text(progress.completedDays.count == plan.length ? "Finished" : "In progress")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.lilac.opacity(0.15), in: Capsule())
                }
            }
            Text(plan.title).font(Theme.display(20, relativeTo: .title3))
            Text(plan.description).font(.callout).foregroundStyle(.secondary).lineLimit(3, reservesSpace: true)
            if let progress {
                ProgressView(value: Double(progress.completedDays.count), total: Double(max(plan.length, 1)))
                    .accessibilityLabel("\(progress.completedDays.count) of \(plan.length) days complete")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the plan")
    }
}

struct PlanDetailView: View {
    let planID: String
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @State private var plan: ReadingPlan?
    @State private var phase = Phase.idle
    @State private var busy = false
    @State private var actionError: String?
    @State private var confirmLeave = false

    private var progress: ReadingPlanProgress? { app.progress(for: planID) }

    var body: some View {
        Group {
            if let plan {
                content(plan)
            } else if let error = phase.error {
                ContentUnavailableView {
                    Label("Couldn’t Load This Plan", systemImage: "exclamationmark.triangle")
                } description: { Text(error) } actions: {
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.paper)
        .navigationTitle(plan?.title ?? "Reading Plan")
        .task { await load() }
        .confirmationDialog("Leave this plan?", isPresented: $confirmLeave) {
            Button("Leave Plan", role: .destructive) { act { try await app.leavePlan(planID) } }
        } message: { Text("Your progress in this plan will be deleted.") }
    }

    private func content(_ plan: ReadingPlan) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(plan.title).font(Theme.display(30)).accessibilityAddTraits(.isHeader)
                    Text(plan.description).font(.title3).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        if !app.account.isSignedIn {
                            Button("Sign In to Start…") { model.signInPresented = true }
                        } else if let progress {
                            ProgressView(value: Double(progress.completedDays.count), total: Double(plan.days.count))
                                .frame(maxWidth: 240)
                            Text("\(progress.completedDays.count) of \(plan.days.count) days").monospacedDigit().foregroundStyle(.secondary)
                            Spacer()
                            Button("Leave Plan…", role: .destructive) { confirmLeave = true }
                        } else {
                            Button("Start Plan") { act { try await app.startPlan(planID) } }
                                .keyboardShortcut(.defaultAction)
                        }
                    }
                    .disabled(busy)
                    if let actionError { Text(actionError).font(.callout).foregroundStyle(.red) }
                    if let progress, let next = ScriptureText.nextDay(of: plan, progress: progress) {
                        PlanDayCard(plan: plan, day: next, progress: progress).padding(.top, 6)
                    }
                }
                .padding(.vertical, 12)
            }
            Section("Days") {
                ForEach(plan.days) { day in
                    dayRow(plan, day)
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func dayRow(_ plan: ReadingPlan, _ day: ReadingPlan.Day) -> some View {
        let completed = progress?.completedDays.contains(day.day) == true
        return HStack(spacing: 12) {
            if progress != nil {
                Toggle(isOn: Binding(get: { completed }, set: { value in act { try await app.setDay(day.day, of: planID, completed: value) } })) {
                    EmptyView()
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel("Day \(day.day) complete")
            }
            Text("Day \(day.day)").monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            Text(day.label).strikethrough(completed, color: .secondary)
            Spacer()
            ForEach(day.readings, id: \.self) { reading in
                Button(reading.order == 19 ? "Ps \(reading.chapter)" : "\(reading.book) \(reading.chapter)") {
                    model.open(ChapterRef(order: reading.order, chapter: reading.chapter))
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        phase = .loading
        do {
            plan = try await app.loadPlan(planID)
            phase = .loaded
        } catch { phase = .failed(error.localizedDescription) }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        busy = true
        actionError = nil
        Task {
            defer { busy = false }
            do { try await work() } catch { actionError = error.localizedDescription }
        }
    }
}
