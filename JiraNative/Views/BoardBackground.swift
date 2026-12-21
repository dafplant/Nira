import SwiftUI

extension View {
    /// The board's background behind a whole issue list window, in place of the system's grey.
    func boardBackground() -> some View {
        scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            // Otherwise grey whenever no list scrolls under it.
            .toolbarBackground(Theme.background, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
    }
}
