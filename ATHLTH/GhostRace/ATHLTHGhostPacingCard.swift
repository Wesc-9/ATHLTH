import SwiftUI

extension ATHLTHGhostPacePlan.Shape {
    var title: String {
        switch self {
        case .even: return ATHLTHLocalization.choose(english: "Same pace", norwegian: "Samme fart")
        case .negativeSplit: return ATHLTHLocalization.choose(english: "Faster second half", norwegian: "Raskere andre halvdel")
        case .progressive: return ATHLTHLocalization.choose(english: "Gradually faster", norwegian: "Gradvis raskere")
        case .fastStart: return ATHLTHLocalization.choose(english: "Fast start", norwegian: "Rask start")
        }
    }

    var icon: String {
        switch self {
        case .even: return "equal"
        case .negativeSplit: return "chevron.forward.2"
        case .progressive: return "arrow.up.right"
        case .fastStart: return "bolt"
        }
    }
}

/// Lets the athlete decide whether the ghost keeps one pace or varies it.
struct ATHLTHGhostPacingCard: View {
    @Binding var plan: ATHLTHGhostPacePlan
    let averagePace: Double?
    let targetMeters: Double?
    let targetSeconds: Double?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var canVary: Bool { targetMeters != nil || targetSeconds != nil }
    private var shown: ATHLTHGhostPacePlan { canVary ? plan : .init() }
    private var timeline: ATHLTHSoloGhostTimeline? {
        averagePace.flatMap {
            ATHLTHSoloGhostTimeline(averagePace: $0, targetMeters: targetMeters,
                                    targetSeconds: targetSeconds, plan: shown)
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("The ghost's pacing", "Ghostens fartsplan")).font(ATHLTHTrainDesign.cardTitle)
                    Text(canVary
                         ? tr("Finish time stays the same whichever you choose.", "Sluttiden er den samme uansett hva du velger.")
                         : tr("Choose a distance or duration to vary the pace. An open run keeps the same pace.", "Velg distanse eller varighet for å variere farten. En fri økt holder samme fart."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8),
                                    count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ATHLTHGhostPacePlan.Shape.allCases) { shape in
                        choice(shape)
                    }
                }
                if let timeline {
                    ATHLTHGhostPaceProfile(timeline: timeline)
                        .frame(height: 74)
                    HStack {
                        paceLabel(tr("Start", "Start"), timeline.pace(atProgress: 0))
                        Spacer()
                        paceLabel(tr("Average", "Snitt"), timeline.averagePace)
                        Spacer()
                        paceLabel(tr("Finish", "Slutt"), timeline.pace(atProgress: 1))
                    }
                }
                if canVary && plan.shape != .even {
                    Picker(tr("Difference from average", "Forskjell fra snittet"), selection: $plan.variationSeconds) {
                        ForEach(ATHLTHGhostPacePlan.variationChoices, id: \.self) { value in
                            Text("± \(Int(value)) " + tr("sec/km", "sek/km")).tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(ATHLTHTrainDesign.ink)
                }
            }
        }
    }

    private func choice(_ shape: ATHLTHGhostPacePlan.Shape) -> some View {
        let selected = shown.shape == shape
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { plan.shape = shape }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: shape.icon)
                    .font(.caption.weight(.bold))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(shape.title)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? ATHLTHTheme.card : ATHLTHTheme.primaryText)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(selected ? ATHLTHTrainDesign.ink : ATHLTHTheme.surfaceStone,
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canVary && shape != .even)
        .opacity(!canVary && shape != .even ? 0.45 : 1)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func paceLabel(_ title: String, _ pace: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(ATHLTHTheme.mutedText)
            Text(GhostTargetPaceFormatter.text(secondsPerKilometer: pace) + " /km")
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

/// The ghost's speed through the race. Higher on the chart is faster.
private struct ATHLTHGhostPaceProfile: View {
    let timeline: ATHLTHSoloGhostTimeline

    var body: some View {
        GeometryReader { geometry in
            let line = path(in: geometry.size)
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geometry.size.height / 2))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height / 2))
                }
                .stroke(ATHLTHTheme.mutedText.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                closed(line, in: geometry.size)
                    .fill(LinearGradient(colors: [ATHLTHTrainDesign.bronze.opacity(0.26), ATHLTHTrainDesign.bronze.opacity(0.02)],
                                         startPoint: .top, endPoint: .bottom))
                line.stroke(ATHLTHTrainDesign.bronze, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }

    private func path(in size: CGSize) -> Path {
        // ± 30 sec/km fills the chart, so a small change also looks small.
        let scale = size.height / 2 / 34
        return Path { path in
            for step in 0...60 {
                let progress = Double(step) / 60
                let y = size.height / 2 + (timeline.pace(atProgress: progress) - timeline.averagePace) * scale
                let point = CGPoint(x: size.width * progress, y: min(max(y, 2), size.height - 2))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    private func closed(_ line: Path, in size: CGSize) -> Path {
        var area = line
        area.addLine(to: CGPoint(x: size.width, y: size.height))
        area.addLine(to: CGPoint(x: 0, y: size.height))
        area.closeSubpath()
        return area
    }
}
