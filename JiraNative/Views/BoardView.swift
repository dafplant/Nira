import SwiftUI

struct BoardView: View {
    @Environment(BoardStore.self) private var board
    @Environment(DetailStore.self) private var details
    @State private var prompter = TransitionPrompter()
    @AppStorage("board.condenseEmpty") private var condenseEmpty = false

    var body: some View {
        @Bindable var board = board
        content
            .environment(prompter)
            .uiScaled()
            .searchable(text: $board.query, placement: .toolbar, prompt: "Filter issues")
            .toolbar {
                ToolbarItem {
                    RefreshButton(isLoading: board.isLoading, lastLoad: board.lastLoad) {
                        Task { await board.refreshIssues() }
                    }
                }
            }
            .standardToolbarSize()
            .overlay {
                if let key = board.selectedKey {
                    IssueModal(key: key, onOpen: { board.selectedKey = $0 }, onClose: { board.selectedKey = nil })
                }
            }
            .animation(.snappy(duration: 0.2), value: board.selectedKey == nil)
            .transitionSheet(prompter)
            .overlay(alignment: .bottom) {
                if let error = board.error {
                    ErrorBanner(message: error) { board.error = nil }
                }
            }
    }

    @ViewBuilder private var content: some View {
        if board.columns.isEmpty {
            if board.isLoading {
                ProgressView("Loading board…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Couldn't load board", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(board.error ?? "")
                } actions: {
                    Button("Try Again") { Task { await board.load() } }.pointerStyle(.link)
                }
            }
        } else if board.sprints?.isEmpty == true {
            ContentUnavailableView("No active sprint on this board.", systemImage: "calendar.badge.exclamationmark")
        } else {
            columnsView
        }
    }

    private var columnsView: some View {
        let groups = board.issuesByColumn
        // Optional: empty columns shrink to make room, unless there's nothing to make room for.
        let condense = condenseEmpty && !groups.allSatisfy(\.isEmpty)
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(board.columns.enumerated()), id: \.offset) { i, column in
                    ColumnView(name: column.name, issues: groups[i], stage: Theme.stage(i),
                               isCollapsed: condense && groups[i].isEmpty) { key in
                        Task {
                            await board.move(key, toColumn: i, prompt: prompter.ask)
                            details.invalidate(key)
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxHeight: .infinity, alignment: .top)
            .animation(.snappy(duration: 0.2), value: groups.map { condense && $0.isEmpty })
        }
        .background(Theme.background)
        .overlay {
            if !board.isLoading && groups.allSatisfy(\.isEmpty) {
                if board.hasFilters && !board.issues.isEmpty {
                    ContentUnavailableView {
                        Label("No issues match these filters.", systemImage: "line.3.horizontal.decrease.circle")
                    } actions: {
                        Button("Clear Filters") { board.clearFilters() }.pointerStyle(.link)
                    }
                } else {
                    ContentUnavailableView(board.sprintId != nil ? "No issues in this sprint." : "No issues in this board view.",
                                           systemImage: "tray")
                }
            }
        }
    }
}

struct ColumnView: View {
    let name: String
    let issues: [Issue]
    /// The column's accent: top edge and heading.
    let stage: Color
    /// Shown as a slim strip with its heading on its side. Still takes drops.
    let isCollapsed: Bool
    /// A card (by key) was dropped here.
    let onDrop: (String) -> Void
    @State private var isTargeted = false
    private static let collapsedWidth: CGFloat = 40

    var body: some View {
        Group {
            if isCollapsed {
                // Turned about its top-left corner, then moved back over the strip.
                heading
                    .fixedSize()
                    .padding(.leading, 12)
                    .frame(height: Self.collapsedWidth)
                    .rotationEffect(.degrees(90), anchor: .topLeading)
                    .offset(x: Self.collapsedWidth)
                    .frame(width: Self.collapsedWidth, alignment: .leading)
                    .help(name)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    heading
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.top, 10)
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 6) {
                            ForEach(issues) { CardView(issue: $0) }
                        }
                        .padding(.horizontal, 6).padding(.bottom, 6)
                    }
                    .scrollIndicators(.automatic)
                }
            }
        }
        .frame(width: isCollapsed ? Self.collapsedWidth : 280)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
        .overlay(alignment: .top) { stage.frame(height: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(isTargeted ? Theme.accent : .clear, lineWidth: 2)
        }
        .dropDestination(for: String.self) { keys, _ in
            guard let key = keys.first, !issues.contains(where: { $0.key == key }) else { return false }
            onDrop(key)
            return true
        } isTargeted: { isTargeted = $0 }
        .animation(.snappy(duration: 0.2), value: issues.map(\.key))
    }

    private var heading: some View {
        HStack(spacing: 4) {
            Text(name.uppercased())
                .font(.system(size: UIScale.pt(12), weight: .bold))
                .tracking(0.5)
                .lineLimit(1)
            Text("\(issues.count)")
                .font(.system(size: UIScale.pt(12)).monospacedDigit())
        }
        .foregroundStyle(isTargeted ? Theme.accent : stage)
        .accessibilityElement(children: .combine)
    }
}

/// The selected issue as a centred card over a dimmed board. Click outside or Esc closes it.
private struct IssueModal: View {
    let key: String
    let onOpen: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.4)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClose)
                IssueDetailView(key: key, onOpen: onOpen, onClose: onClose)
                    .frame(width: min(IssueDetailView.maxWidth, geo.size.width - 32), height: max(0, geo.size.height - 32))
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
                    .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .transition(.opacity)
    }
}

private struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Text(message).lineLimit(2)
            Button("Dismiss", action: dismiss).buttonStyle(.borderless).pointerStyle(.link)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding()
    }
}
