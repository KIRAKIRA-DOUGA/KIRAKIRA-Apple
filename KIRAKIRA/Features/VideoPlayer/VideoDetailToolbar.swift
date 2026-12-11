import SwiftUI

struct VideoDetailToolbar: ToolbarContent {
    let showsClose: Bool
    let showsDetails: Bool
    let onClose: () -> Void
    let onShowDetails: () -> Void

    var body: some ToolbarContent {
        if showsClose {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .close, action: onClose)
            }
        }
        if showsDetails {
            ToolbarItem(placement: .primaryAction) {
                Button(.videoTabInfo, systemImage: "sidebar.trailing", action: onShowDetails)
            }
        }
    }
}
