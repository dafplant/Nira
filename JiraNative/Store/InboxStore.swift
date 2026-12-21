import AppKit
import Foundation
import Observation
import UserNotifications

/// My open issues (for the menu bar) and notifications when I'm assigned an issue or mentioned
/// in a comment, or when an issue I follow (assigned, reported or starred) gets a comment or
/// changes status. Polls Jira while the app runs, independent of any window.
@Observable
final class InboxStore {
    static let pollInterval: Duration = .seconds(120)

    /// More new activity than this at once (say, after a weekend) is summed up in one notification.
    private static let maxNotifications = 6

    private(set) var mine: [Issue] = []
    /// Newest first, capped.
    private(set) var activity: [Activity] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var lastCheck: Date?
    /// Set when a notification is clicked; the menu bar label opens the issue window.
    var openRequest: String?

    /// Keys I assigned to myself from this app: no notification for those.
    static var selfAssigned: Set<String> = []

    private let settings: AppSettings
    private let stars: StarStore
    private let defaults = UserDefaults.standard
    private var me: JiraUser?
    private var pollTask: Task<Void, Never>?
    private let notifier = NotificationDelegate()
    /// Whether `comment ~ currentUser()` works on this site; falls back to watched issues.
    private var mentionJQLWorks = true

    // Persisted between launches so a restart doesn't re-notify or miss things.
    private var seenAssigned: Set<String>? {
        get { defaults.stringArray(forKey: "inbox.assigned").map(Set.init) }
        set { defaults.set(newValue.map(Array.init), forKey: "inbox.assigned") }
    }
    /// Activity ids already handled.
    private var seenActivity: [String] {
        get { defaults.stringArray(forKey: "inbox.comments") ?? [] }
        set { defaults.set(Array(newValue.suffix(1000)), forKey: "inbox.comments") }
    }
    private var activitySince: Date? {
        get { defaults.object(forKey: "inbox.mentionsSince") as? Date }
        set { defaults.set(newValue, forKey: "inbox.mentionsSince") }
    }

    init(settings: AppSettings, stars: StarStore) {
        self.settings = settings
        self.stars = stars
        if let data = defaults.data(forKey: "inbox.mentions"),
           let saved = try? JSONDecoder().decode([Activity].self, from: data) {
            activity = saved
        }
        notifier.onOpen = { [weak self] key in self?.openRequest = key }
        UNUserNotificationCenter.current().delegate = notifier
    }

