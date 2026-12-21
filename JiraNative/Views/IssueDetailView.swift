import SwiftUI

/// Read-only issue detail: fields, description, rich-text fields, attachments and comments.
/// Shown in the board's issue modal and in standalone issue windows.
struct IssueDetailView: View {
    let key: String
    /// Navigates to another issue (the parent, a linked issue, or back) in the same place.
    var onOpen: (String) -> Void
    /// Shown as a close button when set (the board modal).
    var onClose: (() -> Void)?

    @Environment(DetailStore.self) private var details
    @Environment(BoardStore.self) private var board
    @Environment(StarStore.self) private var stars
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow

    private enum Phase {
        case loading
        case loaded(IssueDetail, [JiraField])
        case failed(String)
    }
    @State private var phase: Phase = .loading

    // Editing
    @State private var prompter = TransitionPrompter()
    @State private var transitions: [Transition] = []
    @State private var working = false
    @State private var showAssign = false
    @State private var showComponents = false
    @State private var showLogWork = false
    @State private var showRemaining = false
    @State private var actionError: String?
    @State private var inlineComposer: InlineComposer?
    @State private var deleting: Comment?
    @State private var linkCopied = false
    @State private var branchCopied = false
    @State private var showHistory = false
    @State private var showSprints = false
    @State private var showLinks = false

    // Pull requests load after the issue, so they never hold it up.
    @State private var pullRequests: PullRequestResult?
    /// Counts loads of the issue: each one also reloads its pull requests.
    @State private var loads = 0

    /// The view's width, in steps of 20 so a window resize doesn't redraw at every point.
    @State private var width: CGFloat = 0
    static let maxWidth: CGFloat = 1080
    /// Room for the fields beside the description. Bigger text needs more.
    private var isWide: Bool { width >= UIScale.pt(760) }

