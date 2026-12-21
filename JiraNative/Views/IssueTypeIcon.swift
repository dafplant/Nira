import SwiftUI

/// An issue type as a flat coloured icon. Sites name their own types ("Dev Task"),
/// so a name is matched on the standard type it contains.
struct IssueTypeIcon: View {
    let name: String
    var size: CGFloat = 14

    /// In order: "Sub-task" has to match before "task".
    private static let kinds: [(match: String, glyph: SidebarIcon.Glyph, color: UInt32)] = [
        ("epic", .bolt, 0x904EE2),
        ("bug", .bug, 0xE2483D),
        ("sub-task", .subtask, 0x8993A4),
        ("subtask", .subtask, 0x8993A4),
        ("story", .bookmark, 0x63BA3C),
        ("spike", .magnifier, 0xF5A623),
        ("task", .check, 0x4BADE8),
    ]

    var body: some View {
        let kind = Self.kinds.first { name.localizedCaseInsensitiveContains($0.match) }
        SidebarIcon(glyph: kind?.glyph ?? .dot, size: UIScale.pt(size), color: Color(hex: kind?.color ?? 0x8993A4))
            .help(name)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
    }
}
