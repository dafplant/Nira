import Foundation

/// A saved Jira filter: a named JQL query.
nonisolated struct JiraFilter: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var jql: String?
}

/// A filter asked for by id or link: a bare id (`13718`), `filter/13718`, `filter=13718`, or a Jira
/// issue-search link, e.g. `…/issues?filter=13718&jql=filter+%3D+%22Report%22+AND+assignee+%3D+currentUser()`
/// or `…/issues/filter/13718`.
nonisolated struct FilterLink: Equatable, Sendable {
    var filterId: String?
    var jql: String?

    /// Nil when the text is neither an id nor a link with a filter or JQL, so it's run as JQL.
    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = trimmed.wholeMatch(of: /(?i)(?:filter\s*[=\/:]\s*)?(\d+)/) {
            filterId = String(m.1)
            return
        }
        guard trimmed.hasPrefix("http"), let parts = URLComponents(string: trimmed) else { return nil }
        // URLComponents leaves "+" as is; in a query string it means a space.
        func value(_ name: String) -> String? {
            guard let raw = parts.percentEncodedQueryItems?.first(where: { $0.name == name })?.value else { return nil }
            let v = raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
            return v.isEmpty ? nil : v
        }
        let fromPath = parts.path.firstMatch(of: /\/filter\/(\d+)/).map { String($0.1) }
        filterId = value("filter").flatMap { Int($0) != nil ? $0 : nil } ?? fromPath
        jql = value("jql")
        if filterId == nil && jql == nil { return nil }
    }
}

extension JiraClient {
    /// The user's starred filters, as Jira's sidebar lists them.
    nonisolated func favouriteFilters() async throws -> [JiraFilter] {
        try await get("rest/api/3/filter/favourite")
    }

    nonisolated func filter(id: String) async throws -> JiraFilter {
        try await get("rest/api/3/filter/\(id)")
    }
}
