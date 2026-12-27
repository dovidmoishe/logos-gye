import SwiftUI

struct PlanList: View {
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @State private var plans: [ReadingPlanSummary]?
    @State private var progress: [String: ReadingPlanProgress] = [:]
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let plans {
                List {
                    if let error { Text(error).font(.footnote).listRowBackground(PilotTheme.card) }
                    let mine = plans.filter { progress[$0.id] != nil }
                    if !mine.isEmpty {
                        Section("Your plans") { ForEach(mine) { row($0) } }.listRowBackground(PilotTheme.card)
                    }
                    Section {
                        ForEach(plans.filter { progress[$0.id] == nil }) { row($0) }
                    } header: { Text(mine.isEmpty ? "Plans" : "More plans") } footer: {
                        if account.email == nil { Text("Sign in to start a plan and check off each day.") }
                    }.listRowBackground(PilotTheme.card)
                }
                .scrollContentBackground(.hidden)
                .refreshable { await load() }
            } else if let error {
                StudyUnavailable(title: "Plans unavailable", message: error) { attempt += 1 }
            } else { ProgressView("Loading plans…") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PilotTheme.canvas)
        .screenTitle("Reading plans")
        .task(id: "\(account.owner).\(attempt)") { await load() }
    }

    private func row(_ plan: ReadingPlanSummary) -> some View {
        NavigationLink(value: StudyRoute.plan(id: plan.id, title: plan.title)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(plan.title).font(.headline)
                Text(plan.description).font(.subheadline).foregroundStyle(.secondary)
                if let progress = progress[plan.id] {
                    ProgressView(value: Double(progress.completedDays.count), total: Double(max(1, plan.length)))
                        .tint(PilotTheme.lilac).accessibilityHidden(true)
                    Text("\(progress.completedDays.count) of \(plan.length) days").font(.footnote.monospacedDigit())
                } else {
                    Text("\(plan.length) days").font(.footnote).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 4).accessibilityElement(children: .combine)
        }
    }

    private func load() async {
        let api = bible.api(account)
        do {
            let list = try await api.plans()
            var enrolled: [String: ReadingPlanProgress] = [:]
            if account.email != nil {
                for item in try await api.planProgress() { enrolled[item.planId] = item }
            }
            guard !Task.isCancelled else { return }
            plans = list
            progress = enrolled
            error = nil
        } catch {
            if !Task.isCancelled { self.error = studyMessage(error) }
        }
    }
}

struct PlanDetail: View {
    let id: String
    let title: String
    @EnvironmentObject private var account: ReaderAccount
    @EnvironmentObject private var bible: BibleStore
    @State private var plan: ReadingPlan?
    @State private var progress: ReadingPlanProgress?
    @State private var error: String?
    @State private var message = ""
    @State private var attempt = 0
    @State private var busy = false
    @State private var marking: Int?
    @State private var confirmingLeave = false
    @State private var signingIn = false

