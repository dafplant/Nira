import SwiftUI

/// Epics in the board's projects, to search, filter, open and star.
/// Opened as a tab of the board window (⇧⌘E); fetched fresh each time it opens.
struct EpicsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(BoardStore.self) private var board

    /// What's on screen depends on these; changing any reloads the list.
    private struct Request: Equatable {
        var boardId: Int?
        var showDone: Bool
        var refresh: Int
    }

    @State private var epics: [Issue] = []
    @State private var loadedBoardId: Int?
    @State private var isLoading = true
    @State private var error: String?
    @State private var refreshes = 0
    @State private var query = ""
    @AppStorage("epics.showDone") private var showDone = false
    /// Picked assignees (account ids, or `BoardStore.unassigned`). Empty means everyone.
    @State private var people = Set(UserDefaults.standard.stringArray(forKey: "epics.people") ?? [])
    @State private var showPeople = false

    private var epicPeople: [BoardStore.Person] {
        BoardStore.people(in: epics, meId: board.me?.accountId)
    }

    var body: some View {
        content
            .uiScaled()
            .frame(minWidth: 560, minHeight: 360)
            .navigationTitle("Epics")
            .navigationSubtitle(board.boardName)
            .searchable(text: $query, placement: .toolbar, prompt: "Filter epics")
            .toolbar {
                Toggle(isOn: $showDone) { Label("Show Done", systemImage: "checkmark.circle") }
                    .labelStyle(.titleAndIcon)
                    .help(showDone ? "Hide done epics" : "Show done epics").pointerStyle(.link)
                Button { showPeople.toggle() } label: {
                    Label(BoardStore.label(for: people, among: epicPeople),
                          systemImage: people.isEmpty ? "person.2" : "person.2.fill")
                        .labelStyle(.titleAndIcon)
                }
                .help("Filter by assignee").pointerStyle(.link)
                .popover(isPresented: $showPeople, arrowEdge: .bottom) {
                    PeoplePicker(people: epicPeople, selection: $people, meId: board.me?.accountId).uiScaled()
                }
                RefreshButton(isLoading: isLoading) { refreshes += 1 }
            }
            .standardToolbarSize()
            .task(id: Request(boardId: settings.currentBoardId, showDone: showDone, refresh: refreshes)) { await load() }
            .onChange(of: people) { UserDefaults.standard.set(Array(people), forKey: "epics.people") }
    }

    @ViewBuilder private var content: some View {
        let shown = epics.filter(matches)
        if epics.isEmpty {
            if isLoading {
                ProgressView("Loading epics…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn't load epics", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { refreshes += 1 }.pointerStyle(.link)
                }
            } else {
                ContentUnavailableView(showDone ? "No epics in this board's projects." : "No open epics in this board's projects.",
                                       systemImage: "bolt")
            }
        } else if shown.isEmpty {
            ContentUnavailableView {
                Label("No epics match these filters.", systemImage: "line.3.horizontal.decrease.circle")
            } actions: {
                Button("Clear Filters") { query = ""; people = [] }.pointerStyle(.link)
            }
        } else {
            let keyLength = epics.longestKey
            List {
                if let error {
                    Text(error).font(.ui(.caption)).foregroundStyle(.red)
                }
                ForEach(shown) { IssueListRow(issue: $0, starButton: true, keyLength: keyLength) }
            }
        }
    }

    private func matches(_ issue: Issue) -> Bool {
        let f = issue.fields
        if !people.isEmpty && !people.contains(f.assignee?.accountId ?? BoardStore.unassigned) { return false }
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        let hay = [issue.key, f.summary, f.labels.joined(separator: " "), f.parent?.key, f.parent?.fields?.summary,
                   f.assignee?.displayName].compactMap { $0 }.joined(separator: " ").lowercased()
        return terms.allSatisfy { hay.contains($0) }
    }

    private func load() async {
        guard let client = settings.client, let boardId = settings.currentBoardId else {
            epics = []
            error = "Connect to Jira in Settings first."
            isLoading = false
            return
        }
        if loadedBoardId != boardId { epics = []; loadedBoardId = boardId }
        isLoading = true
        error = nil
        do {
            let loaded = try await client.epics(boardId: boardId, includeDone: showDone)
            // Superseded by a newer request, which owns the state now.
            if Task.isCancelled { return }
            epics = loaded
            // Drop picks for people with no epics listed, so the list can't get stuck empty.
            if !loaded.isEmpty {
                people.formIntersection(loaded.map { $0.fields.assignee?.accountId ?? BoardStore.unassigned })
            }
        } catch {
            if Task.isCancelled { return }
            self.error = epics.isEmpty ? error.localizedDescription : "Refresh failed: \(error.localizedDescription)"
        }
        isLoading = false
    }
}
