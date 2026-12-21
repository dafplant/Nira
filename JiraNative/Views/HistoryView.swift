import SwiftUI

/// An issue's history: each change with who made it and when, newest first. Loads when shown.
struct HistoryView: View {
    let issueKey: String
    /// Changes when the issue reloads, to reload this too.
    let reload: Int

    @Environment(DetailStore.self) private var details
    @State private var entries: [HistoryEntry]?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error, entries == nil {
                Text("Couldn't load history: \(error)").foregroundStyle(Theme.muted)
            } else if let entries {
                if entries.isEmpty { Text("No changes yet").foregroundStyle(Theme.muted) }
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { row($0) }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: "\(issueKey)|\(reload)") {
            do {
                let loaded = try await details.history(issueKey)
                guard !Task.isCancelled else { return }
                entries = loaded
                error = nil
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func row(_ e: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                AvatarView(user: e.author, size: 20)
                Text(e.author?.displayName ?? "Unknown").fontWeight(.semibold)
                if let date = JiraDate.parse(e.created) {
                    Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Theme.muted)
                }
            }
            ForEach(Array(e.changes.enumerated()), id: \.offset) { _, change in
                line(change)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, UIScale.pt(20) + 6)
            }
        }
        .font(.ui(.callout))
        .textSelection(.enabled)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Theme.border.frame(height: 1) }
    }

    private func line(_ c: HistoryEntry.Change) -> Text {
        let field = Text(c.field).foregroundStyle(Theme.muted)
        guard let from = c.from, let to = c.to else { return Text("\(field) edited") }
        return Text("\(field)  \(from) → \(Text(to).fontWeight(.medium))")
    }
}
