import SwiftUI
import UserNotifications

struct PartnerAgreement: Decodable, Identifiable {
    static let scope = "weekly-blocked-counts-v1"
    let id: UUID
    let recipient: String
    let owner: String
    let status: String
    let expiresAt: Double
    let canShareBack: Bool?
    let reportingDeviceId: String?
    let reportingDeviceName: String?
    let needsRenewal: Bool?
    let ownerGap: Bool?
    let partnerGap: Bool?
    let ownerAlerts: Bool?
    let partnerAlerts: Bool?
}

struct PartnerActivity: Decodable {
    let status: String
    let groupedRequests: Int?
    var description: String {
        switch status {
        case "observed": return "Grouped requests observed: " + String(groupedRequests ?? 0)
        case "awaiting_source": return "Activity reporting hasn’t been connected for this device yet."
        default: return "Waiting for the first reported block."
        }
    }
}
struct PartnerWeek: Decodable {
    struct Observations: Decodable { let coverage: String; let groupedRequests: Int? }
    let observations: Observations?
    enum Status: String, Decodable { case available, unavailable, awaitingFirstWeek = "awaiting_first_week" }
    let status: Status
    let weekStart: Double
    let weekEnd: Double
    let groupedRequests: Int?
}

extension PartnerAgreement {
    static let checkIn = "Hey, I’m thinking of you. How’s today going? Want to talk for a few minutes?"
    var active: Bool { status == "Connected" && needsRenewal != true }
    var priority: Int { status == "Pending" ? 0 : active ? 1 : status == "Connected" ? 2 : 3 }
    func outgoing(_ email: String) -> Bool { owner.lowercased() == email.lowercased() }
}

struct PartnerOverview: View {
    let rows: [PartnerAgreement]
    let email: String

    var body: some View {
        let active = rows.filter(\.active)
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("People you support", value: String(active.filter { !$0.outgoing(email) }.count))
            LabeledContent("People supporting you", value: String(active.filter { $0.outgoing(email) }.count))
            let pending = rows.filter { !$0.outgoing(email) && $0.status == "Pending" && $0.needsRenewal != true }.count
            if pending > 0 {
                Label("Invitations to review: " + String(pending), systemImage: "envelope")
            }
        }
    }
}

struct PartnerSnapshot: View {
    let load: () async throws -> PartnerWeek
    @State private var report: PartnerWeek?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let report {
                let utc = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(secondsFromGMT: 0)!)
                let start = Date(timeIntervalSince1970: report.weekStart / 1000).formatted(utc)
                let end = Date(timeIntervalSince1970: report.weekEnd / 1000 - 1).formatted(utc)
                Text(start + " – " + end + " UTC").font(.subheadline).foregroundStyle(.secondary)
                if report.status == .awaitingFirstWeek {
                    Text("Waiting for the first full week together.")
                } else if report.status == .available, let count = report.groupedRequests {
                    LabeledContent("Grouped blocked requests", value: String(count))
                } else if let observed = report.observations, observed.coverage != "unknown", let count = observed.groupedRequests {
                    Text("Observed blocks: \(count). Coverage was incomplete.")
                } else {
                    Text("No report data. Activity is unknown.")
                }
                Text("Background activity can trigger blocks. A count can’t tell you what someone intended.").font(.footnote).foregroundStyle(.secondary)
            } else if failed {
                Text("Report unavailable. Refresh to try again.")
            } else { ProgressView("Loading report") }
        }
        .task {
            do { report = try await load() }
            catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct VulnerableReminders: View {
    nonisolated static let prefix = "support-window."
    @Environment(\.scenePhase) private var phase
    @State private var weekday = 0
    @State private var time = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now) ?? .now
    @State private var scheduled: [UNNotificationRequest] = []
    @State private var error: String?
    @State private var denied = false
    @State private var busy = false
    private let center = UNUserNotificationCenter.current()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Vulnerable hours", systemImage: "clock").font(.headline)
            Text("Pick a time just before things usually get difficult. This device will show “Take a moment. How are you doing?”").font(.callout).foregroundStyle(.secondary)
            ForEach(scheduled, id: \.identifier) { request in
                HStack {
                    Text(description(request))
                    Spacer()
                    Button("Remove", role: .destructive) {
                        center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
                        scheduled.removeAll { $0.identifier == request.identifier }
                        error = nil
                    }.accessibilityLabel("Remove " + description(request))
                }
            }
            Picker("Repeat", selection: $weekday) {
                Text("Every day").tag(0)
                ForEach(1...7, id: \.self) { day in
                    Text(Calendar.current.weekdaySymbols[day - 1]).tag(day)
                }
            }.pickerStyle(.menu)
            DatePicker("Remind me at", selection: $time, displayedComponents: .hourAndMinute)
            Button("Add reminder") {
                busy = true
                Task { await add() }
            }.buttonStyle(.borderedProminent).disabled(scheduled.count >= 12)
            if scheduled.count >= 12 { Text("Remove a reminder to add another.").font(.footnote) }
            if denied { Text("Allow notifications for Logos in Settings to receive reminders.") }
            if let error { Text(error).font(.footnote) }
        }
        .buttonStyle(.borderless)
        .disabled(busy)
        .task(id: phase) {
            guard phase == .active, !busy else { return }
            await reload()
        }
    }

    private func description(_ request: UNNotificationRequest) -> String {
        guard let trigger = request.trigger as? UNCalendarNotificationTrigger,
              let date = trigger.nextTriggerDate() else { return "Reminder" }
        let day = trigger.dateComponents.weekday.map { Calendar.current.weekdaySymbols[$0 - 1] } ?? "Every day"
        return day + " · " + date.formatted(date: .omitted, time: .shortened)
    }

    private func reload() async {
        let requests = await center.pendingNotificationRequests()
        let permission = await center.notificationSettings()
        guard !Task.isCancelled else { return }
        denied = permission.authorizationStatus == .denied
        scheduled = requests.filter { $0.identifier.hasPrefix(Self.prefix) }.sorted {
            ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture <
                (($1.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture)
        }
    }

    @MainActor private func add() async {
        defer { busy = false }
        error = nil
        var parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        if weekday != 0 { parts.weekday = weekday }
        guard !scheduled.contains(where: { request in
            guard let existing = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents else { return false }
            return existing.hour == parts.hour && existing.minute == parts.minute &&
                (existing.weekday == nil || parts.weekday == nil || existing.weekday == parts.weekday)
        }) else {
            error = "A reminder already covers this time."
            return
        }
        do {
            guard try await center.requestAuthorization(options: [.alert]) else { denied = true; return }
            let content = UNMutableNotificationContent()
            content.body = "Take a moment. How are you doing?"
            let id = Self.prefix + "\(weekday).\(parts.hour ?? 0).\(parts.minute ?? 0)"
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)))
            await reload()
        } catch { self.error = "Couldn’t save this reminder. Try again." }
    }
}
