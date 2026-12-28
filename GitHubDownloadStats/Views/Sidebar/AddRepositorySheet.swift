import SwiftUI

struct AddRepositorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var includeForks = UserDefaults.standard.bool(forKey: SettingsKeys.newAccountForks)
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
                    Text("Add from GitHub").font(.title3.bold())
                    Text("Paste a link, or type a name. It can be yours or anyone’s.").foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            TextField("GitHub link or name", text: $input, prompt: Text("owner/repository, or a username"))
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(add)
                .disabled(isWorking)

            Group {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.statusFailure)
                } else {
                    switch parsed {
                    case .repository(let ref):
                        Label("Adds the repository \(ref.fullName)", systemImage: "shippingbox")
                    case .account(let ref):
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Follows @\(ref.login): adds all of their repositories, and new ones as they appear.",
                                  systemImage: "person.crop.circle.badge.plus")
                            Toggle("Include forks (their copies of other people’s code)", isOn: $includeForks)
                                .toggleStyle(.checkbox)
                            if !usingToken {
                                Label("GitHub allows 60 requests an hour without a token, so a large account fills in over a few hours. Add a token in Settings › GitHub to speed it up.",
                                      systemImage: "info.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    case nil:
                        if input.isEmpty {
                            if model.hasToken && model.rateLimit.tokenRejected {
                                Label("GitHub rejected your token, so only public repositories and accounts can be added. Save a new token in Settings.",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color.statusWarning)
                            } else {
                                Text(model.hasToken ? "Your token is in use, so private repositories you can see work too." : "Anything public works straight away. Private repositories need a token, in Settings › GitHub.")
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Label("That doesn’t look like a repository or a username. Try owner/repository.", systemImage: "questionmark.circle")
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
                errorMessage = "GitHub couldn’t find that \(parsed.isAccount ? "person or organisation" : "repository")."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private extension TrackingInput {
    var isAccount: Bool { if case .account = self { return true } else { return false } }
}
