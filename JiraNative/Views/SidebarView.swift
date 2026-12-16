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
                    Label(board.boardNames[id] ?? (id == settings.currentBoardId && !board.boardName.isEmpty ? board.boardName : "Board \(id)"),
                          systemImage: "rectangle.split.3x1")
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
                    Label("Backlog", systemImage: "list.bullet.rectangle").sidebarRow()
                }
                .help("Backlog (⇧⌘B)")
                Button { IssueTabs.openEpics(with: openWindow) } label: {
                    Label("Epics", systemImage: "bolt").sidebarRow()
                }
                .help("Epics (⇧⌘E)")
                Button { IssueTabs.openFilters(with: openWindow) } label: {
                    Label("Saved Filters", systemImage: "line.3.horizontal.decrease.circle").sidebarRow()
                }
                .help("Issues from a saved Jira filter or JQL (⇧⌘F)")
                Button { openWindow(id: "starred") } label: {
                    Label("Starred", systemImage: "star").sidebarRow()
                }
                .badge(stars.stars.count)
                .help("Starred issues (⇧⌘S)")
            }
            .buttonStyle(.plain)
            .selectionDisabled()
            Section("Filters", isExpanded: $showFilters) {
                Toggle("Only my issues", isOn: $board.onlyMine)
                    .toggleStyle(.checkbox)
                Button { showPeople.toggle() } label: {
                    pickerRow(board.peopleLabel, systemImage: board.people.isEmpty ? "person.2" : "person.2.fill")
                }
                .buttonStyle(.plain)
                .help("Filter by assignee")
                .accessibilityLabel("Assignees: \(board.peopleLabel)")
                .popover(isPresented: $showPeople, arrowEdge: .trailing) {
                    PeoplePicker(people: board.boardPeople, selection: $board.people, meId: board.me?.accountId)
                }
                Button { showEpics.toggle() } label: {
                    pickerRow(board.epicsLabel, systemImage: board.epics.isEmpty ? "bolt" : "bolt.fill")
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
        // Sidebar icons follow the system accent colour, not the app's.
        .tint(nil)
    }

    /// A filter's current value, styled as a pop-up menu.
    private func pickerRow(_ label: String, systemImage: String) -> some View {
        HStack {
            Label(label, systemImage: systemImage).lineLimit(1)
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
                Label(sprint.name, systemImage: "calendar").lineLimit(1)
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
