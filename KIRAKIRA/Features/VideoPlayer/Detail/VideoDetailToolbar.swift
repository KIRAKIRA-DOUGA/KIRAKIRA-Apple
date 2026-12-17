import SwiftUI

struct VideoDetailToolbar: ToolbarContent {
    let showsClose: Bool
    let canCollapse: Bool
    let transitioning: Bool
    let showsDetails: Bool
    let onClose: () -> Void
    let onShowDetails: () -> Void

    var body: some ToolbarContent {
        if showsClose {
            ToolbarItem(placement: .cancellationAction) {
                Button(canCollapse ? .playbackCollapse : .close, systemImage: "chevron.backward", action: onClose)
                    .labelStyle(.iconOnly)
                    .disabled(transitioning)
            }
        }
        if showsDetails {
            ToolbarItem(placement: .primaryAction) {
                Button(.videoTabInfo, systemImage: "sidebar.trailing", action: onShowDetails)
            }
        }
    }
}
