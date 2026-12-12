import SwiftUI

/// The toolbar's reload button. Shows a spinner in the icon's place while loading, so its size never changes.
struct RefreshButton: View {
    let isLoading: Bool
    var lastLoad: Date?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Refresh", systemImage: "arrow.clockwise")
                .imageScale(.large)
                .opacity(isLoading ? 0 : 1)
                .overlay {
                    if isLoading { ProgressView().controlSize(.small) }
                }
                // macOS shrinks a lone icon's button to a narrow pill; this makes it a circle like the sidebar button.
                .frame(width: 28)
                .contentShape(.rect)
        }
        .disabled(isLoading)
        .help(helpText)
        .pointerStyle(.link)
        .accessibilityLabel(isLoading ? "Refreshing" : "Refresh")
    }

    private var helpText: String {
        guard let lastLoad else { return "Refresh" }
        return "Refresh (updated \(lastLoad.formatted(date: .omitted, time: .shortened)))"
    }
}
