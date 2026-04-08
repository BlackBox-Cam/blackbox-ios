import SwiftUI

struct TrimView: View {
    @State private var viewModel: TrimViewModel
    @Environment(\.dismiss) private var dismiss

    private let minimumSelectionFraction: Double = 0.01

    init(viewModel: TrimViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            VStack {
                TrimTimelineView(
                    startFraction: $viewModel.startFraction,
                    endFraction: $viewModel.endFraction,
                    minimumSelectionFraction: minimumSelectionFraction,
                    formattedStartTime: viewModel.formattedStartTime,
                    formattedEndTime: viewModel.formattedEndTime
                )

                TrimSelectionDetailsView(
                    formattedDuration: viewModel.formattedSelectedDuration,
                    formattedEstimatedSize: viewModel.formattedEstimatedSize
                )

                Spacer()

                TrimActionBar(
                    onCancel: { dismiss() },
                    onConfirm: {
                        viewModel.exportTrimmedClip()
                    }
                )
            }
            .padding()
            .navigationTitle("Trim Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .minimumTouchTarget()
                }
            }
            .overlay {
                if viewModel.isExporting {
                    exportingOverlay
                }
            }
            .alert("Trim Export Failed", isPresented: errorIsPresented) {
                Button("OK") {
                    viewModel.dismissError()
                }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .task {
                viewModel.onAppear()
            }
            .onChange(of: viewModel.exportedClipId) { _, newValue in
                if newValue != nil {
                    dismiss()
                }
            }
        }
    }

    private var exportingOverlay: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack {
                ProgressView(value: viewModel.exportProgress)
                    .progressViewStyle(.linear)
                Text("Exporting clip… \(viewModel.formattedExportProgress)")
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 16))
        }
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }
}

private struct TrimTimelineView: View {
    @Binding var startFraction: Double
    @Binding var endFraction: Double

    let minimumSelectionFraction: Double
    let formattedStartTime: String
    let formattedEndTime: String

    var body: some View {
        VStack(alignment: .leading) {
            Text("Drag the markers to select a range")
                .font(.caption)
                .foregroundStyle(.secondary)

            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                        .frame(height: 12)

                    Capsule()
                        .fill(.tint)
                        .frame(
                            width: max(CGFloat(endFraction - startFraction) * width, 0),
                            height: 12
                        )
                        .offset(x: CGFloat(startFraction) * width)

                    TrimMarkerView(title: "Start")
                        .offset(x: markerOffset(for: startFraction, width: width))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(
                                        from: value.location.x,
                                        width: width
                                    )
                                    startFraction = min(fraction, endFraction - minimumSelectionFraction)
                                }
                        )
                        .accessibilityValue(formattedStartTime)

                    TrimMarkerView(title: "End")
                        .offset(x: markerOffset(for: endFraction, width: width))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(
                                        from: value.location.x,
                                        width: width
                                    )
                                    endFraction = max(fraction, startFraction + minimumSelectionFraction)
                                }
                        )
                        .accessibilityValue(formattedEndTime)
                }
            }
            .frame(height: 56)

            HStack {
                Text(formattedStartTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                Text(formattedEndTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func clampedFraction(from locationX: CGFloat, width: CGFloat) -> Double {
        let rawValue = Double(locationX / width)
        return min(max(rawValue, 0), 1)
    }

    private func markerOffset(for fraction: Double, width: CGFloat) -> CGFloat {
        CGFloat(fraction) * width - 18
    }
}

private struct TrimMarkerView: View {
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4)
                .fill(.background)
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(.primary)
                        .accessibilityHidden(true)
                }
                .shadow(radius: 2)

            Capsule()
                .fill(.tint)
                .frame(width: 4, height: 18)
        }
        .frame(width: 36)
        .accessibilityLabel(title)
        .accessibilityHint("Drag to adjust the trim range")
    }
}

private struct TrimSelectionDetailsView: View {
    let formattedDuration: String
    let formattedEstimatedSize: String

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Duration")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(formattedDuration)
                    .font(.title3.bold())
            }

            Spacer()

            VStack(alignment: .trailing) {
                Text("Estimated Size")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(formattedEstimatedSize)
                    .font(.title3.bold())
            }
        }
        .padding(.top)
    }
}

private struct TrimActionBar: View {
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack {
            Button("Cancel", action: onCancel)
                .minimumTouchTarget()
                .buttonStyle(.bordered)

            Spacer()

            Button("Save Clip", systemImage: "checkmark", action: onConfirm)
                .minimumTouchTarget()
                .buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    let clipsLibraryRefreshController = ClipsLibraryRefreshController()

    TrimView(
        viewModel: TrimViewModel(
            sessionId: "preview",
            database: try! DatabaseManager(),
            videoEditorService: VideoEditorService(),
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    )
}
