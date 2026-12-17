import Foundation

/// Opens the merge flow, optionally with one drive already chosen as part 1.
struct MergeFlowRequest: Identifiable, Hashable {
    let id = UUID()
    var preselectedSessionId: String?
}
