import SwiftUI

/// The board's backlog: future sprints, then the unplanned backlog, as a list.
/// Opened as a tab of the board window (⇧⌘B); fetched fresh each time it opens.
struct BacklogView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(BoardStore.self) private var board

    private struct Bucket: Identifiable {
        var id: String
        var title: String
        var issues: [Issue]
    }

    @State private var groups: [Bucket] = [] {
        didSet { epicIndex = EpicIndex(groups.flatMap(\.issues)) }
    }
    @State private var epicIndex = EpicIndex()
    @State private var isLoading = false
    @State private var error: String?
    @State private var query = ""
    @State private var collapsed: Set<String> = []
    /// Picked assignees (account ids, or `BoardStore.unassigned`). Empty means everyone.
    @State private var people = Set(UserDefaults.standard.stringArray(forKey: "backlog.people") ?? [])
    @State private var showPeople = false
    /// Picked epics (keys, or `EpicRef.none`). Empty means every epic.
    @State private var epics = Set(UserDefaults.standard.stringArray(forKey: "backlog.epics") ?? [])
    @State private var showEpics = false

    private var backlogPeople: [BoardStore.Person] {
        BoardStore.people(in: groups.flatMap(\.issues), meId: board.me?.accountId)
    }

    private var backlogEpics: [BoardStore.EpicOption] {
        BoardStore.epics(in: groups.flatMap(\.issues), index: epicIndex)
    }

    var body: some View {
        content
            .uiScaled()
            .frame(minWidth: 560, minHeight: 360)
            .navigationTitle("Backlog")
            .navigationSubtitle(board.boardName)
            .searchable(text: $query, placement: .toolbar, prompt: "Filter backlog")
            .toolbar {
                Button { showPeople.toggle() } label: {
                    Label(BoardStore.label(for: people, among: backlogPeople),
                          systemImage: people.isEmpty ? "person.2" : "person.2.fill")
                        .labelStyle(.titleAndIcon)
                }
                .help("Filter by assignee").pointerStyle(.link)
                .popover(isPresented: $showPeople, arrowEdge: .bottom) {
                    PeoplePicker(people: backlogPeople, selection: $people, meId: board.me?.accountId).uiScaled()
                }
                Button { showEpics.toggle() } label: {
                    Label(BoardStore.label(for: epics, among: backlogEpics),
                          systemImage: epics.isEmpty ? "bolt" : "bolt.fill")
                        .labelStyle(.titleAndIcon)
                }
                .help("Filter by epic").pointerStyle(.link)
                .popover(isPresented: $showEpics, arrowEdge: .bottom) {
                    EpicPicker(epics: backlogEpics, selection: $epics).uiScaled()
                }
                RefreshButton(isLoading: isLoading) { Task { await load() } }
            }
            .standardToolbarSize()
            .task(id: settings.currentBoardId) { groups = []; await load() }
            .onChange(of: people) { UserDefaults.standard.set(Array(people), forKey: "backlog.people") }
            .onChange(of: epics) { UserDefaults.standard.set(Array(epics), forKey: "backlog.epics") }
    }

    @ViewBuilder private var content: some View {
        if groups.isEmpty {
            if isLoading {
                ProgressView("Loading backlog…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn't load backlog", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await load() } }.pointerStyle(.link)
                }
            } else {
                ContentUnavailableView("The backlog is empty.", systemImage: "tray")
            }
        } else {
            let keyLength = groups.flatMap(\.issues).longestKey
            List {
                if let error {
                    Text(error).font(.ui(.caption)).foregroundStyle(.red)
                }
                ForEach(groups) { group in
                    let shown = group.issues.filter(matches)
                    Section(isExpanded: expanded(group.id)) {
                        ForEach(shown) { IssueListRow(issue: $0, keyLength: keyLength) }
                    } header: {
                        Text("\(group.title) (\(shown.count == group.issues.count ? "\(shown.count)" : "\(shown.count) of \(group.issues.count)"))")
                    }
                }
            }
        }
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding { !collapsed.contains(id) } set: { open in
            if open { collapsed.remove(id) } else { collapsed.insert(id) }
        }
    }

    private func matches(_ issue: Issue) -> Bool {
        if !people.isEmpty && !people.contains(issue.fields.assignee?.accountId ?? BoardStore.unassigned) { return false }
        if !epics.isEmpty && !epics.contains(epicIndex.filterId(issue)) { return false }
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        let f = issue.fields
        let hay = "\(issue.key) \(f.summary) \(f.labels.joined(separator: " ")) \(epicIndex.searchText(issue)) \(f.assignee?.displayName ?? "")".lowercased()
        return terms.allSatisfy { hay.contains($0) }
    }

    // MARK: Loading

    /// Future sprints (in Jira's order), then the backlog proper. Jira's backlog endpoint
    /// leaves out issues already planned into a sprint, so nothing shows twice.
    private func load() async {
        guard let client = settings.client,
              let boardId = settings.currentBoardId else { return }
        isLoading = true
        defer { isLoading = false }
        let fields = ["summary", "status", "assignee", "issuetype", "priority", "parent", "labels", board.estField]
            .compactMap { $0 }.joined(separator: ",")
        do {
            async let backlog = client.pageAll("rest/agile/1.0/board/\(boardId)/backlog?fields=\(fields)", as: Issue.self)
            let future: [Sprint]
            do {
                future = try await client.pageAll("rest/agile/1.0/board/\(boardId)/sprint?state=future", as: Sprint.self)
            } catch let e as JiraError where e.status == 400 {
                future = [] // Kanban: no sprints
            }
            var loaded = try await withThrowingTaskGroup(of: (Int, Bucket).self) { group in
                for (i, sprint) in future.enumerated() {
                    group.addTask {
                        let issues = try await client.pageAll(
                            "rest/agile/1.0/board/\(boardId)/sprint/\(sprint.id)/issue?fields=\(fields)", as: Issue.self)
                        return (i, Bucket(id: "sprint-\(sprint.id)", title: sprint.name, issues: issues))
                    }
                }
                var out: [(Int, Bucket)] = []
                for try await item in group { out.append(item) }
                return out.sorted { $0.0 < $1.0 }.map(\.1)
            }
            loaded.append(Bucket(id: "backlog", title: "Backlog", issues: try await backlog))
            groups = loaded
            error = nil
            // Drop picks for people and epics with nothing in the backlog, so it can't get stuck filtered
            // with no checkbox left to untick.
            let present = Set(loaded.flatMap(\.issues).map { $0.fields.assignee?.accountId ?? BoardStore.unassigned })
            if !present.isEmpty { people.formIntersection(present) }
            let presentEpics = Set(loaded.flatMap(\.issues).map(EpicIndex(loaded.flatMap(\.issues)).filterId))
            if !presentEpics.isEmpty { epics.formIntersection(presentEpics) }
        } catch let e as JiraError where e.status == 400 && groups.isEmpty {
            error = "This board has no backlog. (\(e.message))"
        } catch {
            self.error = groups.isEmpty ? error.localizedDescription : "Refresh failed: \(error.localizedDescription)"
        }
    }
}
