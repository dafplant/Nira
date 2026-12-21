import Foundation

/// One entry of an issue's history, ready to show: who changed what, and when.
nonisolated struct HistoryEntry: Identifiable, Sendable {
    nonisolated struct Change: Hashable, Sendable {
        var field: String
        /// Nil for both when the values are too long to show (descriptions and so on).
        var from: String?
        var to: String?
    }
    var id: String
    var author: JiraUser?
    var created: String
    var changes: [Change]

    /// Bookkeeping Jira records alongside real changes.
    private static let hidden: Set<String> = ["rank", "worklogid"]
    private static let names = [
        "timeestimate": "Remaining estimate", "timeoriginalestimate": "Original estimate", "timespent": "Time spent",
        "issuetype": "Type", "issueparentassociation": "Parent", "remoteissuelink": "Link", "duedate": "Due date",
    ]

    /// Nil when nothing in it is worth showing.
    init?(_ h: Changelog.History) {
        changes = h.items.compactMap { item in
            let field = item.field.lowercased()
            guard !Self.hidden.contains(field) else { return nil }
            let name = Self.names[field] ?? item.field.prefix(1).uppercased() + item.field.dropFirst()
            let from = Self.value(item.from, field: field), to = Self.value(item.to, field: field)
            if [from, to].contains(where: { ($0?.count ?? 0) > 120 || $0?.contains(where: \.isNewline) == true })
                || field == "description" {
                return Change(field: name)
            }
            return Change(field: name, from: from ?? "None", to: to ?? "None")
        }
        guard !changes.isEmpty else { return nil }
        id = h.id
        author = h.author
        created = h.created
    }

    private static func value(_ raw: String?, field: String) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if JiraDuration.timeFields.contains(field), let seconds = Double(raw) { return JiraDuration.format(seconds: seconds) }
        return raw
    }
}

extension JiraClient {
    /// An issue's whole history, newest first.
    nonisolated func history(of key: String) async throws -> [HistoryEntry] {
        let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
        let all = try await pageAll("rest/api/3/issue/\(encoded)/changelog", as: Changelog.History.self)
        // Same-format timestamps in the same time zone, so they sort as text (as comments do).
        return all.compactMap(HistoryEntry.init).sorted { $0.created > $1.created }
    }
}
