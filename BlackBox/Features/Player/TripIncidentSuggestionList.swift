import SwiftUI

struct TripIncidentSuggestionList: View {
    let review: TripBookmarkReviewModel

    var body: some View {
        if !review.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s10) {
                Text("Suggested moments")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(review.suggestions) { suggestion in
                    VStack(alignment: .leading, spacing: Spacing.s4) {
                        Text(suggestion.kind.title)
                            .textStyle(.bodyStrong)
                        Text(suggestion.timestamp.formatted(date: .omitted, time: .standard))
                        if let position = suggestion.position {
                            Text(DisplayFormatting.coordinate(latitude: position.latitude, longitude: position.longitude))
                                .textStyle(.caption)
                        }
                        switch review.footage(for: suggestion) {
                        case .complete: EmptyView()
                        case .partial: Text("The suggested clip window has gaps.").textStyle(.caption)
                        case .unavailable: Text("Footage at this moment is unavailable.").textStyle(.caption)
                        }
                        HStack {
                            Button("Keep", systemImage: "bookmark") {
                                Task { await review.resolve(suggestion, keep: true) }
                            }
                            Button("Dismiss", role: .destructive) {
                                Task { await review.resolve(suggestion, keep: false) }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(review.resolvingSuggestion != nil)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }
}
