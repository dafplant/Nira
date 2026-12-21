import SwiftUI

/// An issue key in a list row, as wide as the list's longest key so the titles line up.
struct IssueKeyText: View {
    let key: String
    /// Characters in the list's longest key.
    let length: Int

    var body: some View {
        Text(String(repeating: "0", count: max(length, key.count)))
            .hidden()
            .overlay(alignment: .leading) { Text(key).foregroundStyle(Theme.muted) }
            .font(.ui(.callout).monospaced())
            .lineLimit(1)
            .fixedSize()
    }
}

extension Sequence<Issue> {
    /// Characters in the longest key, for `IssueKeyText`.
    var longestKey: Int { map(\.key.count).max() ?? 0 }
}
