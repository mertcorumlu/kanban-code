import AppKit
import Testing
@testable import KanbanCode

@Suite("Editor discovery")
struct EditorDiscoveryTests {
    @Test("An editor that is not on this Mac gives way to one that is")
    func missingEditorFallsBack() {
        let resolved = EditorDiscovery.resolve("com.example.not-installed")
        #expect(resolved == EditorDiscovery.defaultBundleId)
        #expect(NSWorkspace.shared.urlForApplication(withBundleIdentifier: resolved) != nil)
    }

    @Test("An installed editor is kept")
    func installedEditorIsKept() {
        #expect(EditorDiscovery.resolve("com.apple.TextEdit") == "com.apple.TextEdit")
    }
}