    func start() {
        guard pollTask == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    func refresh() async {
        guard let client = settings.client, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if me == nil || me?.accountId.isEmpty == true {
                me = try await client.get("rest/api/3/myself")
            }
            try await loadMine(client)
            try await checkActivity(client)
            lastCheck = .now
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func clearActivity() {
        activity = []
        saveActivity()
    }

    // MARK: Assigned

    private func loadMine(_ client: JiraClient) async throws {
        // "For Release" sits in the Done category but is still work in flight.
        let jql = "assignee = currentUser() AND (statusCategory != Done OR status = \"For Release\") ORDER BY updated DESC"
        let page: Page<Issue> = try await client.get(Self.searchPath(jql, fields: "summary,status,issuetype,priority,labels", max: 100))
        let issues = page.items
        let keys = Set(issues.map(\.key))
        if let seen = seenAssigned {
            for issue in issues where !seen.contains(issue.key) && !Self.selfAssigned.contains(issue.key) {
                notify(id: "assigned-\(issue.key)", title: "Assigned to you: \(issue.key)",
                       body: issue.fields.summary, key: issue.key)
            }
        }
        // Remember everything currently assigned; an issue reassigned away and back notifies again.
        seenAssigned = keys
        Self.selfAssigned = []
        mine = issues
    }

    // MARK: Activity

    private func checkActivity(_ client: JiraClient) async throws {
        guard let myId = me?.accountId else { return }
        let now = Date.now
        guard let since = activitySince else {
            activitySince = now // first run: start from here, don't flood with old activity
            return
        }
        // Small overlap so nothing slips between polls; seen ids stop duplicates.
        let minutes = max(5, Int(now.timeIntervalSince(since) / 60) + 3)
        let window = "updated >= -\(min(minutes, 60 * 24 * 7))m"
        let cutoff = since.addingTimeInterval(-180)
        let wantComments = settings.notifyComments, wantStatus = settings.notifyStatus

        let followed = wantComments || wantStatus ? try await followedIssues(client, window) : []
        let followedKeys = Set(followed.map(\.key))
        let mentioning = try await mentioningIssues(client, window).filter { !followedKeys.contains($0.key) }

        let seen = Set(seenActivity)
        var found: [Activity] = []
        for issue in followed + mentioning {
            let isFollowed = followedKeys.contains(issue.key)
            do {
                nonisolated struct Comments: Decodable { var comments: [Comment] }
                let page: Comments = try await client.get("rest/api/3/issue/\(issue.key)/comment?orderBy=-created&maxResults=30")
                found += Activity.comments(page.comments, on: issue, me: myId, since: cutoff, all: isFollowed && wantComments)
                if isFollowed && wantStatus {
                    nonisolated struct History: Decodable { var changelog: Changelog? }
                    let h: History = try await client.get("rest/api/3/issue/\(issue.key)?fields=status&expand=changelog")
                    if let change = Activity.statusChange(h.changelog?.histories ?? [], on: issue, me: myId, since: cutoff) {
                        found.append(change)
                    }
                }
            } catch let e as JiraError where e.status == 403 || e.status == 404 {
                continue // Deleted or hidden since the search: don't let it block the rest.
            }
        }
        found = found.filter { !seen.contains($0.id) }.sorted { $0.at < $1.at }
        seenActivity += found.map(\.id)
        activitySince = now
        guard !found.isEmpty else { return }
        notify(found)
        activity = Array((found.reversed() + activity).prefix(30))
        saveActivity()
    }

    /// Recently updated issues I'm assigned, reported or starred.
    private func followedIssues(_ client: JiraClient, _ window: String) async throws -> [Issue] {
        var starred = Array(stars.stars.map(\.key).prefix(100))
        while true {
            let keys = starred.isEmpty ? "" : " OR key in (\(starred.map { "\"\($0)\"" }.joined(separator: ",")))"
            do {
                return try await search(client, "(assignee = currentUser() OR reporter = currentUser()\(keys)) AND \(window) ORDER BY updated DESC")
            } catch let e as JiraError where e.status == 400 && !starred.isEmpty {
                // One deleted issue fails the whole query. Jira names it, so leave it out and retry.
                let named = Set(e.message.split { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }.map(String.init))
                let rest = starred.filter { !named.contains($0) }
                starred = rest.count < starred.count ? rest : []
            }
        }
    }

    /// Recently updated issues with a comment that mentions me.
    private func mentioningIssues(_ client: JiraClient, _ window: String) async throws -> [Issue] {
        do {
            return try await search(client, mentionJQLWorks ? "comment ~ currentUser() AND \(window)" : "watcher = currentUser() AND \(window)")
        } catch let e as JiraError where e.status == 400 && mentionJQLWorks {
            mentionJQLWorks = false
            return try await search(client, "watcher = currentUser() AND \(window)")
        }
    }

    private func search(_ client: JiraClient, _ jql: String) async throws -> [Issue] {
        let page: Page<Issue> = try await client.get(Self.searchPath(jql, fields: "summary,status", max: 100))
        return page.items
    }

    private static func searchPath(_ jql: String, fields: String, max: Int) -> String {
        var c = URLComponents()
        c.queryItems = [.init(name: "jql", value: jql), .init(name: "fields", value: fields), .init(name: "maxResults", value: "\(max)")]
        return "rest/api/3/search/jql?\(c.percentEncodedQuery ?? "")"
    }

    private func saveActivity() {
        if let data = try? JSONEncoder().encode(activity) { defaults.set(data, forKey: "inbox.mentions") }
    }

    // MARK: Notifications

    /// One notification each, mentions first; any past the limit are only counted.
    private func notify(_ found: [Activity]) {
        let ranked = found.filter(\.isMention).reversed() + found.filter { !$0.isMention }.reversed()
        for a in ranked.prefix(Self.maxNotifications).sorted(by: { $0.at < $1.at }) {
            notify(id: "activity-\(a.id)", title: a.notificationTitle, body: a.notificationBody, key: a.key)
        }
        let more = ranked.count - Self.maxNotifications
        if more > 0 {
            notify(id: "activity-more", title: more == 1 ? "1 more update" : "\(more) more updates",
                   body: "See Activity in the menu bar.", key: nil)
        }
    }

    private func notify(id: String, title: String, body: String, key: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let key { content.userInfo = ["key": key] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

/// Shows banners while the app is frontmost and routes clicks to the issue window.
nonisolated final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @MainActor var onOpen: ((String) -> Void)?

    // Completion-handler forms: the async forms crash the Swift 6.2 compiler (ObjC thunk).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["key"] as? String
        Task { @MainActor in
            if let key { self.onOpen?(key) }
        }
        completionHandler()
    }
}
