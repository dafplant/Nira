import SwiftUI

/// Epic filter: tick epics to show only their issues. No ticks means every epic.
struct EpicPicker: View {
    let epics: [BoardStore.EpicOption]
    @Binding var selection: Set<String>
    @State private var query = ""

    /// Enough epics to need searching and scrolling.
    private var isLong: Bool { epics.count > 12 }

    private var shown: [BoardStore.EpicOption] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        return epics.filter { option in
            let hay = "\(option.epic?.key ?? "") \(option.name)".lowercased()
            return terms.allSatisfy { hay.contains($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isLong {
                TextField("Find an epic", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .padding(.bottom, 6)
                ScrollView { rows }
                    .frame(height: UIScale.pt(360))
                    .overlay { if shown.isEmpty { Text("No matching epics").foregroundStyle(.secondary) } }
            } else {
                rows
            }
            Divider().padding(.vertical, 6)
            Button("Show All Epics") { selection = [] }
                .disabled(selection.isEmpty).pointerStyle(.link)
        }
        .padding(12)
        .frame(width: UIScale.pt(380))
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { option in
                Toggle(isOn: Binding(
                    get: { selection.contains(option.id) },
                    set: { on in
                        if on { selection.insert(option.id) } else { selection.remove(option.id) }
                    }
                )) {
                    HStack(spacing: 8) {
                        // Projects often reuse epic names, so the key tells them apart.
                        if let key = option.epic?.key {
                            Text(key).font(.ui(.callout).monospaced()).foregroundStyle(.secondary).fixedSize()
                        }
                        Text(option.name).lineLimit(1)
                        Spacer(minLength: 12)
                        Text("\(option.count)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .padding(.vertical, 4)
                .help(option.epic.map { "\($0.key) \($0.summary)" } ?? "Issues without an epic")
            }
        }
    }
}