    // Back navigation
    /// Issues to go back to, most recent last.
    @State private var history: [String] = []
    /// The key this view just asked for, to tell its own navigation from a change made outside it.
    @State private var requested: String?

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView("Loading \(key)…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't load \(key)", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    if let previous = history.last {
                        Button("Back to \(previous)", action: goBack).pointerStyle(.link)
                    }
                    Button("Try Again") { Task { await load(fresh: true) } }.pointerStyle(.link)
                }
            case .loaded(let detail, let rich):
                content(detail, rich)
            }
        }
        .foregroundStyle(Theme.text)
        .background(Theme.card)
        .onGeometryChange(for: CGFloat.self) { ($0.size.width / 20).rounded(.down) * 20 } action: { width = $0 }
        .task(id: key) { await load(fresh: false) }
        .onChange(of: key) { _, now in
            if now != requested { history = [] }
            requested = nil
            showSprints = false
            showLinks = false
            pullRequests = nil
        }
        .task(id: "\(key)|\(loads)") { await loadPullRequests() }
        .task(id: "\(key)|\(loadedIssue?.fields.status.id ?? "")") { await loadTransitions() }
        // A change made elsewhere (a drag on the board) shows here too.
        .onChange(of: boardCopy.map(Self.signature)) { _, now in
            if let now, let loaded = loadedIssue, Self.signature(loaded) != now { Task { await load(fresh: true) } }
        }
        .transitionSheet(prompter)
        .confirmationDialog("Delete comment?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { c in
            Button("Delete", role: .destructive) { Task { await deleteComment(c) } }
        } message: { _ in
            Text("This permanently deletes your comment from Jira. It can't be undone.")
        }
        .alert("Couldn't save", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK") {}
        } message: {
            Text(actionError ?? "")
        }
    }

    /// Follows a link to another issue, remembering this one for Back.
    private func follow(_ other: String) {
        guard other != key else { return }
        history.append(key)
        requested = other
        onOpen(other)
    }

    private func goBack() {
        guard let previous = history.popLast() else { return }
        requested = previous
        onOpen(previous)
    }

    private var loadedIssue: Issue? {
        if case .loaded(let d, _) = phase { d.issue } else { nil }
    }

    private var boardCopy: Issue? { board.issues.first { $0.key == key } }

    private static func signature(_ issue: Issue) -> String {
        "\(issue.fields.status.id)|\(issue.fields.assignee?.accountId ?? "")"
    }

    private func loadTransitions() async {
        guard loadedIssue != nil else { return }
        transitions = (try? await board.transitions(for: key)) ?? []
    }

    /// A failure hides the section (or keeps what's shown): not every site or account has
    /// access to development information.
    private func loadPullRequests() async {
        guard let issue = loadedIssue, issue.key == key,
              let result = try? await details.pullRequests(issueId: issue.id), !Task.isCancelled else { return }
        pullRequests = result
    }

    /// Patches the shown copy right away, then reloads it from Jira.
    private func applied(_ change: (inout IssueFields) -> Void) async {
        if case .loaded(var d, let rich) = phase {
            change(&d.issue.fields)
            phase = .loaded(d, rich)
        }
        details.invalidate(key)
        await load(fresh: true)
    }

    private func run(_ action: () async throws -> Void) async {
        working = true
        defer { working = false }
        do { try await action() } catch { actionError = error.localizedDescription }
    }

    private func transition(_ issue: Issue, _ t: Transition) async {
        await run {
            if let status = try await board.transition(issue, to: .transition(id: t.id), prompt: prompter.ask) {
                await applied { $0.status = status }
            }
        }
    }

    private func commentsChanged() async {
        inlineComposer = nil
        details.invalidate(key)
        await load(fresh: true)
    }

    private func deleteComment(_ c: Comment) async {
        await run {
            try await board.deleteComment(key, id: c.id)
            await commentsChanged()
        }
    }

    private func assign(_ user: JiraUser?) async {
        showAssign = false
        await run {
            try await board.assign(key, to: user)
            await applied { $0.assignee = user }
        }
    }

    private func setComponents(_ names: [IssueFields.Named]) async {
        await run {
            try await board.setComponents(key, names)
            if case .loaded(var d, let rich) = phase {
                d.components = names
                phase = .loaded(d, rich)
            }
            details.invalidate(key)
        }
    }

    private func load(fresh: Bool) async {
        if case .loaded(let d, _) = phase, d.issue.key == key, fresh {
            // Refresh in place: keep showing the current copy while the new one loads.
        } else {
            phase = .loading
        }
        do {
            let detail = try await details.fetch(key, estField: board.estField, fresh: fresh)
            let rich = await details.richTextFields()
            phase = .loaded(detail, rich)
            loads += 1
        } catch {
            if Task.isCancelled { return }
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: Layout

    private func content(_ d: IssueDetail, _ rich: [JiraField]) -> some View {
        let f = d.issue.fields
        let columnWidth: CGFloat = isWide ? Self.maxWidth : 900
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(f.summary)
                    .font(.ui(.title2).weight(.semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                // One layout for both widths, so resizing keeps a half-written comment.
                let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
                layout {
                    if !isWide { fields(d) }
                    mainColumn(d, rich).frame(maxWidth: .infinity, alignment: .leading)
                    if isWide { fields(d) }
                }
            }
            .padding([.horizontal, .bottom], 20)
            .padding(.top, 8)
            // A readable column, centred when the window is wider (issue tabs).
            .frame(maxWidth: columnWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        // Header stays pinned above the scrolling content.
        .safeAreaInset(edge: .top, spacing: 0) {
            header(d)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 10)
                .frame(maxWidth: columnWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .background(Theme.card)
        }
    }

    /// Everything but the fields: pull requests, description, attachments and activity.
    private func mainColumn(_ d: IssueDetail, _ rich: [JiraField]) -> some View {
        let f = d.issue.fields
        let comments = d.comments.sorted { $0.created > $1.created } // newest first
        let richShown = rich.filter { !(f.extra[$0.id]?.content.isEmpty ?? true) }
        return VStack(alignment: .leading, spacing: 26) {
            pullRequestSection

            section("Description") {
                if let description = f.extra["description"], description != .null {
                    ADFView(doc: description, attachments: d.attachments)
                } else {
                    Text("No description").foregroundStyle(Theme.muted)
                }
            }
            ForEach(richShown, id: \.id) { field in
                section(field.name) { ADFView(doc: f.extra[field.id]!, attachments: d.attachments) }
            }
            if !d.attachments.isEmpty {
                section("Attachments (\(d.attachments.count))") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(d.attachments) { AttachmentRow(attachment: $0) }
                    }
                }
            }
            section("Activity") {
                Picker("Activity", selection: $showHistory) {
                    Text("Comments (\(comments.count))").tag(false)
                    Text("History").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                // Hidden rather than removed, so switching keeps a half-written comment.
                VStack(alignment: .leading, spacing: 8) {
                    CommentComposer(key: key, mode: .new, onSaved: commentsChanged)
                    ForEach(comments) { c in
                        CommentView(comment: c, attachments: d.attachments, issueKey: key, me: board.me?.accountId,
                                    inline: $inlineComposer, onSaved: commentsChanged, onDelete: { deleting = c })
                    }
                }
                .frame(height: showHistory ? 0 : nil, alignment: .top)
                .clipped()
                .opacity(showHistory ? 0 : 1)
                .disabled(showHistory)
                .accessibilityHidden(showHistory)
                if showHistory { HistoryView(issueKey: key, reload: loads).id(key) }
            }
        }
    }

    /// Copies, then shows a tick on the button for a moment.
    private func copy(_ text: String, shown: Binding<Bool>) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        shown.wrappedValue = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            shown.wrappedValue = false
        }
    }

    private func header(_ d: IssueDetail) -> some View {
        let f = d.issue.fields
        let type = f.issuetype?.name ?? ""
        let starred = stars.isStarred(key)
        return HStack(spacing: 8) {
            if let previous = history.last {
                Button(action: goBack) { headerIcon(.back) }
                    .keyboardShortcut("[")
                    .help("Back to \(previous) (⌘[)")
                    .accessibilityLabel("Back to \(previous)")
                    .pointerStyle(.link)
            }
            IssueTypeIcon(name: type)
            if let parent = f.parent {
                Button("\(parent.key) /") { follow(parent.key) }
                    .buttonStyle(.link)
                    .help(parent.fields?.summary ?? parent.key)
                    .pointerStyle(.link)
            }
            SelectableLabel(text: key, font: .monospacedSystemFont(ofSize: UIScale.pt(NSFont.systemFontSize + 1), weight: .bold))
                .fixedSize()
            if let url = settings.siteURL?.appending(path: "browse/\(key)") {
                Button { copy(url.absoluteString, shown: $linkCopied) } label: {
                    headerIcon(linkCopied ? .tick : .link, color: linkCopied ? .green : nil)
                }
                .help(linkCopied ? "Copied" : "Copy Jira link")
                .accessibilityLabel("Copy Jira link")
                .pointerStyle(.link)
            }
            Button { copy(d.issue.branchName, shown: $branchCopied) } label: {
                headerIcon(branchCopied ? .tick : .branch, color: branchCopied ? .green : nil)
            }
            .help(branchCopied ? "Copied" : "Copy branch name: \(d.issue.branchName)")
            .accessibilityLabel("Copy branch name")
            .pointerStyle(.link)
            Spacer()
            Button { stars.set(d.issue, starred: !starred) } label: {
                headerIcon(starred ? .star : .starOutline, color: starred ? Theme.star : nil)
            }
            .help(starred ? "Unstar" : "Star")
            .accessibilityLabel(starred ? "Unstar" : "Star")
            .pointerStyle(.link)
            Button { Task { await load(fresh: true) } } label: { headerIcon(.reload) }
                .help("Reload")
                .accessibilityLabel("Reload")
                .pointerStyle(.link)
            if let url = settings.siteURL?.appending(path: "browse/\(key)") {
                Button { openURL(url) } label: { headerIcon(.external) }
                    .help("Open in Jira")
                    .accessibilityLabel("Open in Jira")
                    .pointerStyle(.link)
            }
            if let onClose {
                Button {
                    onClose()
                    IssueTabs.open(key, with: openWindow)
                } label: { headerIcon(.newTab) }
                    .help("Open in New Tab")
                    .accessibilityLabel("Open in New Tab")
                    .pointerStyle(.link)
                Button(action: onClose) { headerIcon(.close) }
                    .keyboardShortcut(.cancelAction)
                    .help("Close (Esc)")
                    .accessibilityLabel("Close")
                    .pointerStyle(.link)
            }
        }
        .buttonStyle(.borderless)
    }

    private func headerIcon(_ glyph: SidebarIcon.Glyph, color: Color? = nil) -> some View {
        SidebarIcon(glyph: glyph, size: UIScale.pt(14), color: color)
            .frame(width: UIScale.pt(22), height: UIScale.pt(22))
            .contentShape(.rect)
    }

    /// A panel beside the description when there's room, otherwise a grid above it.
    @ViewBuilder private func fields(_ d: IssueDetail) -> some View {
        if isWide {
            VStack(alignment: .leading, spacing: 14) { fieldRows(d) }
                .padding(14)
                .frame(width: UIScale.pt(270), alignment: .leading)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 8))
        } else {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) { fieldRows(d) }
        }
    }

    @ViewBuilder private func fieldRows(_ d: IssueDetail) -> some View {
        let f = d.issue.fields
        field("Status") {
            HStack(spacing: 8) {
                StatusBadge(status: f.status)
                let moves = transitions.filter { $0.to.id != f.status.id }
                if !moves.isEmpty {
                    Menu("Move") {
                        ForEach(moves) { t in
                            Button(t.label) { Task { await transition(d.issue, t) } }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(working)
                    .help("Change status")
                    .pointerStyle(.link)
                }
                if working { ProgressView().controlSize(.small) }
            }
        }
        field("Assignee") {
            Button { showAssign = true } label: {
                HStack(spacing: 4) {
                    PersonLabel(user: f.assignee, empty: "Unassigned")
                    Image(systemName: "chevron.down").font(.ui(.caption2)).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(working)
            .help("Assign")
            .pointerStyle(.link)
            .popover(isPresented: $showAssign, arrowEdge: .bottom) {
                AssignPicker(key: key, current: f.assignee, reporter: d.reporter) { user in
                    Task { await assign(user) }
                }
            }
        }
        field("Reporter") { PersonLabel(user: d.reporter, empty: "—") }
        field("Priority") { Text(f.priority?.name ?? "—") }
        if let estField = board.estField {
            field(JiraDuration.timeFields.contains(estField) ? "Estimate" : board.estLabel) {
                Text(board.estimate(for: d.issue) ?? "—")
            }
        }
        field("Time tracking") {
            VStack(alignment: .leading, spacing: 6) {
                if let tt = d.timeTracking { TimeTrackingView(tt: tt) }
                HStack {
                    Button("Log Time…") { showLogWork = true }.pointerStyle(.link)
                    Button("Set Remaining…") { showRemaining = true }.pointerStyle(.link)
                }
                .controlSize(.small)
            }
            .sheet(isPresented: $showLogWork) {
                LogWorkSheet(key: key, tt: d.timeTracking) { seconds, started, remaining, desc in
                    try await board.logWork(key, seconds: seconds, started: started, remaining: remaining, description: desc)
                    Task { await applied { _ in } }
                }
            }
            .sheet(isPresented: $showRemaining) {
                RemainingSheet(key: key, tt: d.timeTracking) { remaining in
                    try await board.setRemaining(key, remaining)
                    Task { await applied { _ in } }
                }
            }
        }
        field("Components") {
            Button { showComponents = true } label: {
                HStack(spacing: 4) {
                    Text(d.components.isEmpty ? "None" : d.components.map(\.name).joined(separator: ", "))
                        .foregroundStyle(d.components.isEmpty ? Theme.muted : .primary)
                    Image(systemName: "chevron.down").font(.ui(.caption2)).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Change components")
            .pointerStyle(.link)
            .popover(isPresented: $showComponents, arrowEdge: .bottom) {
                ComponentPicker(key: key, current: d.components) { names in
                    Task { await setComponents(names) }
                }
            }
        }
        if details.sprintFieldId != nil {
            let sprints = d.sprints(field: details.sprintFieldId)
            field("Sprint") {
                if sprints.isEmpty {
                    Text("—")
                } else {
                    ExpandableField(summary: sprints.count == 1 ? "1 sprint" : "\(sprints.count) sprints",
                                    spacing: 2, isExpanded: $showSprints) {
                        ForEach(sprints.reversed()) { sprint in
                            HStack(spacing: 6) {
                                Text(sprint.name).foregroundStyle(sprint.state == "closed" ? Theme.muted : .primary)
                                if let state = sprint.state, state != "closed" {
                                    Text(state.uppercased())
                                        .font(.ui(.caption2).weight(.semibold))
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                        }
                    }
                }
            }
        }
        field("Linked issues") { linkedIssues(d) }
        if !f.labels.isEmpty {
            field("Labels") {
                // The panel is too narrow for a row of labels.
                let layout = isWide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                layout {
                    ForEach(f.labels, id: \.self) { label in
                        Text(label)
                            .font(.ui(.caption))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 3))
                    }
                }
            }
        }
    }

    @ViewBuilder private func linkedIssues(_ d: IssueDetail) -> some View {
        let groups = d.linkGroups
        if groups.isEmpty {
            Text("—")
        } else {
            let count = groups.reduce(0) { $0 + $1.issues.count }
            ExpandableField(summary: count == 1 ? "1 issue" : "\(count) issues", spacing: 8, isExpanded: $showLinks) {
                ForEach(groups, id: \.relation) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.relation).font(.ui(.caption)).foregroundStyle(Theme.muted)
                        ForEach(group.issues) { LinkedIssueRow(issue: $0, isStacked: isWide, onOpen: follow) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var pullRequestSection: some View {
        switch pullRequests {
        case .loaded(let prs) where !prs.isEmpty:
            section("Pull requests (\(prs.count))") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(prs) { PullRequestRow(pr: $0) }
                }
            }
        case .unavailable(let count):
            section("Pull requests (\(count))") {
                Text("Couldn't load details. Open the issue in Jira to see them.").foregroundStyle(Theme.muted)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        if isWide {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.ui(.caption)).foregroundStyle(Theme.muted)
                content()
            }
        } else {
            GridRow {
                Text(label)
                    .foregroundStyle(Theme.muted)
                    .gridColumnAlignment(.trailing)
                content()
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // A full-width band, so it can't be mistaken for a heading inside the ticket's own text.
            Text(title)
                .font(.system(size: UIScale.pt(14), weight: .bold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

// MARK: - Pieces

struct StatusBadge: View {
    let status: IssueFields.Status

    var body: some View {
        let color: Color = switch status.statusCategory?.key {
        case "done": .green
        case "indeterminate": .blue
        default: .gray
        }
        Text(status.name.uppercased())
            .font(.ui(.caption).weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
    }
}

/// A field value that stays folded to a one-line summary until clicked.
struct ExpandableField<Content: View>: View {
    let summary: String
    let spacing: CGFloat
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { isExpanded.toggle() } label: {
                HStack(spacing: 4) {
                    Text(summary)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.ui(.caption2))
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Collapse" : "Expand")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .pointerStyle(.link)
            if isExpanded {
                VStack(alignment: .leading, spacing: spacing) { content }
            }
        }
    }
}

struct LinkedIssueRow: View {
    let issue: IssueLink.Linked
    /// Puts the status under the link, for narrow places.
    var isStacked = false
    let onOpen: (String) -> Void
    @State private var hovering = false

    var body: some View {
        let summary = issue.fields?.summary ?? ""
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            Button { onOpen(issue.key) } label: {
                HStack(spacing: 6) {
                    Text(issue.key).fontWeight(.medium).fixedSize()
                    Text(summary).lineLimit(1).truncationMode(.tail)
                }
                .underline(hovering)
                .foregroundStyle(Theme.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(summary.isEmpty ? "Open \(issue.key)" : "Open \(issue.key): \(summary)")
            .pointerStyle(.link)
            if let status = issue.fields?.status { StatusBadge(status: status).fixedSize() }
        }
    }
}

struct PersonLabel: View {
    let user: JiraUser?
    let empty: String

    var body: some View {
        HStack(spacing: 6) {
            AvatarView(user: user, size: 20)
            Text(user?.displayName ?? empty)
        }
    }
}

/// Jira's "Time tracking" bar: logged vs remaining.
struct TimeTrackingView: View {
    let tt: TimeTracking

    var body: some View {
        let spent = Double(tt.timeSpentSeconds ?? 0), left = Double(tt.remainingEstimateSeconds ?? 0)
        let over = tt.originalEstimateSeconds.map { spent > Double($0) } ?? false
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: spent, total: max(spent + left, 1))
                .tint(over ? Theme.star : Theme.accent)
                .frame(maxWidth: 260)
            HStack {
                Text(tt.timeSpent.map { "\($0) logged" } ?? "No time logged")
                Spacer()
                Text(tt.remainingEstimate.map { "\($0) remaining" } ?? "No estimate")
            }
            .font(.ui(.caption))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: 260)
        }
    }
}

/// The reply or edit box open under one comment.
enum InlineComposer: Equatable {
    case reply(commentId: String)
    case edit(commentId: String)
}

struct CommentView: View {
    let comment: Comment
    let attachments: [Attachment]
    let issueKey: String
    /// My account id: only my comments can be edited or deleted.
    let me: String?
    @Binding var inline: InlineComposer?
    let onSaved: () async -> Void
    let onDelete: () -> Void

    @Environment(AppSettings.self) private var settings

    private var isMine: Bool { comment.author?.accountId != nil && comment.author?.accountId == me }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AvatarView(user: comment.author, size: 20)
                Text(comment.author?.displayName ?? "Unknown").fontWeight(.semibold)
                if let date = JiraDate.parse(comment.created) {
                    Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Theme.muted)
                }
                if isEdited { Text("· edited").foregroundStyle(Theme.muted) }
                Spacer()
                actions
            }
            .font(.ui(.callout))
            if inline == .edit(commentId: comment.id), let editable = ADFBuilder.editableText(comment.body) {
                CommentComposer(key: issueKey, mode: .edit(comment, text: editable.text, mentions: editable.mentions),
                                onSaved: onSaved, onCancel: { inline = nil })
            } else if let body = comment.body {
                ADFView(doc: body, attachments: attachments)
            }
            if inline == .reply(commentId: comment.id), let author = comment.author {
                CommentComposer(key: issueKey, mode: .reply(author), onSaved: onSaved, onCancel: { inline = nil })
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Theme.border.frame(height: 1) }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 10) {
            if comment.author?.accountId != nil {
                Button("Reply") { inline = .reply(commentId: comment.id) }.pointerStyle(.link)
            }
            if isMine {
                if ADFBuilder.editableText(comment.body) != nil {
                    Button("Edit") { inline = .edit(commentId: comment.id) }.pointerStyle(.link)
                } else if let url = editInJiraURL {
                    Link("Edit in Jira", destination: url)
                        .help("Has formatting this app can't edit").pointerStyle(.link)
                }
                Button("Delete", action: onDelete).pointerStyle(.link)
            }
        }
        .buttonStyle(.link)
        .font(.ui(.caption))
    }

    private var editInJiraURL: URL? {
        settings.siteURL?.appending(path: "browse/\(issueKey)")
            .appending(queryItems: [.init(name: "focusedCommentId", value: comment.id)])
    }

    private var isEdited: Bool {
        guard let c = JiraDate.parse(comment.created), let u = comment.updated.flatMap(JiraDate.parse) else { return false }
        return u.timeIntervalSince(c) > 1
    }
}

/// Jira timestamps: "2024-01-02T10:11:12.345+0000".
enum JiraDate {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        return f
    }()

    static func parse(_ s: String) -> Date? { formatter.date(from: s) }

    /// For writes (e.g. a worklog's `started`). Seconds are dropped, like Jira's own dialog.
    static func format(_ d: Date) -> String {
        let minute = Calendar.current.dateInterval(of: .minute, for: d)?.start ?? d
        return formatter.string(from: minute)
    }
}
