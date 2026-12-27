import SwiftUI

struct ProtectionView: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyWindowModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var confirmRemoval = false

    private var protection: Protection { app.protection }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(title: "Protection", subtitle: "Website filter for this Mac")
                statusCard
                if protection.supported {
                    if protection.status == .awaitingApproval { approvalCard }
                    filterOptions
                    checkCard
                    accountCard
                    coverage
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(36)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper)
        .navigationTitle("Protection")
        .disabled(protection.busy)
        .overlay { if protection.busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .task(id: phase) { if phase == .active { await protection.refresh() } }
        .task(id: app.account.isSignedIn) {
            if app.account.isSignedIn, protection.supported, protection.resolverURL == nil { try? await protection.connect() }
            await protection.refresh()
        }
        .confirmationDialog("Remove the Logos DNS configuration from this Mac?", isPresented: $confirmRemoval) {
            Button("Remove Configuration", role: .destructive) { Task { await protection.remove() } }
        } message: {
            Text("This Mac goes back to its normal DNS and websites are no longer filtered.")
        }
    }

    // MARK: Status

    private var statusCard: some View {
        Card {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(protection.isFiltering ? Theme.lilac : .secondary)
                    .frame(width: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(statusTitle).font(Theme.display(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                    Text(statusDetail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let error = protection.readError { Text(error).font(.callout).foregroundStyle(.red) }
                    if let message = protection.message { Text(message).font(.callout) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var statusSymbol: String {
        guard protection.supported else { return "exclamationmark.shield" }
        switch protection.status {
        case .families, .logos, .other: return "checkmark.shield.fill"
        case .awaitingApproval: return "shield.lefthalf.filled"
        case .off, .unknown: return "shield.slash"
        }
    }

    private var statusTitle: String {
        guard protection.supported else { return "Filtering isn’t available in this build" }
        switch protection.status {
        case .unknown: return protection.readError == nil ? "Checking status…" : "Status unavailable"
        case .off: return "Filter is off"
        case .awaitingApproval: return "One step left"
        case .families, .logos, .other: return "Filter is on"
        }
    }

    private var statusDetail: String {
        guard protection.supported else {
            return "Website filtering uses Apple’s DNS Settings capability, which needs a copy of Logos signed by the Logos team. Install the release version of Logos for Mac to turn it on."
        }
        switch protection.status {
        case .unknown: return "Reading this Mac’s DNS settings."
        case .off: return "Turn on the filter to block adult websites in every browser and app on this Mac."
        case .awaitingApproval: return "macOS needs your approval before Logos can filter this Mac."
        case .families: return "Cloudflare for Families is filtering adult and malware sites. Its blocks stay private and don’t appear in partner reports."
        case .logos: return "Logos DNS is filtering adult sites. Eligible blocks can count in reports you’ve agreed to share with a partner."
        case .other: return "A Logos DNS configuration is active on this Mac. Run a check to confirm it’s blocking."
        }
    }

    private var approvalCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Approve the filter", systemImage: "gearshape").font(.headline)
                Text("Open System Settings → Network → Filters (VPN & Filters on some versions of macOS). Under DNS, select Logos and turn it on, then come back here.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Open Network Settings") { protection.openNetworkSettings() }.keyboardShortcut(.defaultAction)
                    Button("Check Again") { Task { await protection.refresh() } }
                }
            }
        }
    }

    // MARK: Options

    private var filterOptions: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Filter").font(.headline)
                if app.account.isSignedIn {
                    option(title: "Logos DNS", detail: "Filters adult sites and can share grouped block counts under your partner agreement.",
                           active: protection.status == .logos, action: "Use Logos DNS") { Task { await protection.useLogosDNS() } }
                    Divider()
                }
                option(title: "Cloudflare for Families", detail: "Filters adult and malware sites privately. Nothing is shared with a partner.",
                       active: protection.status == .families, action: protection.status == .off ? "Turn On" : "Switch") {
                    Task { await protection.useFamilies() }
                }
                if protection.status != .off && protection.status != .unknown {
                    Divider()
                    Button("Remove Configuration…", role: .destructive) { confirmRemoval = true }
                }
            }
        }
    }

    private func option(title: String, detail: String, active: Bool, action: String, perform: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.body.weight(.semibold))
                    if active {
                        Text("Active").font(.caption.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.selection, in: Capsule()).foregroundStyle(Theme.lilac)
                    }
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if !active { Button(action, action: perform) }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Check

    private var checkCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Connection check").font(.headline)
                Text("Looks up a harmless adult-category test site and a normal site to confirm the filter is blocking on this network.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(app.account.isSignedIn ? "Test and Save Result" : "Test Website Filter") { Task { await protection.runCheck() } }
                if let last = protection.lastCheck { Text(last).font(.callout).textSelection(.enabled) }
            }
        }
    }

    // MARK: Account

    @ViewBuilder private var accountCard: some View {
        if app.account.isSignedIn {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Account").font(.headline)
                    Text(protection.deviceIssue ?? (protection.resolverURL == nil
                        ? "Connecting this Mac to your account…"
                        : "This Mac appears under Devices in your Logos account. Checks you save show up there."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Reconnect This Mac") { Task { await protection.reconnect() } }
                }
            }
        } else {
            SignInPrompt(message: "Sign in to use Logos DNS, save checks to your account and count this Mac in partner reports. The family filter works without an account.")
        }
    }

    private var coverage: some View {
        DisclosureGroup("Coverage and troubleshooting") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Run the check again after changing networks. Cached DNS answers can linger for a few minutes.")
                Text("A VPN, iCloud Private Relay or a browser’s own secure DNS setting can bypass the filter. Turn off secure DNS in your browser if a blocked site still loads.")
                Text("Browsers may show a connection error for a blocked site. To stop filtering, remove the configuration here or turn it off in Network settings.")
            }
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
        }
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }
}
