import SwiftUI

/// Jira's priority as a coloured arrow. Sites name their own priorities ("P2 (High)"),
/// so a name is matched on the standard one it contains, or on its P number.
/// Takes the same space with or without an icon, so rows line up.
struct PriorityIcon: View {
    let priority: IssueFields.Named?

    /// In order: "highest" and "lowest" have to match before "high" and "low".
    private static let known: [(matches: [String], icon: String, color: UInt32)] = [
        (["highest", "critical", "blocker"], "⇈", 0xD04437),
        (["lowest", "trivial"], "⇊", 0x57A55A),
        (["high", "major"], "↑", 0xE2483D),
        (["medium", "normal"], "=", 0xE97F33),
        (["low", "minor"], "↓", 0x2A8735),
        (["p1"], "⇈", 0xD04437),
        (["p2"], "↑", 0xE2483D),
        (["p3"], "=", 0xE97F33),
        (["p4"], "↓", 0x2A8735),
        (["p5"], "⇊", 0x57A55A),
    ]

    var body: some View {
        Color.clear
            .frame(width: UIScale.pt(12), height: UIScale.pt(14))
            .overlay {
                if let priority, let style = Self.style(priority.name) {
                    Text(style.icon).fontWeight(.bold).foregroundStyle(Color(hex: style.color))
                        .fixedSize()
                        .help(priority.name)
                        .accessibilityLabel("\(priority.name) priority")
                }
            }
    }

    private static func style(_ name: String) -> (icon: String, color: UInt32)? {
        let name = name.lowercased()
        return known.first { $0.matches.contains(where: name.contains) }.map { ($0.icon, $0.color) }
    }
}
