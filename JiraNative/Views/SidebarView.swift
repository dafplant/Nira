import SwiftUI

/// The board window's sidebar: boards, sprints, links to the issue lists, and filters.
struct SidebarView: View {
    @Environment(BoardStore.self) private var board
    @Environment(AppSettings.self) private var settings
    @Environment(StarStore.self) private var stars
    @Environment(\.openWindow) private var openWindow
    @AppStorage("sidebar.boards") private var showBoards = true
    @AppStorage("sidebar.sprints") private var showSprints = true
    @AppStorage("sidebar.issues") private var showIssues = true
    @AppStorage("sidebar.filters") private var showFilters = true
    @State private var showPeople = false
    @State private var showEpics = false

    var body: some View {
        @Bindable var board = board
        List(selection: Binding(
            get: { settings.currentBoardId },
            // Clicking empty space clears the selection; a board is always shown, so ignore that.
            set: { if let id = $0, id != settings.currentBoardId { settings.activeBoardId = id } }
        )) {
            Section("Boards", isExpanded: $showBoards) {
                ForEach(settings.boardIds, id: \.self) { id in
                    label(board.boardNames[id] ?? (id == settings.currentBoardId && !board.boardName.isEmpty ? board.boardName : "Board \(id)"),
                          .board)
                        .lineLimit(1)
                        .tag(id)
                }
            }
            if let sprints = board.sprints, sprints.count > 1 {
                Section("Sprints", isExpanded: $showSprints) {
                    ForEach(sprints) { sprintRow($0) }
                }
            }
            Section("Issues", isExpanded: $showIssues) {
                Button { IssueTabs.openBacklog(with: openWindow) } label: {
                    label("Backlog", .backlog).sidebarRow()
                }
                .help("Backlog (⇧⌘B)")
                Button { IssueTabs.openEpics(with: openWindow) } label: {
                    label("Epics", .bolt).sidebarRow()
                }
                .help("Epics (⇧⌘E)")
                Button { IssueTabs.openFilters(with: openWindow) } label: {
                    label("Saved Filters", .funnel).sidebarRow()
                }
                .help("Issues from a saved Jira filter or JQL (⇧⌘F)")
                Button { openWindow(id: "starred") } label: {
                    label("Starred", .star).sidebarRow()
                }
                .badge(stars.stars.count)
                .help("Starred issues (⇧⌘S)")
            }
            .buttonStyle(.plain)
            .selectionDisabled()
            Section("Filters", isExpanded: $showFilters) {
                Toggle(isOn: $board.onlyMine) { label("Only my issues", .person) }
                    .toggleStyle(SidebarSwitchStyle())
                Button { showPeople.toggle() } label: {
                    pickerRow(board.peopleLabel, .people)
                }
                .buttonStyle(.plain)
                .help("Filter by assignee")
                .accessibilityLabel("Assignees: \(board.peopleLabel)")
                .popover(isPresented: $showPeople, arrowEdge: .trailing) {
                    PeoplePicker(people: board.boardPeople, selection: $board.people, meId: board.me?.accountId)
                }
                Button { showEpics.toggle() } label: {
                    pickerRow(board.epicsLabel, .bolt)
                }
                .buttonStyle(.plain)
                .help("Filter by epic")
                .accessibilityLabel("Epics: \(board.epicsLabel)")
                .popover(isPresented: $showEpics, arrowEdge: .trailing) {
                    EpicPicker(epics: board.boardEpics, selection: $board.epics)
                }
            }
            .selectionDisabled()
        }
        .listStyle(.sidebar)
        .labelStyle(SidebarLabelStyle())
        .environment(\.defaultMinListRowHeight, UIScale.pt(30))
        // The selection follows the system accent colour, not the app's.
        .tint(nil)
    }

    private func label(_ title: String, _ glyph: SidebarIcon.Glyph) -> some View {
        Label { Text(title) } icon: { SidebarIcon(glyph: glyph) }
    }

    /// A filter's current value, styled as a pop-up menu.
    private func pickerRow(_ title: String, _ glyph: SidebarIcon.Glyph) -> some View {
        HStack {
            label(title, glyph).lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.ui(.caption)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .sidebarRow()
    }

    private func sprintRow(_ sprint: Sprint) -> some View {
        let isCurrent = sprint.id == board.sprintId
        return Button {
            guard !isCurrent else { return }
            board.sprintId = sprint.id
            Task { await board.refreshIssues() }
        } label: {
            HStack {
                label(sprint.name, .sprint).lineLimit(1)
                Spacer(minLength: 4)
                if isCurrent { Image(systemName: "checkmark").foregroundStyle(.secondary) }
            }
            .sidebarRow()
        }
        .buttonStyle(.plain)
        .selectionDisabled()
        .help(sprint.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private extension View {
    /// Makes the whole width of a button row clickable.
    func sidebarRow() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}
