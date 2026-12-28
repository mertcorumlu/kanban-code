import SwiftUI
import KanbanCodeCore

extension Color {
    /// The color of a project name, for the current appearance.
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
