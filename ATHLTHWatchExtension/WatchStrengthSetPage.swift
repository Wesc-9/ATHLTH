import SwiftUI

/// How the set page divides the screen. The name sits beside the clock, the
/// buttons at the bottom, and reps and weight get everything in between.
enum WatchStrengthSetLayout {
    static let caption: CGFloat = 13
    static let spacing: CGFloat = 5
    static let smallestCards: CGFloat = 74

    static func summary(_ height: CGFloat) -> CGFloat { height < 210 ? 22 : 26 }
    static func actions(_ height: CGFloat) -> CGFloat { height < 210 ? 35 : 40 }

    /// The clock is drawn a little above the middle of the system's top area.
    static func clockLine(topInset: CGFloat) -> CGFloat { topInset * 0.42 }

    static func header(topInset: CGFloat) -> CGFloat {
        topInset >= 24 ? clockLine(topInset: topInset) + 12 : 20
    }

    static func cards(height: CGFloat, topInset: CGFloat, captions: Int) -> CGFloat {
        height - header(topInset: topInset) - summary(height) - actions(height) - CGFloat(captions) * caption
            - CGFloat(3 + captions) * spacing
    }
}

/// One set on one screen, without scrolling.
struct WatchStrengthSetPage: View {
    @EnvironmentObject private var manager: WatchWorkoutManager
    @AppStorage(WatchMotionPreferences.enabledKey) private var motionEnabled = false
    let snapshot: WatchStrengthSessionSnapshot
    @Binding var reps: Double
    @Binding var duration: Double
    let nextExercise: String?
    /// False while something else is shown at the top of the screen.
    let besideClock: Bool
    let onOptions: () -> Void

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var captions: [String] {
        var lines: [String] = []
        if let bar = snapshot.barWeightKilograms {
            let total = snapshot.draftWeightKilograms.formatted()
            lines.append(tr("Bar \(bar.formatted()) kg · Total \(total) kg", "Stang \(bar.formatted()) kg · Totalt \(total) kg"))
        } else if snapshot.loadKindRaw != "resistanceLevel",
                  let basis = ATHLTHWatchStrengthLoadBasisLabel.localized(raw: snapshot.currentCoachLoadBasisRaw) {
            lines.append(basis)
        }
        if let nextExercise { lines.append(tr("Next: ", "Neste: ") + nextExercise) }
        return lines
    }

