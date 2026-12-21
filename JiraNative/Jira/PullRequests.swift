import Foundation

/// A pull request linked to an issue, as shown in Jira's Development panel.
nonisolated struct PullRequest: Identifiable, Hashable, Sendable {
    enum State: String, Sendable {
        case open, draft, merged, declined, unknown

        /// GitHub calls a declined pull request "closed".
        var label: String { self == .declined ? "closed" : rawValue }
        var isActive: Bool { self == .open || self == .draft }
    }

    var url: URL
    var number: String
    var title: String
    var state: State
    var repository: String?
    var author: String?
    /// ISO 8601, so it sorts as text.
    var updated: String

    var id: URL { url }

    /// Nil without a web link: there would be nothing to open.
    init?(_ json: JSONValue) {
        guard let link = json["url"]?.string, let url = URL(string: link),
              url.scheme == "https" || url.scheme == "http" else { return nil }
        self.url = url
        let id = json["id"]?.string ?? url.lastPathComponent
        number = id.hasPrefix("#") ? id : "#\(id)"
        title = json["name"]?.string ?? link
        state = State(rawValue: json["status"]?.string?.lowercased() ?? "") ?? .unknown
        repository = json["repositoryName"]?.string
        author = json["author"]?["name"]?.string
        updated = json["lastUpdate"]?.string ?? ""
    }

    /// The pull requests in dev-status detail responses: active ones first, then the latest updated.
    static func list(from responses: [JSONValue]) -> [PullRequest] {
        var seen: Set<URL> = []
        return responses
            .flatMap { $0["detail"]?.array ?? [] }
            .flatMap { $0["pullRequests"]?.array ?? [] }
            .compactMap(PullRequest.init)
            .filter { seen.insert($0.url).inserted }
            .sorted { $0.state.isActive != $1.state.isActive ? $0.state.isActive : $0.updated > $1.updated }
    }
}

nonisolated enum PullRequestResult: Sendable {
    case loaded([PullRequest])
    /// Jira reports this many linked pull requests, but not their details.
    case unavailable(count: Int)
}

extension JiraClient {
    /// Pull requests linked to an issue. This is the internal API behind Jira's Development panel:
    /// it's undocumented, so read it loosely. It takes the issue's numeric id, not its key.
    nonisolated func pullRequests(issueId: String) async throws -> PullRequestResult {
        let summary: JSONValue = try await get("rest/dev-status/latest/issue/summary?issueId=\(issueId)")
        let info = summary["summary"]?["pullrequest"]
        let count = Int(info?["overall"]?["count"]?.number ?? 0)
        guard count > 0 else { return .loaded([]) }

        // The provider's name differs between integrations and has changed over time, so ask for
        // whichever ones the summary lists.
        var providers: [String] = []
        if case .object(let types)? = info?["byInstanceType"] { providers = types.keys.sorted() }

        var responses: [JSONValue] = []
        for provider in providers {
            var c = URLComponents()
            c.queryItems = [.init(name: "issueId", value: issueId), .init(name: "applicationType", value: provider),
                            .init(name: "dataType", value: "pullrequest")]
            // One provider failing shouldn't hide the others.
            if let response: JSONValue = try? await get("rest/dev-status/latest/issue/detail?\(c.percentEncodedQuery ?? "")") {
                responses.append(response)
            }
        }
        let found = PullRequest.list(from: responses)
        return found.isEmpty ? .unavailable(count: count) : .loaded(found)
    }
}
