import SwiftUI
import KanbanCodeCore

extension Color {
    /// The color of a project or tag name, for the current appearance.
    init(name: String) {
        let color = NameColor(name)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let rgb = color.rgb(dark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }
}

/// A project's name in its color.
struct ProjectLabel: View {
    let name: String

    var body: some View {
        Label(name, systemImage: "folder").foregroundStyle(Color(name: name))
    }
}

struct TagChips: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(.app(.caption2, weight: .medium))
                    .foregroundStyle(Color(name: tag))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(name: tag).opacity(0.15), in: Capsule())
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tags: \(tags.joined(separator: ", "))")
    }
}

extension Notification.Name {
    /// Opens the tags of the card in userInfo["cardId"].
    static let kanbanCodeEditTags = Notification.Name("kanbanCodeEditTags")
}

struct EditTagsPresenter: ViewModifier {
    let store: BoardStore
    @State private var target: Target?

    private struct Target: Identifiable { let id: String }

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .kanbanCodeEditTags).receive(on: RunLoop.main)) { note in
                target = (note.userInfo?["cardId"] as? String).map(Target.init)
            }
            .sheet(item: $target) { target in
                EditTagsDialog(tags: store.state.links[target.id]?.tags ?? []) { tags in
                    if let tags { store.dispatch(.setCardTags(cardId: target.id, tags: tags)) }
                    self.target = nil
                }
            }
    }
}

private struct EditTagsDialog: View {
    let tags: [String]
    /// nil when cancelled.
    let onClose: ([String]?) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tags").font(.app(.title3)).fontWeight(.semibold)
            TextField("bug, design, urgent", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
            TagChips(tags: CardTags.parse(text))
            HStack {
                Spacer()
                Button("Cancel") { onClose(nil) }.keyboardShortcut(.cancelAction)
                Button("Save") { onClose(CardTags.parse(text)) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 350)
        .onAppear {
            text = tags.joined(separator: ", ")
            focused = true
        }
    }
}
