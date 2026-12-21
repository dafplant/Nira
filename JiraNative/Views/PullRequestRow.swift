import SwiftUI

/// One linked pull request. Opens in the browser.
struct PullRequestRow: View {
    let pr: PullRequest

    @Environment(\.openURL) private var openURL
    @State private var hovering = false

    private var color: Color {
        switch pr.state {
        case .open: .green
        case .merged: .purple
        case .declined: .red
        case .draft, .unknown: .gray
        }
    }

    private var detail: String {
        [pr.repository, pr.author].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(pr.state.label.uppercased())
                .font(.ui(.caption).weight(.semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .foregroundStyle(color)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                .fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Button { openURL(pr.url) } label: {
                    HStack(spacing: 6) {
                        Text(pr.number).fontWeight(.medium).fixedSize()
                        Text(pr.title).lineLimit(1).truncationMode(.tail)
                    }
                    .underline(hovering)
                    .foregroundStyle(Theme.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help("Open \(pr.url.absoluteString)")
                .pointerStyle(.link)
                if !detail.isEmpty {
                    Text(detail).font(.ui(.caption)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        }
        .contextMenu {
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
        }
    }
}
