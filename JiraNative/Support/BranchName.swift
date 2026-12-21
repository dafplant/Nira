import Foundation

nonisolated extension Issue {
    /// A git branch name: "ABC-123-fix-login-on-safari". The key lets Jira link the branch and its pull requests.
    var branchName: String { Self.branchName(key: key, summary: fields.summary) }

    static func branchName(key: String, summary: String, limit: Int = 60) -> String {
        let plain = summary
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .filter { !"'’‘`".contains($0) } // "can't" → "cant", not "can-t"
        var name = key
        // Whole words up to the limit.
        for word in plain.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }) {
            guard name.count + 1 + word.count <= limit else { break }
            name += "-\(word)"
        }
        return name
    }
}
