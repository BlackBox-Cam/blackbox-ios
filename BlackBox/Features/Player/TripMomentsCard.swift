import SwiftUI

/// "Moments": marked moments and suggested ones in one card, oldest first. A marked moment
/// can be played or kept as a clip; a suggested one is kept or dismissed. Used by Drive saved
/// and Drive detail.
struct TripMomentsCard: View {
    let review: TripBookmarkReviewModel
    let onPlay: (TripBookmark) -> Void
    let onSaveClip: ((TripBookmark) -> Void)?

    private enum Moment: Identifiable {
        case marked(TripBookmark)
        case suggested(TripIncidentSuggestion)

        var id: UUID {
            switch self {
            case .marked(let bookmark): bookmark.id
            case .suggested(let suggestion): suggestion.id
            }
        }

        var timestamp: Date {
            switch self {
            case .marked(let bookmark): bookmark.timestamp
            case .suggested(let suggestion): suggestion.timestamp
            }
        }
    }

    private var moments: [Moment] {
        (review.bookmarks.map(Moment.marked) + review.suggestions.map(Moment.suggested))
            .sorted { $0.timestamp < $1.timestamp }
    }

    var body: some View {
        if !moments.isEmpty {
            VStack(spacing: 0) {
                HStack {
                    Text("Moments")
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("Newest last")
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                }
                .padding(.top, Spacing.s10)
                .padding(.bottom, Spacing.s6)
                .padding(.horizontal, Spacing.s16)

                ForEach(moments) { moment in
                    Divider().overlay(Palette.line)
                    switch moment {
                    case .marked(let bookmark): markedRow(bookmark)
                    case .suggested(let suggestion): suggestedRow(suggestion)
                    }
                }
            }
            .padding(.vertical, Spacing.s4)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
        }
    }

    private func markedRow(_ bookmark: TripBookmark) -> some View {
        HStack(spacing: Spacing.s12) {
            MomentIcon(icon: .moment, foreground: Palette.ink, background: Palette.surfaceControl)
            VStack(alignment: .leading, spacing: 2) {
                Text(DisplayFormatting.timeWithSeconds(bookmark.timestamp))
                    .font(.custom(FontName.numericSemiBold, size: 15, relativeTo: .subheadline).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Text(Self.origin(of: bookmark))
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onSaveClip {
                Button { onSaveClip(bookmark) } label: {
                    Image(systemName: Icon.scissors.systemName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: Metrics.touch, height: Metrics.touch)
                        .background(Palette.surfaceControl, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save a clip of this moment")
            }
            Button { onPlay(bookmark) } label: {
                Image(systemName: Icon.play.systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: Metrics.touch, height: Metrics.touch)
                    .background(Palette.accentSoft, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play this moment")
        }
        .padding(.vertical, Spacing.s10)
        .padding(.leading, Spacing.s16)
        .padding(.trailing, Spacing.s12)
        .contextMenu {
            Button("Delete mark", systemImage: Icon.trash.systemName, role: .destructive) {
                Task { await review.delete(bookmark) }
            }
        }
        .accessibilityAction(named: "Delete mark") {
            Task { await review.delete(bookmark) }
        }
    }

    private func suggestedRow(_ suggestion: TripIncidentSuggestion) -> some View {
        HStack(spacing: Spacing.s12) {
            MomentIcon(icon: .warning, foreground: Palette.warning, background: Palette.warningSoft)
            VStack(alignment: .leading, spacing: 2) {
                Text(DisplayFormatting.timeWithSeconds(suggestion.timestamp))
                    .font(.custom(FontName.numericSemiBold, size: 15, relativeTo: .subheadline).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Text(Self.detail(of: suggestion, footage: review.footage(for: suggestion)))
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Dismiss") { Task { await review.resolve(suggestion, keep: false) } }
                .buttonStyle(MomentChoiceStyle(isPrimary: false))
            Button("Keep") { Task { await review.resolve(suggestion, keep: true) } }
                .buttonStyle(MomentChoiceStyle(isPrimary: true))
        }
        .disabled(review.resolvingSuggestion != nil)
        .padding(.vertical, Spacing.s10)
        .padding(.leading, Spacing.s16)
        .padding(.trailing, Spacing.s12)
    }

    /// "Marked while driving", "Marked while watching", "Kept from a suggestion".
    private static func origin(of bookmark: TripBookmark) -> String {
        switch bookmark.origin {
        case .recording: "Marked while driving"
        case .playback: "Marked while watching"
        case .suggestion: "Kept from a suggestion"
        }
    }

    /// "Suggested · hard braking", with a note when the footage around it has gaps.
    private static func detail(of suggestion: TripIncidentSuggestion, footage: TripIncidentSuggestion.Footage) -> String {
        let kind = switch suggestion.kind {
        case .hardBraking: "hard braking"
        case .impact: "possible impact"
        }
        return switch footage {
        case .complete: "Suggested · \(kind)"
        case .partial: "Suggested · \(kind) · footage has gaps"
        case .unavailable: "Suggested · \(kind) · no footage here"
        }
    }
}

/// The 36pt rounded tile at the start of a moment row.
private struct MomentIcon: View {
    let icon: Icon
    let foreground: Color
    let background: Color

    var body: some View {
        Image(systemName: icon.systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 36, height: 36)
            .background(background, in: .rect(cornerRadius: Radius.sm))
            .accessibilityHidden(true)
    }
}

/// Keep (accent) and Dismiss (control) on a suggested moment: 36pt capsules in a 44pt target.
private struct MomentChoiceStyle: ButtonStyle {
    let isPrimary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.caption, weight: isPrimary ? .bold : .semibold)
            .foregroundStyle(isPrimary ? Palette.onAccent : Palette.ink)
            .padding(.horizontal, Spacing.s12)
            .frame(height: 36)
            .background(isPrimary ? Palette.accent : Palette.surfaceControl, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .frame(minHeight: Metrics.touch)
            .contentShape(.rect)
    }
}
