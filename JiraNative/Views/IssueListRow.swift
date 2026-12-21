import SwiftUI

/// One issue as a list row, in the backlog and the epics list. Click opens it in a tab.
struct IssueListRow: View {
    @Environment(AppSettings.self) private var settings
    @Environment(BoardStore.self) private var board
    @Environment(StarStore.self) private var stars
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    let issue: Issue
    /// Shows a star to click on every row, instead of only marking starred ones.
    var starButton = false

    var body: some View {
        let f = issue.fields
        let type = f.issuetype?.name ?? ""
        let starred = stars.isStarred(issue.key)
        HStack(spacing: 8) {
            if starButton {
                Button { stars.toggle(issue) } label: {
                    Image(systemName: starred ? "star.fill" : "star").foregroundStyle(starred ? Theme.star : Theme.muted)
                }
                .buttonStyle(.plain)
                .help(starred ? "Unstar" : "Star")
                .accessibilityLabel("\(starred ? "Unstar" : "Star") \(issue.key)")
            }
            RoundedRectangle(cornerRadius: 3)
                .fill(issueTypeColors[type.lowercased()] ?? .gray)
                .frame(width: UIScale.pt(12), height: UIScale.pt(12))
                .help(type)
            Text(issue.key).font(.ui(.callout).monospaced()).foregroundStyle(Theme.muted)
            Text(f.summary).lineLimit(1)
            if starred && !starButton {
                Image(systemName: "star.fill").font(.ui(.caption2)).foregroundStyle(Theme.star).help("Starred")
            }
            Spacer(minLength: 8)
            if let parent = f.parentLabel {
                Text(parent).font(.ui(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
            if let est = board.estimate(for: issue) {
                Text(est)
                    .font(.ui(.caption).monospacedDigit())
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Theme.panel, in: Capsule())
                    .help(board.estLabel)
            }
            Text(f.status.name)
                .font(.ui(.caption))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 3))
            AvatarView(user: f.assignee, size: 20)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { IssueTabs.open(issue.key, with: openWindow) }
        .pointerStyle(.link)
        .contextMenu {
            Button("Open in New Tab") { IssueTabs.open(issue.key, with: openWindow) }
            Button("Open in New Window") { openWindow(id: "issue", value: issue.key) }
            if let jiraURL { Button("Open in Jira") { openURL(jiraURL) } }
            Button(starred ? "Unstar" : "Star") { stars.toggle(issue) }
            Button("Copy Key") { copy(issue.key) }
            Button("Copy Branch Name") { copy(issue.branchName) }
            if let jiraURL { Button("Copy Link") { copy(jiraURL.absoluteString) } }
        }
    }

    private var jiraURL: URL? {
        settings.siteURL?.appending(path: "browse/\(issue.key)")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
