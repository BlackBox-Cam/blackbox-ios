import Foundation

/// The All / Drives / Clips segments above the Merge list.
enum MergeSourceFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case drives
    case clips

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .drives: "Drives"
        case .clips: "Clips"
        }
    }

    func includes(_ source: MergeSource) -> Bool {
        switch self {
        case .all: true
        case .drives: source.kind == .drive
        case .clips: source.kind == .clip
        }
    }
}
