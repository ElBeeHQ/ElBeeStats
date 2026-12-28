import SwiftUI

struct AddRepositorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var includeForks = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    private var parsed: TrackingInput? { TrackingInput(input) }
    private var usingToken: Bool { model.hasToken && !model.rateLimit.tokenRejected }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "shippingbox.and.arrow.backward")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.brandAccentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Track Downloads").font(.title3.bold())
                    Text("Enter owner/repo, a GitHub username, or a GitHub URL.").foregroundStyle(.secondary)
                }
            }

            TextField("owner/repo, username, or https://github.com/…", text: $input)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(add)
                .disabled(isWorking)

            Group {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                } else {
                    switch parsed {
                    case .repository(let ref):
                        Label("Will track \(ref.fullName)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .account(let ref):
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Will follow @\(ref.login): adds all of their repositories and checks for new ones automatically.",
                                  systemImage: "person.crop.circle.badge.plus")
                                .foregroundStyle(.green)
                            Toggle("Include forks", isOn: $includeForks)
                                .toggleStyle(.checkbox)
                            if !usingToken {
                                Label("Without a token you get 60 requests/hour, about one per repository. Large accounts fill in over several hours; add a token in Settings to speed this up.",
                                      systemImage: "info.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    case nil:
                        if input.isEmpty {
                            if model.hasToken && model.rateLimit.tokenRejected {
                                Label("GitHub rejected your token, so only public repositories and accounts can be added. Save a new token in Settings.",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            } else {
                                Text(model.hasToken ? "Using your Personal Access Token." : "Public repositories work without a token (60 requests/hour).")
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Label("Not a recognised repository or username", systemImage: "questionmark.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                if isWorking { ProgressView().controlSize(.small); Text("Contacting GitHub…").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(addTitle, action: add)
                    .buttonStyle(.accentProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(parsed == nil || isWorking)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { focused = true }
        .onChange(of: input) { errorMessage = nil }
    }

    private var addTitle: String {
        if case .account = parsed { return "Follow" }
        return "Add"
    }

    private func add() {
        guard let parsed, !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                switch parsed {
                case .repository:
                    _ = try await model.addRepository(input: input)
                case .account(let ref):
                    try await model.addAccount(login: ref.login, includeForks: includeForks)
                }
                dismiss()
            } catch GitHubAPIError.notFound {
                errorMessage = "GitHub couldn’t find that \(parsed.isAccount ? "user or organization" : "repository")."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private extension TrackingInput {
    var isAccount: Bool { if case .account = self { return true } else { return false } }
}
