import SwiftUI

/// Issues matching a saved Jira filter or any JQL, like Jira's issues?filter=…&jql=… page.
/// Opened as a tab of the board window (⇧⌘F). Pasting a Jira filter link into the JQL field opens it.
struct FiltersView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(BoardStore.self) private var board
    @Environment(\.openURL) private var openURL

    /// What's on screen depends on these; changing any reloads the list.
    private struct Request: Equatable {
        var jql: String
        var refresh: Int
    }

    @AppStorage("filters.id") private var filterId = ""
    @AppStorage("filters.jql") private var jql = ""
    @State private var draft = ""
    @State private var favourites: [JiraFilter] = []
    /// Name of the picked filter when it isn't a starred one (opened from a link).
    @State private var otherName: String?
    @State private var issues: [Issue] = []
    @State private var loadedJQL: String?
    @State private var isLoading = false
    @State private var error: String?
    @State private var refreshes = 0

    private var filterName: String? {
        guard !filterId.isEmpty else { return nil }
        return favourites.first { $0.id == filterId }?.name ?? otherName ?? "Filter \(filterId)"
    }

    var body: some View {
        VStack(spacing: 0) {
            jqlBar
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .uiScaled()
        .frame(minWidth: 560, minHeight: 360)
        .navigationTitle("Filters")
        .navigationSubtitle(filterName ?? (jql.isEmpty ? "" : "Custom JQL"))
        .toolbar {
            filterMenu
            Button { if let url = jiraURL { openURL(url) } } label: {
                Label("Open in Jira", systemImage: "arrow.up.right.square")
            }
            .disabled(jiraURL == nil)
            .help("Open in Jira").pointerStyle(.link)
            RefreshButton(isLoading: isLoading) { refreshes += 1 }
        }
        .standardToolbarSize()
        .onAppear { draft = jql }
        .task { await loadFavourites() }
        .task(id: Request(jql: jql, refresh: refreshes)) { await load() }
    }

    private var filterMenu: some View {
        Menu {
            if favourites.isEmpty {
                Text("No starred filters")
            }
            ForEach(favourites) { f in
                Button { pick(f) } label: {
                    if f.id == filterId { Label(f.name, systemImage: "checkmark") } else { Text(f.name) }
                }
            }
        } label: {
            Label(filterName ?? "Starred Filters", systemImage: filterId.isEmpty
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .labelStyle(.titleAndIcon)
        }
        .help("Your starred Jira filters").pointerStyle(.link)
    }

    private var jqlBar: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("JQL").font(.ui(.caption).weight(.semibold)).foregroundStyle(.secondary)
            TextField("Pick a filter, or enter JQL, a filter ID or a Jira filter link", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.ui(.callout).monospaced())
                .lineLimit(1...4)
                .onSubmit(apply)
            if draft != jql {
                Button("Search", action: apply)
                    .keyboardShortcut(.defaultAction)
                    .pointerStyle(.link)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    @ViewBuilder private var content: some View {
        if jql.isEmpty {
            ContentUnavailableView("Pick a starred filter, or enter JQL.", systemImage: "line.3.horizontal.decrease.circle")
        } else if issues.isEmpty {
            if isLoading {
                ProgressView("Loading issues…")
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn't load issues", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { refreshes += 1 }.pointerStyle(.link)
                }
            } else {
                ContentUnavailableView("No issues match.", systemImage: "line.3.horizontal.decrease.circle")
            }
        } else {
            let keyLength = issues.longestKey
            List {
                if let error {
                    Text(error).font(.ui(.caption)).foregroundStyle(.red)
                }
                ForEach(issues) { IssueListRow(issue: $0, starButton: true, keyLength: keyLength) }
            }
        }
    }

    /// Jira's own page for what's shown, keeping both the filter and any edited JQL.
    private var jiraURL: URL? {
        guard let site = settings.siteURL, !jql.isEmpty || !filterId.isEmpty else { return nil }
        var c = URLComponents()
        c.queryItems = (filterId.isEmpty ? [] : [.init(name: "filter", value: filterId)])
            + (jql.isEmpty ? [] : [.init(name: "jql", value: jql)])
        let query = (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        return URL(string: "issues?\(query)", relativeTo: site)?.absoluteURL
    }

    private func pick(_ f: JiraFilter) {
        filterId = f.id
        otherName = nil
        jql = f.jql ?? "filter = \(f.id)"
        draft = jql
    }

    /// Runs the typed JQL, or opens a filter by id or pasted Jira link.
    private func apply() {
        if let link = FilterLink(draft) {
            filterId = link.filterId ?? ""
            otherName = nil
            jql = link.jql ?? link.filterId.map { "filter = \($0)" } ?? ""
            draft = jql
            if let id = link.filterId { Task { await loadName(id) } }
            return
        }
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Keep the picked filter only while the JQL still refers to a filter.
        if typed.range(of: "filter", options: .caseInsensitive) == nil { filterId = "" }
        jql = typed
        draft = typed
    }

    private func loadFavourites() async {
        guard let client = settings.client else { return }
        if let loaded = try? await client.favouriteFilters() {
            favourites = loaded.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        if !filterId.isEmpty, !favourites.contains(where: { $0.id == filterId }) { await loadName(filterId) }
    }

    private func loadName(_ id: String) async {
        guard !favourites.contains(where: { $0.id == id }), let client = settings.client,
              let f = try? await client.filter(id: id), id == filterId else { return }
        otherName = f.name
    }

    private func load() async {
        guard !jql.isEmpty else { issues = []; error = nil; return }
        guard let client = settings.client else {
            error = "Connect to Jira in Settings first."
            return
        }
        if loadedJQL != jql { issues = []; loadedJQL = jql }
        isLoading = true
        error = nil
        // Jira answers an unknown or private filter id with no issues rather than an error, so check it.
        if let m = jql.wholeMatch(of: /(?i)filter\s*=\s*(\d+)/) {
            let id = String(m.1)
            do {
                let f = try await client.filter(id: id)
                if Task.isCancelled { return }
                if id == filterId, !favourites.contains(where: { $0.id == id }) { otherName = f.name }
            } catch {
                if Task.isCancelled { return }
                issues = []
                self.error = "Jira has no filter \(id) that you can see. It may be private to its owner, or deleted."
                isLoading = false
                return
            }
        }
        let fields = ["summary", "status", "assignee", "issuetype", "priority", "parent", "labels", board.estField]
            .compactMap { $0 }.joined(separator: ",")
        do {
            let loaded = try await client.searchAll(jql, fields: fields)
            // Superseded by a newer request, which owns the state now.
            if Task.isCancelled { return }
            issues = loaded
        } catch {
            if Task.isCancelled { return }
            self.error = issues.isEmpty ? error.localizedDescription : "Refresh failed: \(error.localizedDescription)"
        }
        isLoading = false
    }
}
