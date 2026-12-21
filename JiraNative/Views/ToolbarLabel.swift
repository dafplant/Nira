import SwiftUI

/// A toolbar button's flat icon and title.
struct ToolbarLabel: View {
    let title: String
    let glyph: SidebarIcon.Glyph

    init(_ title: String, _ glyph: SidebarIcon.Glyph) {
        self.title = title
        self.glyph = glyph
    }

    var body: some View {
        // The toolbar leaves less room before a custom icon than before a system one.
        Label { Text(title) } icon: { SidebarIcon(glyph: glyph, size: 14).padding(.leading, 5) }
            .labelStyle(.titleAndIcon)
    }
}