    var body: some View {
        Group {
            if let plan { content(plan) }
            else if let error { StudyUnavailable(title: "Plan unavailable", message: error) { attempt += 1 } }
            else { ProgressView("Loading plan…") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PilotTheme.canvas)
        .screenTitle(title)
        .task(id: "\(account.owner).\(attempt)") { await load() }
        .sheet(isPresented: $signingIn) { NavigationStack { ReaderSignIn { signingIn = false } } }
        .confirmationDialog("Leave this plan?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button("Leave plan", role: .destructive) { leave() }
        } message: { Text("Your checked-off days for this plan will be removed.") }
    }

    private func content(_ plan: ReadingPlan) -> some View {
        let done = Set(progress?.completedDays ?? [])
        let next = plan.days.first { !done.contains($0.day) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                summary(plan, done: done, next: next)
                if !message.isEmpty { Text(message).font(.subheadline) }
                Text("Days").font(.headline).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(plan.days) { day in
                        dayRow(day, done: done.contains(day.day), upNext: day.day == next?.day && progress != nil)
                        if day.day != plan.days.last?.day { Divider().padding(.leading, 56) }
                    }
                }
                .background(PilotTheme.card, in: RoundedRectangle(cornerRadius: 20))
            }
            .padding(22).frame(maxWidth: 560)
        }.frame(maxWidth: .infinity)
    }

    private func summary(_ plan: ReadingPlan, done: Set<Int>, next: ReadingPlan.Day?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(plan.description).fixedSize(horizontal: false, vertical: true)
            if progress != nil {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: Double(done.count), total: Double(max(1, plan.days.count))).tint(PilotTheme.lilac)
                        .accessibilityHidden(true)
                    Text("\(done.count) of \(plan.days.count) days").font(.subheadline.monospacedDigit().weight(.semibold))
                }.accessibilityElement(children: .combine)
                Divider()
                if let next {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Up next · Day \(next.day)", systemImage: "bookmark").font(.headline)
                        Text(next.label).foregroundStyle(.secondary)
                        if let first = next.readings.first {
                            NavigationLink(value: StudyRoute.chapter(ChapterRef(order: first.order, chapter: first.chapter), verse: nil)) {
                                Label("Read " + first.book + " \(first.chapter)", systemImage: "book").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                        }
                    }
                } else {
                    Label("Plan complete. Well done!", systemImage: "checkmark.seal").font(.headline)
                }
                Button("Leave plan", role: .destructive) { confirmingLeave = true }.font(.subheadline).disabled(busy)
            } else if account.email == nil {
                Text("Sign in to start this plan and check off each day.").foregroundStyle(.secondary)
                Button("Sign in") { signingIn = true }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button { start() } label: {
                    HStack {
                        if busy { ProgressView() }
                        Text("Start plan").frame(maxWidth: .infinity)
                    }
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(busy)
            }
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(PilotTheme.lilac.opacity(0.09), in: RoundedRectangle(cornerRadius: 24))
    }

    private func dayRow(_ day: ReadingPlan.Day, done: Bool, upNext: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Button { mark(day.day, completed: !done) } label: {
                Group {
                    if marking == day.day { ProgressView() }
                    else { Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2) }
                }
                .foregroundStyle(done ? PilotTheme.lilac : .secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(progress == nil || marking != nil)
            .opacity(progress == nil ? 0.4 : 1)
            .accessibilityLabel("Day \(day.day)")
            .accessibilityValue(done ? "Read" : "Not read")
            .accessibilityHint(progress == nil ? "Start the plan to check off days" : done ? "Marks the day as unread" : "Marks the day as read")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Day \(day.day)").font(.headline)
                    if upNext { Text("Up next").font(.caption.weight(.semibold)).foregroundStyle(PilotTheme.lilac) }
                }
                Text(day.label).font(.subheadline).foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(day.readings, id: \.self) { reading in
                        NavigationLink(value: StudyRoute.chapter(ChapterRef(order: reading.order, chapter: reading.chapter), verse: nil)) {
                            Text(chip(reading, many: day.readings.count > 1))
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(PilotTheme.lilac.opacity(0.1), in: Capsule())
                                .foregroundStyle(PilotTheme.lilac)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Read \(reading.book) \(reading.chapter)")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func chip(_ reading: ReadingPlan.Reading, many: Bool) -> String {
        (many ? bible.book(reading.order)?.abbreviation ?? reading.book : reading.book) + " \(reading.chapter)"
    }

    private func load() async {
        let api = bible.api(account)
        do {
            try? await bible.loadCatalog(account)
            let loaded = try await api.plan(id)
            let enrolled = account.email == nil ? nil : try await api.planProgress().first { $0.planId == id }
            guard !Task.isCancelled else { return }
            plan = loaded
            progress = enrolled
            error = nil
        } catch {
            if !Task.isCancelled { self.error = studyMessage(error) }
        }
    }

    private func start() {
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do { progress = try await bible.api(account).startPlan(id) }
            catch { message = studyMessage(error) }
        }
    }

    private func leave() {
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do {
                try await bible.api(account).leavePlan(id)
                progress = nil
            } catch { message = studyMessage(error) }
        }
    }

    private func mark(_ day: Int, completed: Bool) {
        guard progress != nil, marking == nil else { return }
        marking = day
        message = ""
        Task {
            defer { marking = nil }
            do { progress = try await bible.api(account).mark(plan: id, day: day, completed: completed) }
            catch { message = studyMessage(error) }
        }
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.flatMap { $0 }.map { $0.frame.maxX }.max() ?? 0
        return CGSize(width: width, height: rows.last?.map { $0.frame.maxY }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for item in arrange(width: bounds.width, subviews: subviews).flatMap({ $0 }) {
            subviews[item.index].place(at: CGPoint(x: bounds.minX + item.frame.minX, y: bounds.minY + item.frame.minY),
                                       proposal: ProposedViewSize(item.frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [[(index: Int, frame: CGRect)]] {
        var rows: [[(index: Int, frame: CGRect)]] = [[]]
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                rows.append([])
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rows[rows.count - 1].append((index, CGRect(origin: CGPoint(x: x, y: y), size: size)))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return rows
    }
}
