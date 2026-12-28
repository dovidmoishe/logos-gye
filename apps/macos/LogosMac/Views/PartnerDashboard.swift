import SwiftUI

struct PartnerDashboard: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var rows: [PartnerAgreement] = []
    @State private var revision = 0
    @State private var busy = false
    @State private var error: String?
    @State private var invitation: PartnerAgreement?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    PageHeader(title: "Partners", subtitle: "Check in with someone you trust")
                    if app.account.isSignedIn {
                        Button("Refresh", systemImage: "arrow.clockwise") { Task { await update() } }
                            .disabled(busy)
                    }
                }
                if let email = app.account.email, app.account.isSignedIn {
                    if let error { Text(error).foregroundStyle(.secondary) }
                    if busy { ProgressView() }
                    if !rows.isEmpty {
                        Card { PartnerOverview(rows: rows, email: email) }
                    } else if !busy && error == nil {
                        Text("No partners yet. Invite someone from your phone or the web dashboard.")
                    }
                    ForEach(rows.sorted { $0.priority < $1.priority }) { row in
                        partner(row, outgoing: row.outgoing(email))
                    }.disabled(busy)
                    if let base = APIConfiguration.origin {
                        Link("Manage invitations and sharing on the web ↗", destination: base.appendingPathComponent("dashboard/partners"))
                    }
                } else {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Weekly reports", systemImage: "person.2").font(.headline)
                            Text("Sign in to respond to invitations and see reports people have agreed to share with you. Site names and private check-ins stay private.")
                            Button("Sign In…") { model.signInPresented = true }.buttonStyle(.borderedProminent)
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Reach out").font(.headline)
                        ShareLink(item: "I’m having a hard moment. Can you call me or stay on chat for a few minutes?") {
                            Label("Ask for support", systemImage: "message")
                        }
                        Text("Choose who gets your message in the share sheet. Reports aren’t included.").foregroundStyle(.secondary)
                    }
                }
                Card { VulnerableReminders() }
            }
            .frame(maxWidth: 740, alignment: .leading).padding(36).frame(maxWidth: .infinity)
        }
        .background(Theme.paper)
        .navigationTitle("Partners")
        .task(id: phase) { if phase == .active && app.account.isSignedIn { await update() } }
        .alert("Accept weekly reports?", isPresented: Binding(get: { invitation != nil }, set: { if !$0 { invitation = nil } }), presenting: invitation) { row in
            Button("Accept") { respond(row, "accept") }
            Button("Cancel", role: .cancel) {}
        } message: { row in
            Text("See weekly grouped counts of blocked adult-site requests from " + row.owner + " on " + (row.reportingDeviceName ?? "their selected device") + ". Your own report stays private.")
        }
    }

    private func partner(_ row: PartnerAgreement, outgoing: Bool) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text(outgoing ? "Your report" : "Their report").font(.subheadline).foregroundStyle(.secondary)
                Text(outgoing ? row.recipient : row.owner).font(.headline).privacySensitive()
                if let device = row.reportingDeviceName { Text(device).foregroundStyle(.secondary) }
                if row.active {
                    PartnerSnapshot {
                        let data = try await app.account.perform("account/agreements/" + row.id.uuidString.lowercased() + "/report", method: "GET", body: nil, personal: true)
                        return try JSONDecoder().decode(PartnerWeek.self, from: data)
                    }.id(revision)
                    Divider()
                    if row.recipient.contains("@") {
                        alertOption("Block check-in emails", mine: outgoing ? row.ownerAlerts : row.partnerAlerts, other: outgoing ? row.partnerAlerts : row.ownerAlerts, row: row, path: "alerts", editable: true)
                        Text("Both must agree to share this week’s observed count and email the recipient after a block, at most once an hour.").font(.footnote)
                        alertOption("Protection alerts", mine: outgoing ? row.ownerGap : row.partnerGap, other: outgoing ? row.partnerGap : row.ownerGap, row: row, path: "protection-gaps", editable: !outgoing || row.ownerGap == true)
                        Text("Both must agree to email the recipient if protection is off or the phone goes 48 hours without an update. Enable sending on the reporting phone.").font(.footnote)
                    }
                    if !outgoing {
                        ShareLink(item: PartnerAgreement.checkIn) { Label("Ask how they’re doing", systemImage: "message") }
                    }
                } else if row.priority < 3 && row.needsRenewal == true {
                    Text(outgoing ? "Send a new invitation from the reporting phone." : "Ask them to send a new invitation.")
                } else if row.status == "Pending" {
                    Text("Expires " + Date(timeIntervalSince1970: row.expiresAt / 1000).formatted(date: .abbreviated, time: .omitted))
                    if outgoing { Text("Waiting for them to accept.") }
                    else {
                        HStack {
                            Button("Review invitation") { invitation = row }
                            Button("Decline") { respond(row, "decline") }
                        }
                    }
                } else { Text(row.status).foregroundStyle(.secondary) }
            }
        }
    }

    private func alertOption(_ title: String, mine: Bool?, other: Bool?, row: PartnerAgreement, path: String, editable: Bool) -> some View {
        HStack {
            Toggle(title, isOn: Binding(get: { mine == true }, set: { enabled in
                Task { await update(row, suffix: "/" + path, body: ["enabled": enabled]) }
            })).disabled(!editable)
            Spacer()
            Text(mine == true ? (other == true ? "Both agreed" : "Waiting for them") : (other == true ? "They agreed" : "Off")).foregroundStyle(.secondary)
        }
    }

    private func respond(_ row: PartnerAgreement, _ action: String) {
        var body = ["action": action, "scope": PartnerAgreement.scope]
        body["deviceId"] = row.reportingDeviceId
        Task { await update(row, body: body) }
    }

    private func update(_ row: PartnerAgreement? = nil, suffix: String = "", body: [String: Any]? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        do {
            let path = "account/agreements" + (row.map { "/" + $0.id.uuidString.lowercased() } ?? "") + suffix
            let data = try await app.account.perform(path, method: row == nil ? "GET" : "PATCH", body: body, personal: true)
            rows = try JSONDecoder().decode([PartnerAgreement].self, from: data)
            revision += 1
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
            rows = []
        }
    }
}
