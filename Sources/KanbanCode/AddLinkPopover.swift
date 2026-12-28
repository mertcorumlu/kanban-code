import SwiftUI
import KanbanCodeCore

/// Popover for manually adding a Session, Branch, Issue, or PR link to a card.
struct AddLinkPopover: View {
    var sessions: [LinkableSession] = []
    var onAddSession: (String) -> Void = { _ in }
    var onAddBranch: (String) -> Void = { _ in }
    var onAddIssue: (Int) -> Void = { _ in }
    var onAddPR: (Int) -> Void = { _ in }

    @State private var linkType = "session"
    @State private var sessionId: String?
    @State private var branchText = ""
    @State private var numberText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Link")
                .font(.app(.subheadline).bold())

            Picker("Type", selection: $linkType) {
                Text("Session").tag("session")
                Text("Branch").tag("branch")
                Text("Issue").tag("issue")
                Text("PR").tag("pr")
            }
            .pickerStyle(.segmented)

            if linkType == "session" {
                sessionList
            } else if linkType == "branch" {
                TextField("Branch name", text: $branchText)
                    .textFieldStyle(.roundedBorder)
            } else {
                HStack {
                    Text("#")
                        .foregroundStyle(.secondary)
                    TextField("Number", text: $numberText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                }
            }

            HStack {
                Spacer()
                Button("Add") {
                    if linkType == "session" {
                        if let sessionId { onAddSession(sessionId) }
                    } else if linkType == "branch" {
                        let branch = branchText.trimmingCharacters(in: .whitespaces)
                        guard !branch.isEmpty else { return }
                        onAddBranch(branch)
                    } else {
                        guard let number = Int(numberText.trimmingCharacters(in: .whitespaces)),
                              number > 0 else { return }
                        if linkType == "pr" {
                            onAddPR(number)
                        } else {
                            onAddIssue(number)
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isAddDisabled)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 340)
    }

    @ViewBuilder private var sessionList: some View {
        if sessions.isEmpty {
            Text("No Claude session can be linked. A task with its own terminal keeps its session.")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            List(selection: $sessionId) {
                sessionSection("Open now", sessions.filter(\.isOpen))
                sessionSection("Closed", sessions.filter { !$0.isOpen })
            }
            .frame(height: 240)
            if let holder = sessions.first(where: { $0.id == sessionId })?.currentCard {
                Text("This takes the session off “\(holder)”.")
                    .font(.app(.caption))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func sessionSection(_ title: String, _ items: [LinkableSession]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.app(.body)).lineLimit(1)
                        HStack(spacing: 6) {
                            ProjectLabel(name: item.folder)
                            if let card = item.currentCard {
                                Text("on “\(card)”").foregroundStyle(.secondary)
                            }
                        }
                        .font(.app(.caption))
                        .lineLimit(1)
                    }
                    .tag(item.id)
                }
            }
        }
    }

    private var isAddDisabled: Bool {
        if linkType == "session" {
            return sessionId == nil
        } else if linkType == "branch" {
            return branchText.trimmingCharacters(in: .whitespaces).isEmpty
        } else {
            return Int(numberText.trimmingCharacters(in: .whitespaces)) == nil
        }
    }
}
