import SwiftUI

/// Unit for showing and typing the distance of one step. The plan itself
/// always stores metres.
enum ATHLTHStepDistanceUnit: String, CaseIterable, Identifiable {
    case meters, kilometers, miles

    static let storageKey = "athlth.step.distanceUnit"
    static func resolved(_ stored: String) -> Self { Self(rawValue: stored) ?? .kilometers }

    var id: String { rawValue }
    var metersPerUnit: Double {
        switch self {
        case .meters: 1
        case .kilometers: 1_000
        case .miles: 1_609.344
        }
    }
    var symbol: String {
        switch self {
        case .meters: "m"
        case .kilometers: "km"
        case .miles: "mi"
        }
    }
    /// One tap on plus or minus, in metres.
    var stepMeters: Double {
        switch self {
        case .meters: 50
        case .kilometers: 100
        case .miles: 160.9344
        }
    }
    var title: String {
        switch self {
        case .meters: ATHLTHLocalization.choose(english: "Metres", norwegian: "Meter")
        case .kilometers: ATHLTHLocalization.choose(english: "Kilometres", norwegian: "Kilometer")
        case .miles: ATHLTHLocalization.choose(english: "Miles", norwegian: "Miles (engelske mil)")
        }
    }
    func text(meters: Double) -> String {
        (meters / metersPerUnit).formatted(.number.precision(.fractionLength(0...2))) + " " + symbol
    }
}

/// The unit symbol as a button that switches between metres, km and miles.
struct ATHLTHStepDistanceUnitMenu<Content: View>: View {
    @AppStorage(ATHLTHStepDistanceUnit.storageKey) private var stored = ""
    @ViewBuilder var label: (ATHLTHStepDistanceUnit) -> Content

    var body: some View {
        Menu {
            ForEach(ATHLTHStepDistanceUnit.allCases) { unit in
                Button {
                    stored = unit.rawValue
                } label: {
                    if unit == .resolved(stored) {
                        Label(unit.title, systemImage: "checkmark")
                    } else {
                        Text(unit.title)
                    }
                }
            }
        } label: {
            label(.resolved(stored))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Distance unit", norwegian: "Enhet for distanse"))
    }
}

/// A tappable value in the step summary card.
struct ATHLTHStepMetricLabel: View {
    let value: String
    let title: String

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 3) {
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// The exercise's own drawings, in the order of the movement.
struct ATHLTHExercisePhaseStrip: View {
    let entry: ExerciseLibraryEntry

    private var frames: [URL] {
        var seen = Set<URL>()
        return [entry.imageStartURL, ExerciseLibraryStore.originalArtworkMiddleURL(for: entry), entry.imagePeakURL]
            .compactMap { $0 }
            .filter { seen.insert($0).inserted }
    }

    var body: some View {
        if frames.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(frames.enumerated()), id: \.element) { index, url in
                    VStack(spacing: 4) {
                        frame(url)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(ATHLTHLocalization.choose(english: "Phase \(index + 1)", norwegian: "Fase \(index + 1)"))
                            .font(.caption2)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .frame(maxWidth: 140)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func frame(_ url: URL) -> some View {
        GeometryReader { proxy in
            if url.isFileURL {
                ATHLTHLocalExerciseThumbnailView(url: url, size: proxy.size.width, fallbackSymbol: "figure.run")
            } else {
                ATHLTHStorageImage(url: url, maxPixelSize: 420, offlineExerciseArtwork: true) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        ATHLTHPlanDesign.warmCanvas
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
            }
        }
    }
}
