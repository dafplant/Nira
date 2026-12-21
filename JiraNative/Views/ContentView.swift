import SwiftUI

struct ContentView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(BoardStore.self) private var board
    @State private var lastTyped = ""
    /// The user's own choice, kept between launches. `columns` can differ while the window is narrow.
    @AppStorage("sidebar.visible") private var wantsSidebar = true
    @State private var columns: NavigationSplitViewVisibility =
        UserDefaults.standard.object(forKey: "sidebar.visible") as? Bool ?? true ? .all : .detailOnly
    /// Below this window width the sidebar hides itself, and returns when the window grows.
    private nonisolated static let narrowWidth: CGFloat = 900

    var body: some View {
        Group {
            if settings.isComplete {
                NavigationSplitView(columnVisibility: Binding(get: { columns }, set: userSetColumns)) {
                    SidebarView()
                        .uiScaled()
                        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 360)
                        .toolbar(removing: .sidebarToggle)
                        .toolbar {
                            if columns != .detailOnly {
                                // Pushes the button to the sidebar's trailing edge.
                                if #available(macOS 26, *) {
                                    ToolbarSpacer(.flexible)
                                } else {
                                    ToolbarItem { Spacer() }
                                }
                                ToolbarItem { sidebarButton }
                            }
                        }
                } detail: {
                    BoardView()
                        .uiScaled()
                        .navigationTitle(title)
                        .navigationSubtitle(subtitle)
                        // The sidebar's own toolbar hides with it, so the button moves here.
                        .toolbar {
                            if columns == .detailOnly { ToolbarItem(placement: .navigation) { sidebarButton } }
                        }
                }
                // The toolbar buttons take their size from here: fixed at how they look at 120%.
                // Both columns re-apply the app's text size above.
                .font(.system(size: (13 * 1.2).rounded()))
                .controlSize(.large)
                .onGeometryChange(for: Bool.self) { $0.size.width < Self.narrowWidth } action: { narrow in
                    withAnimation { columns = wantsSidebar && !narrow ? .all : .detailOnly }
                }
                // Reload whenever the connection settings change.
                .task(id: "\(settings.email)|\(settings.baseURL)|\(settings.boardId)|\(settings.currentBoardId ?? 0)|\(settings.token.hashValue)") {
                    // Settings edits arrive per keystroke: wait for typing to pause before reloading.
                    // Picking a board in the sidebar reloads straight away.
                    let typed = "\(settings.email)|\(settings.baseURL)|\(settings.boardId)|\(settings.token.hashValue)"
                    defer { lastTyped = typed }
                    if !board.columns.isEmpty && typed != lastTyped {
                        try? await Task.sleep(for: .milliseconds(800))
                        if Task.isCancelled { return }
                    }
                    board.configure(settings)
                    await board.load()
                }
                .task { await board.autoRefresh() }
            } else {
                ContentUnavailableView {
                    Label("Connect to Jira", systemImage: "key")
                } description: {
                    Text("Still needed in Settings: \(settings.missing.formatted(.list(type: .and))).")
                } actions: {
                    SettingsLink { Text("Open Settings…") }
                }
            }
        }
        .navigationTitle(title)
    }

    private var title: String { board.boardName.isEmpty ? "Nira" : board.boardName }

    /// The sprint, plus any assignee or epic filter so it's still visible with the sidebar hidden.
    private var subtitle: String {
        [board.currentSprintName,
         board.onlyMine ? "Only my issues" : nil,
         board.people.isEmpty ? nil : board.peopleLabel,
         board.epics.isEmpty ? nil : board.epicsLabel]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// Replaces the system's sidebar button, whose icon can't be changed.
    private var sidebarButton: some View {
        Button {
            withAnimation { userSetColumns(columns == .detailOnly ? .all : .detailOnly) }
        } label: {
            SidebarIcon(glyph: .sidebar, size: 16)
                .frame(width: 28)
                .contentShape(.rect)
        }
        .help("Toggle Sidebar (⌘S)")
        .pointerStyle(.link)
        .accessibilityLabel("Toggle Sidebar")
    }

    /// The sidebar button, View menu or a divider drag changed the sidebar.
    private func userSetColumns(_ new: NavigationSplitViewVisibility) {
        guard new != columns else { return }
        columns = new
        wantsSidebar = new != .detailOnly
    }
}