    var body: some View {
        GeometryReader { screen in
            let inset = besideClock ? screen.safeAreaInsets.top : 0
            let height = screen.size.height + inset
            let lines = fitting(captions, height: height, inset: inset)
            let cards = WatchStrengthSetLayout.cards(height: height, topInset: inset, captions: lines.count)
            if cards >= WatchStrengthSetLayout.smallestCards {
                page(width: screen.size.width, height: height, inset: inset, cards: cards, lines: lines)
                    .frame(width: screen.size.width, height: height, alignment: .top)
                    .offset(y: -inset)
            } else {
                // Only when something extra takes up the room.
                ScrollView {
                    page(width: screen.size.width, height: height, inset: 0, cards: 84, lines: captions)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    /// On the smallest watches the next exercise gives way; the exercise list has it too.
    private func fitting(_ lines: [String], height: CGFloat, inset: CGFloat) -> [String] {
        var kept = lines
        while !kept.isEmpty, WatchStrengthSetLayout.cards(height: height, topInset: inset, captions: kept.count)
            < WatchStrengthSetLayout.smallestCards {
            kept.removeLast()
        }
        return kept
    }

    private func page(width: CGFloat, height: CGFloat, inset: CGFloat, cards: CGFloat, lines: [String]) -> some View {
        VStack(spacing: WatchStrengthSetLayout.spacing) {
            header(width: width, inset: inset)
            summary
                .frame(height: WatchStrengthSetLayout.summary(height))
            HStack(spacing: 6) {
                target(height: cards)
                WatchLiveLoadEditor(snapshot: snapshot, height: cards)
            }
            .frame(height: cards)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(WatchTheme.muted)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: WatchStrengthSetLayout.caption)
            }
            actions
                .frame(height: WatchStrengthSetLayout.actions(height))
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private func target(height: CGFloat) -> some View {
        if let meters = snapshot.embeddedRunningTargetDistanceMeters {
            distance(meters)
        } else if snapshot.targetKindRaw == "time" {
            WatchStrengthPrimaryCrownMetric(
                title: tr("Time target", "Tidsmål"),
                valueText: Self.clock(snapshot.draftDurationSeconds ?? 60),
                value: $duration, range: 15...7_200, step: 15,
                icon: "timer", tint: WatchTheme.liveStrengthReps, compact: true, height: height)
        } else {
            WatchStrengthPrimaryCrownMetric(
                title: "Reps", valueText: "\(snapshot.draftReps)",
                value: $reps, range: 1...100, step: 1,
                icon: "repeat", tint: WatchTheme.liveStrengthReps, compact: true, height: height)
        }
    }

    // MARK: Top

    private func header(width: CGFloat, inset: CGFloat) -> some View {
        let beside = inset >= 24
        let height = WatchStrengthSetLayout.header(topInset: inset)
        return HStack(spacing: 5) {
            Text(snapshot.exerciseName ?? tr("Strength", "Styrke"))
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(WatchTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
            if snapshot.exerciseCount > 1 {
                Text("\(snapshot.exerciseIndex + 1)/\(snapshot.exerciseCount)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchTheme.accentDeep)
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        // The clock keeps the right side of the line to itself.
        .padding(.leading, beside ? width * 0.05 : 0)
        .frame(width: beside ? width * 0.68 : nil, height: 24, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height, alignment: .bottom)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var summary: some View {
        Button(action: onOptions) {
            HStack(spacing: 5) {
                Text(tr("Set", "Sett") + " \(snapshot.setIndex + 1)/\(snapshot.setCount)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchTheme.textPrimary)
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WatchTheme.accentDeep)
                if snapshot.isWarmUp == true {
                    Image(systemName: "flame.fill").font(.system(size: 11))
                }
                Spacer(minLength: 2)
                Text(Self.clock(Int(max(manager.elapsedTime, 0))))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(WatchTheme.muted)
                if manager.hasFreshHeartRate {
                    HStack(spacing: 2) {
                        Image(systemName: "heart.fill")
                        Text("\(Int(manager.heartRate.rounded()))")
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchTheme.liveHeart)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Edit sets and rest", "Endre sett og pause"))
        .accessibilityIdentifier("watch-live-edit-set")
    }

    private func distance(_ meters: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tr("GPS DISTANCE", "GPS-DISTANSE"))
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(WatchTheme.muted)
            Text(String(format: "%.2f km", meters / 1_000))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
            if let progress = manager.hybridDistanceProgressMeters {
                Text(String(format: "%.0f / %.0f m", min(progress, meters), meters))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(WatchTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Buttons

    private var canStart: Bool {
        (snapshot.targetKindRaw != "time" || snapshot.isOpenEndedTimedSet == true) &&
            snapshot.setEffortStartedAt == nil && !snapshot.isResting && !snapshot.currentExerciseComplete
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if canStart {
                WatchMotionStartSetButton(snapshot: snapshot) {
                    filled(tr("Start set", "Start sett"), icon: "play.fill", color: WatchTheme.liveAction)
                }
                .handGestureShortcut(.primaryAction, isEnabled: !manager.strengthActionPending)
                .disabled(manager.strengthActionPending)
            } else if let started = snapshot.setEffortStartedAt, !snapshot.isResting {
                Text(started, style: .timer)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WatchTheme.liveStrengthReps)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 44)
                if motionEnabled, snapshot.targetKindRaw == "reps", snapshot.inputMode != .iPhone,
                   snapshot.isEmbeddedRunningInterval != true, !snapshot.currentExerciseComplete {
                    WatchRepCounterButton(snapshot: snapshot, compact: true)
                }
            }
            WatchMotionCompleteSetButton(snapshot: snapshot) {
                if canStart {
                    // Start is the next step; done stays within reach.
                    Image(systemName: completeIcon)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(WatchTheme.liveStrengthReps)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .background(WatchTheme.liveStrengthReps.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                } else {
                    filled(completeTitle, icon: completeIcon, color: WatchTheme.liveAction)
                }
            }
            .disabled(manager.strengthActionPending)
            .accessibilityLabel(completeTitle)
        }
        .buttonStyle(.plain)
        .opacity(manager.strengthActionPending ? 0.6 : 1)
    }

    private func filled(_ title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
    }

    private var completeIcon: String {
        manager.strengthActionPending ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill"
    }

    private var completeTitle: String {
        if manager.strengthActionPending { return tr("Syncing…", "Synkroniserer…") }
        if motionEnabled && snapshot.motionRepSetSupported { return tr("Review set", "Kontroller sett") }
        if snapshot.isEmbeddedRunningInterval == true { return tr("Finish running phase", "Avslutt løpedel") }
        if snapshot.setCount > 0 && snapshot.setIndex + 1 >= snapshot.setCount {
            return tr("Complete exercise", "Fullfør øvelse")
        }
        return tr("Complete set", "Fullfør sett")
    }

    private static func clock(_ seconds: Int) -> String {
        let total = max(seconds, 0)
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60) }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
