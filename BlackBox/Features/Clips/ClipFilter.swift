/// The Clips list filter: All / Kept / Trimmed / Merged.
enum ClipFilter: String, CaseIterable, Hashable {
    case all
    case kept
    case trimmed
    case merged

    var title: String {
        switch self {
        case .all: "All"
        case .kept: "Kept"
        case .trimmed: "Trimmed"
        case .merged: "Merged"
        }
    }

    func includes(_ clip: EditedClip) -> Bool {
        switch self {
        case .all: true
        case .kept: clip.isProtected == true
        case .trimmed: clip.clipType != "merged"
        case .merged: clip.clipType == "merged"
        }
    }
}
