import SwiftUI

/// Menu bar icon: a checklist with my open issue count. Always alive, so it also opens
/// the issue window when a notification is clicked.
struct MenuBarLabel: View {
    @Environment(InboxStore.self) private var inbox
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "checklist")
            if !inbox.mine.isEmpty { Text("\(inbox.mine.count)") }
        }
        .onChange(of: inbox.openRequest) { _, key in
            guard let key else { return }
            inbox.openRequest = nil
            NSApp.activate()
            openWindow(id: "issue", value: key)
        }
    }
}

/// The menu bar panel: my open issues by status, then recent activity.
struct MenuBarView: View {
    @Environment(InboxStore.self) private var inbox
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if !settings.isComplete {
                        note("Connect to Jira in Settings.")
                    } else if inbox.mine.isEmpty {
                        note(inbox.lastCheck == nil ? "Loading…" : "Nothing assigned to you.")
                    }
                    ForEach(groups, id: \.status) { group in
                        sectionTitle(group.status)
                        ForEach(group.issues) { issue in
                            row(key: issue.key, title: issue.fields.summary, type: issue.fields.issuetype?.name)
                        }
                    }
                    if !inbox.activity.isEmpty {
                        HStack {
                            sectionTitle("Activity")
                            Spacer()
                            Button("Clear") { inbox.clearActivity() }
                                .buttonStyle(.link).pointerStyle(.link).font(.ui(.caption)).padding(.trailing, 10).padding(.top, 8)
                        }
                        ForEach(inbox.activity) { a in
                            row(key: a.key, title: "\(a.author): \(a.text)", type: nil, icon: icon(a),
                                detail: a.at.formatted(.relative(presentation: .named)))
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 460)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            footer
        }
        .frame(width: 360)
        .task { await inbox.refresh() }
    }

    private var header: some View {
        HStack {
            Text("My Issues").font(.ui(.headline))
            Spacer()
            if let error = inbox.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(error)
            }
            if inbox.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Button { Task { await inbox.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Refresh").pointerStyle(.link)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var footer: some View {
        HStack {
            Button("Open Board") { show { openWindow(id: "board") } }.pointerStyle(.link)
            Spacer()
            SettingsLink { Text("Settings…") }.pointerStyle(.link)
            Button("Quit") { NSApp.terminate(nil) }.pointerStyle(.link)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var groups: [(status: String, issues: [Issue])] {
        var order: [String] = []
        var by: [String: [Issue]] = [:]
        for issue in inbox.mine {
            let s = issue.fields.status.name
            if by[s] == nil { order.append(s) }
            by[s, default: []].append(issue)
        }
        // Fixed workflow order; any other status follows, in progress before to do,
        // keeping first-seen order within each.
        let fixed = ["estimation", "for development", "in progress", "in review",
                     "development done", "for release", "closed"]
        let rank: (String) -> Int = { s in
            if let i = fixed.firstIndex(of: s.lowercased()) { return i }
            switch by[s]?.first?.fields.status.statusCategory?.key {
            case "indeterminate": return fixed.count
            case "new": return fixed.count + 1
            default: return fixed.count + 2
            }
        }
        return order.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map { ($0.element, by[$0.element]!) }
    }

    private func sectionTitle(_ s: String) -> some View {
        Text(s.uppercased()).font(.ui(.caption2).weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 2)
    }

    private func note(_ s: String) -> some View {
        Text(s).foregroundStyle(.secondary).padding(12)
    }

    private func icon(_ a: Activity) -> (name: String, label: String) {
        switch a.kind ?? .mention {
        case .mention: ("at", "Mention")
        case .comment: ("text.bubble", "Comment")
        case .status: ("arrow.right", "Status change")
        }
    }

    private func row(key: String, title: String, type: String?, icon: (name: String, label: String)? = nil, detail: String? = nil) -> some View {
        MenuRow {
            show { openWindow(id: "issue", value: key) }
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let icon {
                    Image(systemName: icon.name).font(.ui(.caption)).foregroundStyle(.secondary)
                        .frame(width: UIScale.pt(14)).accessibilityLabel(icon.label)
                } else {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(type.flatMap { issueTypeColors[$0.lowercased()] } ?? .secondary.opacity(0.5))
                        .frame(width: 6, height: 6)
                }
                Text(key).font(.ui(.caption).monospaced()).foregroundStyle(.secondary)
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if let detail { Text(detail).font(.ui(.caption)).foregroundStyle(.tertiary).fixedSize() }
            }
        }
    }

    private func show(_ open: () -> Void) {
        NSApp.activate()
        open()
    }
}

/// A full-width clickable row with a hover highlight, like a menu item.
private struct MenuRow<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(hover ? Theme.accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .onHover { hover = $0 }
        .pointerStyle(.link)
    }
}
