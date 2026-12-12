import Foundation

/// An epic that loaded tickets belong to, for the epic filter.
nonisolated struct EpicRef: Hashable, Identifiable, Sendable {
    /// Stands for "no epic" in the filter.
    static let none = "none"

    var key: String
    var summary: String
    var id: String { key }
}

/// Which epic each loaded issue belongs to. An epic belongs to itself. A subtask's parent is a
/// story, so its epic is the story's, found only when the story is loaded too.
nonisolated struct EpicIndex: Sendable {
    private var byIssue: [String: EpicRef] = [:]

    init(_ issues: [Issue] = []) {
        let byKey = Dictionary(issues.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        for issue in issues {
            if let epic = Self.direct(issue) ?? issue.fields.parent.flatMap({ byKey[$0.key] }).flatMap(Self.direct) {
                byIssue[issue.key] = epic
            }
        }
    }

    private static func direct(_ issue: Issue) -> EpicRef? {
        if issue.fields.issuetype?.isEpic == true { return EpicRef(key: issue.key, summary: issue.fields.summary) }
        guard let parent = issue.fields.parent, parent.fields?.issuetype?.isEpic == true else { return nil }
        return EpicRef(key: parent.key, summary: parent.fields?.summary ?? parent.key)
    }

    func epic(of issue: Issue) -> EpicRef? { byIssue[issue.key] }

    /// The issue's id in the epic filter: its epic's key, or `EpicRef.none`.
    func filterId(_ issue: Issue) -> String { byIssue[issue.key]?.key ?? EpicRef.none }

    /// Parent and epic, key and title, for text search.
    func searchText(_ issue: Issue) -> String {
        let parent = issue.fields.parent
        let epic = byIssue[issue.key]
        return [parent?.key, parent?.fields?.summary, epic?.key, epic?.summary].compactMap { $0 }.joined(separator: " ")
    }
}

extension JiraClient {
    private nonisolated struct Project: Codable, Sendable { var id: String }

    /// Every epic in the board's projects, most recently updated first.
    nonisolated func epics(boardId: Int, includeDone: Bool) async throws -> [Issue] {
        let projects = try await pageAll("rest/agile/1.0/board/\(boardId)/project", as: Project.self).map(\.id)
        guard !projects.isEmpty else {
            throw JiraError(status: 0, message: "Jira lists no projects for this board.")
        }
        // Ask for the types at epic level rather than by name: sites can rename "Epic", and
        // team-managed projects each have their own.
        let typeIds = try await withThrowingTaskGroup(of: [IssueType].self) { group in
            for id in projects {
                group.addTask { try await get("rest/api/3/issuetype/project?projectId=\(id)&level=1") }
            }
            var ids: Set<String> = []
            for try await types in group { ids.formUnion(types.compactMap(\.id)) }
            return ids.sorted()
        }
        guard !typeIds.isEmpty else { return [] }
        var jql = "project in (\(projects.joined(separator: ","))) AND issuetype in (\(typeIds.joined(separator: ",")))"
        if !includeDone { jql += " AND statusCategory != Done" }
        return try await searchAll("\(jql) ORDER BY updated DESC",
                                   fields: "summary,status,assignee,issuetype,priority,parent,labels")
    }
}
