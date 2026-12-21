import Foundation

/// Something someone else did on an issue I follow, or a comment that mentions me.
struct Activity: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case mention, comment, status }

    /// The comment's id, or "h" and the changelog entry's id.
    var id: String
    /// Nil in entries saved before there were other kinds: those are all mentions.
    var kind: Kind?
    var key: String
    var summary: String
    var author: String
    /// The comment's text, or "To Do → In Progress".
    var text: String
    var at: Date

    var isMention: Bool { (kind ?? .mention) == .mention }

    var notificationTitle: String {
        switch kind ?? .mention {
        case .mention: "\(author) mentioned you on \(key)"
        case .comment: "\(author) commented on \(key)"
        case .status: "\(author) moved \(key)"
        }
    }

    var notificationBody: String { kind == .status ? "\(text)\n\(summary)" : text }

    /// Others' comments since `since`: those that mention me, plus the rest if `all`.
    static func comments(_ list: [Comment], on issue: Issue, me: String, since: Date, all: Bool) -> [Activity] {
        list.compactMap { c in
            guard c.author?.accountId != me, let body = c.body else { return nil }
            let mention = mentions(me, in: body)
            // An edit can add a mention, but otherwise isn't news.
            guard mention || all, let at = JiraDate.parse(mention ? c.updated ?? c.created : c.created), at >= since else { return nil }
            return Activity(id: c.id, kind: mention ? .mention : .comment, key: issue.key, summary: issue.fields.summary,
                            author: c.author?.displayName ?? "Someone", text: plainText(body), at: at)
        }
    }

    /// The latest status change since `since`, unless I made it: earlier ones are out of date.
    static func statusChange(_ histories: [Changelog.History], on issue: Issue, me: String, since: Date) -> Activity? {
        let changes = histories.compactMap { h -> (history: Changelog.History, item: Changelog.Item, at: Date)? in
            // Several status items in one entry shouldn't happen; the last would be where it ended up.
            guard let item = h.items.last(where: { $0.field == "status" }), let at = JiraDate.parse(h.created) else { return nil }
            return (h, item, at)
        }
        guard let last = changes.max(by: { $0.at < $1.at }), last.at >= since, last.history.author?.accountId != me else { return nil }
        return Activity(id: "h\(last.history.id)", kind: .status, key: issue.key, summary: issue.fields.summary,
                        author: last.history.author?.displayName ?? "Someone",
                        text: "\(last.item.from ?? "?") → \(last.item.to ?? "?")", at: last.at)
    }

    // MARK: ADF helpers

    static func mentions(_ accountId: String, in node: JSONValue) -> Bool {
        if node.nodeType == "mention", node.attrs?["id"]?.string == accountId { return true }
        return node.content.contains { mentions(accountId, in: $0) }
    }

    /// Flattened text of an ADF document, one line per block, for notification bodies.
    static func plainText(_ node: JSONValue) -> String {
        var out = ""
        func walk(_ n: JSONValue) {
            switch n.nodeType {
            case "text": out += n["text"]?.string ?? ""
            case "mention": out += n.attrs?["text"]?.string ?? "@someone"
            case "hardBreak": out += " "
            case "mediaSingle", "mediaGroup", "media": out += "[image] "
            default:
                n.content.forEach(walk)
                if ["paragraph", "heading", "codeBlock", "listItem", "blockquote"].contains(n.nodeType) { out += "\n" }
            }
        }
        walk(node)
        return out.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ").prefix(240).description
    }
}

/// An issue's `expand=changelog`.
nonisolated struct Changelog: Decodable, Sendable {
    nonisolated struct Item: Decodable, Sendable {
        var field: String
        var from: String?
        var to: String?
        private enum CodingKeys: String, CodingKey { case field, from = "fromString", to = "toString" }
    }
    nonisolated struct History: Decodable, Sendable {
        var id: String
        var author: JiraUser?
        var created: String
        var items: [Item]
    }
    var histories: [History]
}
