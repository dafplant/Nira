import SwiftUI

/// Components popover: tick the project's components to set them on the issue.
/// Each tick saves the whole set right away.
struct ComponentPicker: View {
    let key: String
    let current: [IssueFields.Named]
    let save: ([IssueFields.Named]) -> Void

    @Environment(BoardStore.self) private var board
    @State private var options: [IssueFields.Named]?
    @State private var selection: Set<String> = []
    @State private var query = ""
    @State private var loadError: String?

    private var all: [IssueFields.Named] {
        // Keep components the issue has even if the project no longer lists them.
        let names = Set((options ?? []).map(\.name))
        let extra = current.filter { !names.contains($0.name) }
        return (options ?? []) + extra
    }

    private var shown: [IssueFields.Named] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        return all.filter { c in terms.allSatisfy { c.name.lowercased().contains($0) } }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if shown.isEmpty { Text("No matches").foregroundStyle(.secondary).padding(6) }
            ForEach(shown, id: \.name) { c in
                Toggle(c.name, isOn: Binding(
                    get: { selection.contains(c.name) },
                    set: { on in
                        if on { selection.insert(c.name) } else { selection.remove(c.name) }
                        save(all.filter { selection.contains($0.name) })
                    }
                ))
                .toggleStyle(.checkbox)
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if all.count > 12 {
                TextField("Find a component", text: $query).textFieldStyle(.roundedBorder)
            }
            if let loadError {
                Text(loadError).foregroundStyle(.secondary)
            } else if options == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            } else if all.isEmpty {
                Text("No components available").foregroundStyle(.secondary)
            } else if all.count > 12 {
                // A ScrollView in a popover collapses without a fixed height.
                ScrollView { rows }
                    .frame(height: UIScale.pt(320))
            } else {
                rows
            }
        }
        .padding(12)
        .frame(width: UIScale.pt(300))
        .task {
            selection = Set(current.map(\.name))
            do { options = try await board.availableComponents(key) } catch { loadError = error.localizedDescription }
        }
    }
}
