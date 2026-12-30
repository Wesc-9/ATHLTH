import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// How one Coach workout is divided between strength and running.
enum ATHLTHCoachWorkoutMix {
    enum Part: Equatable { case strength, running }

    struct Selection: Equatable {
        var strength: Bool
        var running: Bool
    }

    static let step = 5

    /// Running is a share of the whole workout, in steps of five percent. The
    /// limits are the shortest run and the shortest strength part Coach makes.
    static func runShares(total: Int) -> ClosedRange<Int> {
        let longest = ATHLTHCoachChatWorkoutIntake.maximumHybridRun(total: total)
        let fitting = stride(from: step, through: 95, by: step).filter { share in
            (ATHLTHCoachChatWorkoutIntake.minimumHybridRun...max(ATHLTHCoachChatWorkoutIntake.minimumHybridRun, longest))
                .contains(minutes(share: share, total: total))
        }
        guard let first = fitting.first, let last = fitting.last else { return 50...50 }
        return first...last
    }

    /// The chosen share, or the closest one that fits the workout's length.
    static func fitted(_ share: Int, total: Int) -> Int {
        let range = runShares(total: total)
        return min(range.upperBound, max(range.lowerBound, share))
    }

    static func runMinutes(share: Int, total: Int) -> Int {
        minutes(share: fitted(share, total: total), total: total)
    }

    private static func minutes(share: Int, total: Int) -> Int {
        Int((Double(total * share) / 100).rounded())
    }

    /// Each can be switched on and off, but one of them stays on.
    static func tapped(_ part: Part, in current: Selection) -> Selection {
        var next = current
        switch part {
        case .strength: next.strength.toggle()
        case .running: next.running.toggle()
        }
        return next.strength || next.running ? next : current
    }
}

/// The picture on top of ATHLTH Coach, with the workout as it is chosen so far.
struct ATHLTHCoachWorkoutCover: View {
    let title: String
    let summary: String
    let artwork: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("ATHLTH COACH", systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.92))
            Spacer(minLength: 28)
            Text(title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(summary)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.94))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .leading)
        .background {
            ZStack {
                Color.black
                Image(artwork)
                    .resizable()
                    .scaledToFill()
                    .athlthBoundedFill()
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.76), location: 0),
                    .init(color: .black.opacity(0.46), location: 0.55),
                    .init(color: .black.opacity(0.10), location: 1)
                ], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0.12), .clear, .black.opacity(0.46)],
                               startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}

/// How much of the workout is strength, and how much is running.
struct ATHLTHCoachWorkoutMixCard: View {
    let total: Int
    let runShare: Int
    let ink: Color
    let accent: Color
    let onRunShare: (Int) -> Void

    private var runMinutes: Int { ATHLTHCoachWorkoutMix.runMinutes(share: runShare, total: total) }
    private var strengthShare: Int { 100 - runShare }

    var body: some View {
        let shares = ATHLTHCoachWorkoutMix.runShares(total: total)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                side(tr("Strength", "Styrke"), share: strengthShare, minutes: total - runMinutes, alignment: .leading)
                Spacer(minLength: 8)
                side(tr("Running", "Løping"), share: runShare, minutes: runMinutes, alignment: .trailing)
            }
            GeometryReader { area in
                HStack(spacing: 3) {
                    Capsule().fill(accent)
                        .frame(width: max(6, (area.size.width - 3) * CGFloat(strengthShare) / 100))
                    Capsule().fill(accent.opacity(0.32))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            if shares.lowerBound < shares.upperBound {
                Slider(
                    value: Binding(
                        get: { Double(strengthShare) },
                        set: { value in onRunShare(100 - Int(value.rounded())) }),
                    in: Double(100 - shares.upperBound)...Double(100 - shares.lowerBound),
                    step: Double(ATHLTHCoachWorkoutMix.step))
                    .tint(accent)
                    .accessibilityLabel(tr("Share of strength", "Andel styrke"))
                    .accessibilityValue(tr("\(strengthShare)% strength, \(runShare)% running",
                                           "\(strengthShare) % styrke, \(runShare) % løping"))
                    .accessibilityIdentifier("athlth-workbench-coach-mix")
            }
            Text(tr("Easy treadmill running first, then strength. The strength part is at least 15 min.",
                    "Rolig løping på tredemølle først, deretter styrke. Styrkedelen er minst 15 min."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: .rect(cornerRadius: 20))
    }

    private func side(_ name: String, share: Int, minutes: Int, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(tr("\(share)%", "\(share) %"))
                .font(.system(.title, design: .serif).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ink)
            Text("\(minutes) min").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The button that stays in place below ATHLTH Coach.
struct ATHLTHCoachBuildBar: View {
    let title: String
    let symbol: String
    let isWorking: Bool
    let accent: Color
    let background: Color
    /// Set while a proposal is shown, to go back to the choices.
    let onChoices: (() -> Void)?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let onChoices {
                Button(action: onChoices) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.headline)
                        .foregroundStyle(accent)
                        .frame(width: 54, height: 54)
                        .background(ATHLTHPlanDesign.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Change choices", "Endre valgene"))
            }
            Button(action: action) {
                HStack(spacing: 10) {
                    if isWorking { ProgressView().tint(.white) } else { Image(systemName: symbol) }
                    Text(title).multilineTextAlignment(.center)
                }
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .accessibilityIdentifier("athlth-workbench-coach-generate")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 650)
        .frame(maxWidth: .infinity)
        .background(background)
        .overlay(alignment: .top) { Divider() }
    }
}
