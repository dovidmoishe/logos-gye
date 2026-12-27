import SwiftUI

/// Email and six-digit code sign-in, the same flow as the iPhone app.
struct SignInView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case email, code }

    private var validEmail: Bool {
        email.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image("BrandMark").resizable().frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(codeSent ? "Check your email" : "Sign in to Logos").font(Theme.display(24, relativeTo: .title))
                        .accessibilityAddTraits(.isHeader)
                    Text(codeSent ? "We sent a six-digit code to \(email)." : "Sync highlights, notes, saved verses and reading plans with your iPhone.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if codeSent {
                TextField("Six-digit code", text: $code)
                    .textFieldStyle(.roundedBorder)
                    .font(.title2.monospacedDigit())
                    .textContentType(.oneTimeCode)
                    .focused($focus, equals: .code)
                    .onChange(of: code) { _, value in
                        let digits = String(value.filter(\.isNumber).prefix(6))
                        if digits != value { code = digits }
                        if digits.count == 6 && !busy { verify() }
                    }
                    .onSubmit(verify)
                    .accessibilityLabel("Six-digit code")
            } else {
                TextField("Email address", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.emailAddress)
                    .focused($focus, equals: .email)
                    .onSubmit(sendCode)
                    .accessibilityLabel("Email address")
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if codeSent {
                    Button("Use a Different Email") { codeSent = false; code = ""; error = nil; focus = .email }
                    Button("Resend Code") { sendCode() }.disabled(busy)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if codeSent {
                    Button("Sign In", action: verify).keyboardShortcut(.defaultAction).disabled(code.count != 6 || busy)
                } else {
                    Button("Send Code", action: sendCode).keyboardShortcut(.defaultAction).disabled(!validEmail || busy)
                }
            }
            Text("Guests can read, search and see the verse of the day without an account.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 440)
        .onAppear { focus = .email }
    }

    private func sendCode() {
        guard validEmail else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await app.account.sendCode(to: email.trimmingCharacters(in: .whitespaces).lowercased())
                codeSent = true
                focus = .code
            } catch { self.error = error.localizedDescription }
        }
    }

    private func verify() {
        guard code.count == 6, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await app.account.verify(email: email.trimmingCharacters(in: .whitespaces).lowercased(), code: code)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                code = ""
            }
        }
    }
}
