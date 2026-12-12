import Foundation

/// An issue as the detail view needs it: the board fields plus comments, attachments,
/// reporter and time tracking. Description and rich-text fields stay in `issue.fields.extra` as ADF.
nonisolated struct IssueDetail: Decodable, Sendable {
    var issue: Issue
    var comments: [Comment]
    var attachments: [Attachment]
    var reporter: JiraUser?
    var timeTracking: TimeTracking?
    var components: [String]
    var links: [IssueLink]

    private nonisolated struct Extras: Decodable {
        nonisolated struct Fields: Decodable {
            nonisolated struct CommentPage: Decodable { var comments: [Comment] }
            var comment: CommentPage?
            var attachment: [Attachment]?
            var reporter: JiraUser?
            var timetracking: TimeTracking?
            var components: [IssueFields.Named]?
            var issuelinks: [IssueLink]?
        }
        var fields: Fields
    }

    init(from decoder: Decoder) throws {
        issue = try Issue(from: decoder)
        let x = try Extras(from: decoder).fields
        comments = x.comment?.comments ?? []
        attachments = x.attachment ?? []
        reporter = x.reporter
        // Jira returns an empty object when time tracking has never been used.
        timeTracking = x.timetracking.flatMap { $0.isEmpty ? nil : $0 }
        components = (x.components ?? []).map(\.name)
        links = x.issuelinks ?? []
    }

    /// Linked issues grouped by relationship ("blocks", "is blocked by"…), in Jira's order.
    var linkGroups: [(relation: String, issues: [IssueLink.Linked])] {
        var groups: [(relation: String, issues: [IssueLink.Linked])] = []
        for link in links {
            guard let issue = link.issue else { continue }
            if let i = groups.firstIndex(where: { $0.relation == link.relation }) {
                groups[i].issues.append(issue)
            } else {
                groups.append((link.relation, [issue]))
            }
        }
        return groups
    }

    /// The issue's sprints from the site's Sprint field, oldest first.
    func sprints(field: String?) -> [Sprint] {
        guard let field else { return [] }
        return (issue.fields.extra[field]?.array ?? []).compactMap { s in
            guard let id = s["id"]?.number, let name = s["name"]?.string else { return nil }
            return Sprint(id: Int(id), name: name, state: s["state"]?.string)
        }
    }
}

/// A link to another issue. Jira sets only one of the two ends: the other issue's.
nonisolated struct IssueLink: Decodable, Sendable {
    nonisolated struct Kind: Decodable, Sendable {
        var name: String
        var inward: String?
        var outward: String?
    }
    nonisolated struct Linked: Decodable, Identifiable, Sendable {
        nonisolated struct Fields: Decodable, Sendable {
            var summary: String?
            var status: IssueFields.Status?
        }
        var id: String
        var key: String
        var fields: Fields?
    }
    var type: Kind
    var inwardIssue: Linked?
    var outwardIssue: Linked?

    var issue: Linked? { outwardIssue ?? inwardIssue }
    /// How this issue relates to the linked one.
    var relation: String { (outwardIssue != nil ? type.outward : type.inward) ?? type.name }
}

nonisolated struct Comment: Codable, Identifiable, Sendable {
    var id: String
    var author: JiraUser?
    var body: JSONValue?
    var created: String
    var updated: String?
}

nonisolated struct Attachment: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var filename: String
    var mimeType: String?
    var size: Int?

    var isImage: Bool { mimeType?.hasPrefix("image/") == true }
}

nonisolated struct TimeTracking: Codable, Sendable {
    var originalEstimateSeconds: Int?
    var remainingEstimateSeconds: Int?
    var timeSpentSeconds: Int?
    var timeSpent: String?
    var remainingEstimate: String?

    var isEmpty: Bool {
        originalEstimateSeconds == nil && remainingEstimateSeconds == nil && timeSpentSeconds == nil
    }
}

/// An entry from /rest/api/3/field.
nonisolated struct JiraField: Decodable, Sendable {
    nonisolated struct Schema: Decodable, Sendable { var custom: String? }
    var id: String
    var name: String
    var schema: Schema?

    var isRichText: Bool { schema?.custom?.hasSuffix(":textarea") == true }
    var isSprint: Bool { schema?.custom == "com.pyxis.greenhopper.jira:gh-sprint" }
}
