import SwiftUI

/// What the updater has to say: a title, a line of text, the release notes and the choices.
struct UpdateDialog: View {
    struct Choice: Identifiable {
        let title: String
        let response: NSApplication.ModalResponse
        var primary = false
        var isCancel = false
        var id: String { title }
    }

    let title: String
    let text: String
    let notes: String?
    /// Left to right, as shown.
    let choices: [Choice]
    /// A download under way: its bar and status in place of the text.
    var progress: UpdateProgress? = nil
    var choose: (NSApplication.ModalResponse) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                LegroomBadge(size: 56)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title3.bold())
                    if let progress {
                        UpdateProgressView(progress: progress)
                    } else {
                        Text(text)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let notes { UpdateNotes(notes: notes) }
            HStack {
                Spacer()
                ForEach(choices) { choice in
                    UpdateChoiceButton(choice: choice, disabled: progress.map { $0.phase != .downloading } ?? false) {
                        choose(choice.response)
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(Theme.surface, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border) }
        .tint(Theme.accent)
    }
}

private struct UpdateNotes: View {
    let notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What’s new").font(.headline)
            ScrollView {
                Text(notes)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Theme.workspace, in: .rect(cornerRadius: 10))
    }
}

private struct UpdateChoiceButton: View {
    let choice: UpdateDialog.Choice
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        if choice.primary {
            Button(choice.title, action: action).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        } else {
            Button(choice.title, action: action).disabled(disabled)
                .keyboardShortcut(choice.isCancel ? .cancelAction : nil)
        }
    }
}

private struct UpdateProgressView: View {
    let progress: UpdateProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(status).foregroundStyle(.secondary)
            ProgressView(value: progress.fraction)
            Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private var status: String {
        switch progress.phase {
        case .downloading: String(localized: "Downloading Legroom \(progress.version)…")
        case .installing: String(localized: "Checking and installing…")
        case .restarting: String(localized: "Installed. Restarting Legroom…")
        }
    }

    private var detail: String {
        guard progress.phase == .downloading, progress.totalBytes > 0 else { return " " }
        return String(localized: "\(progress.receivedBytes.sizeText) of \(progress.totalBytes.sizeText)")
    }
}
