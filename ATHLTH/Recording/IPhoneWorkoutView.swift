import SwiftUI
import MapKit
import AVFoundation

struct IPhoneWorkoutLiveSplit: Identifiable, Equatable {
    let index: Int
    let seconds: TimeInterval

    var id: Int { index }
}

struct IPhoneWorkoutLiveRouteMetrics: Equatable {
    var splits: [IPhoneWorkoutLiveSplit] = []
    var elevationGainMeters: Double = 0
    var gpsAccuracyMeters: Double?

    static func calculate(
        workout: PhoneWorkout,
        splitMeters: Double
    ) -> IPhoneWorkoutLiveRouteMetrics {
        guard workout.points.count >= 2,
              splitMeters > 0
        else {
            return IPhoneWorkoutLiveRouteMetrics(
                gpsAccuracyMeters:
                    workout.points.last?.accuracy
            )
        }

        let points = workout.points
        let pauses = workout.pauses ?? []
        var distanceMeters: Double = 0
        var movingSeconds: TimeInterval = 0
        var previousSplitSeconds: TimeInterval = 0
        var nextSplitMeters = splitMeters
        var splits: [IPhoneWorkoutLiveSplit] = []

        var altitudeWindow: [Double] = [
            points[0].altitude
        ]
        var previousSmoothedAltitude =
            points[0].altitude
        var elevationGainMeters: Double = 0

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]

            if intersectsPause(
                from: previous.timestamp,
                to: current.timestamp,
                pauses: pauses
            ) {
                altitudeWindow = [
                    current.altitude
                ]
                previousSmoothedAltitude =
                    current.altitude
                continue
            }

            let seconds =
                current.timestamp
                    .timeIntervalSince(
                        previous.timestamp
                    )

            guard seconds > 0,
                  seconds <= 30
            else {
                altitudeWindow = [
                    current.altitude
                ]
                previousSmoothedAltitude =
                    current.altitude
                continue
            }

            let segmentMeters =
                current.location.distance(
                    from:
                        previous.location
                )

            guard segmentMeters >= 0,
                  segmentMeters / seconds <= 12
            else {
                continue
            }

            let distanceBefore =
                distanceMeters
            let secondsBefore =
                movingSeconds

            distanceMeters += segmentMeters
            movingSeconds += seconds

            if segmentMeters > 0 {
                while distanceMeters >=
                        nextSplitMeters {
                    let fraction =
                        min(
                            max(
                                (
                                    nextSplitMeters -
                                    distanceBefore
                                ) /
                                segmentMeters,
                                0
                            ),
                            1
                        )

                    let crossingSeconds =
                        secondsBefore +
                        seconds * fraction
                    let splitSeconds =
                        max(
                            crossingSeconds -
                            previousSplitSeconds,
                            0
                        )

                    splits.append(
                        IPhoneWorkoutLiveSplit(
                            index:
                                splits.count + 1,
                            seconds:
                                splitSeconds
                        )
                    )

                    previousSplitSeconds =
                        crossingSeconds
                    nextSplitMeters +=
                        splitMeters
                }
            }

            altitudeWindow.append(
                current.altitude
            )
            if altitudeWindow.count > 5 {
                altitudeWindow.removeFirst(
                    altitudeWindow.count - 5
                )
            }

            let smoothedAltitude =
                altitudeWindow.reduce(0, +) /
                Double(altitudeWindow.count)
            let altitudeDelta =
                smoothedAltitude -
                previousSmoothedAltitude

            // A small dead-band prevents ordinary GPS altitude
            // noise from becoming fake climbing. Larger jumps are
            // also ignored because they are normally bad samples.
            if altitudeDelta >= 0.75,
               altitudeDelta <= 12 {
                elevationGainMeters +=
                    altitudeDelta
            }

            previousSmoothedAltitude =
                smoothedAltitude
        }

        return IPhoneWorkoutLiveRouteMetrics(
            splits: splits,
            elevationGainMeters:
                elevationGainMeters,
            gpsAccuracyMeters:
                points.last?.accuracy
        )
    }

    private static func intersectsPause(
        from start: Date,
        to end: Date,
        pauses: [PhoneWorkoutPauseInterval]
    ) -> Bool {
        pauses.contains { pause in
            let pauseEnd =
                pause.endedAt ??
                .distantFuture

            return pause.startedAt < end &&
                pauseEnd > start
        }
    }
}

private struct IPhoneWorkoutLiveMetricsPanel: View {
    let workout: PhoneWorkout
    let isMetric: Bool
    let simpleMode: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var simpleHeroSize = 54.0

    @State private var routeMetrics =
        IPhoneWorkoutLiveRouteMetrics()

    private var splitMeters: Double {
        isMetric ? 1_000 : 1_609.344
    }

    var body: some View {
        TimelineView(
            .periodic(
                from: .now,
                by: 1
            )
        ) { context in
            let elapsed =
                workout.elapsed(
                    at: context.date
                )
            let distance =
                workout.distanceMeters /
                splitMeters
            let isIndoor = ATHLTHPhoneRunEnvironmentPolicy.isIndoor(workout.runEnvironment)
            let isTreadmill = workout.runEnvironment == .treadmill &&
                workout.indoorVenue != .indoorRunning
            // Neither type of indoor running may reuse GPS pace. Indoor
            // tracks have no belt-speed source; never imply measured pace.
            let paceSeconds = isIndoor
                ? (isTreadmill
                    ? workout.treadmillSpeedKilometersPerHour.flatMap {
                        $0 > 0 ? 3_600 / $0 : nil
                    } : nil)
                : workout.currentPaceSecondsPerKilometer
            let currentPace = paceSeconds.map { isMetric ? $0 : $0 * 1.609344 }
            let measuredAveragePace = ATHLTHRunningPace.average(
                elapsedSeconds: elapsed, distanceMeters: workout.distanceMeters
            ).map { isMetric ? $0 : $0 * 1.609344 }
            // Manual belt speed is clearly a user-entered target, not GPS.
            let displayedPace = currentPace

            if simpleMode && workout.walking {
                simpleWalkingReferencePanel(distance: distance, elapsed: elapsed,
                    averagePace: measuredAveragePace, at: context.date)
            } else if simpleMode {
                simpleMetricsPanel(
                    distance: distance,
                    elapsed: elapsed,
                    currentPace: displayedPace,
                    averagePace: measuredAveragePace,
                    isIndoor: isIndoor,
                    isTreadmill: isTreadmill,
                    at: context.date
                )
            } else if workout.walking {
                walkingMetricsPanel(
                    distance: distance,
                    elapsed: elapsed,
                    averagePace: measuredAveragePace,
                    at: context.date
                )
            } else {
            VStack(spacing: 0) {
                let hierarchy = ATHLTHPhoneLiveHierarchyResolver.resolve(
                    kind: .running
                )

                heroMetric(
                    title: hierarchy.primary == .pace
                        ? ATHLTHLocalization.choose(
                            english: isTreadmill ? "BELT PACE" : "CURRENT PACE",
                            norwegian: isTreadmill ? "MØLLETEMPO" : "TEMPO NÅ"
                          )
                        : ATHLTHLocalization.choose(
                            english: "DISTANCE", norwegian: "DISTANSE"
                          ),
                    value: hierarchy.primary == .pace
                        ? paceValue(displayedPace)
                        : String(format: "%.2f", distance),
                    unit: hierarchy.primary == .pace
                        ? (isMetric ? "/km" : "/mi")
                        : (isMetric ? "km" : "mi")
                )

                Divider()
                    .opacity(0.42)
                    .padding(.horizontal, 15)

                HStack(spacing: 0) {
                    focusedMetric(
                        title: ATHLTHLocalization.choose(
                            english: "DISTANCE", norwegian: "DISTANSE"
                        ),
                        value: String(format: "%.2f", distance),
                        unit: isMetric ? "km" : "mi"
                    )

                    focusedDivider

                    focusedMetric(
                        title: ATHLTHLocalization.choose(
                            english: "ELAPSED TIME", norwegian: "ØKTTID"
                        ),
                        value: elapsedText(elapsed),
                        unit: nil
                    )
                }

                Divider()
                    .opacity(0.42)
                    .padding(.horizontal, 15)
                HStack(spacing: 0) {
                    focusedMetric(
                        title: ATHLTHLocalization.choose(
                            english: "WORKOUT AVERAGE PACE",
                            norwegian: "SNITTEMPO ØKTEN"),
                        value: paceValue(measuredAveragePace),
                        unit: isMetric ? "/km" : "/mi"
                    )
                    focusedDivider
                    focusedMetric(
                        title: ATHLTHLocalization.choose(
                            english: "PACE SOURCE",
                            norwegian: "TEMPOKILDE"),
                        value: isTreadmill
                            ? ATHLTHLocalization.choose(
                                english: "Belt", norwegian: "Mølle")
                            : isIndoor
                                ? ATHLTHLocalization.choose(
                                    english: "Indoor", norwegian: "Inne")
                                : "GPS",
                        unit: nil
                    )
                }

                if isTreadmill {
                    Divider()
                        .opacity(0.42)
                        .padding(.horizontal, 15)

                    HStack(spacing: 12) {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "TREADMILL INCLINE",
                                norwegian: "STIGNING PÅ TREDEMØLLE"
                            ),
                            systemImage: "arrow.up.right"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        Spacer(minLength: 0)

                        Text(String(
                            format: "%.1f%%",
                            workout.treadmillInclinePercent ?? 0
                        ))
                        .font(.title3.monospacedDigit().weight(.bold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }

                stepFooter(at: context.date)
            }
            .background(
                Color.white.opacity(0.97),
                in:
                    RoundedRectangle(
                        cornerRadius: 28,
                        style: .continuous
                    )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 28,
                    style: .continuous
                )
                .stroke(
                    Color.black.opacity(0.045),
                    lineWidth: 0.8
                )
            }
            .shadow(
                color:
                    ATHLTHTheme.accentDeep
                        .opacity(0.07),
                radius: 16,
                y: 6
            )
            }
        }
    }

    /// Simple is a presentation of the same clock and recorded distance.
    /// Keep the structured-step footer and every recording control intact.
    private func simpleMetricsPanel(
        distance: Double,
        elapsed: TimeInterval,
        currentPace: Double?,
        averagePace: Double?,
        isIndoor: Bool,
        isTreadmill: Bool,
        at date: Date
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(ATHLTHLocalization.choose(
                english: "YOUR WORKOUT", norwegian: "DIN TRENINGSØKT"),
                systemImage: workout.walking ? "figure.walk" : "figure.run")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
            Text(ATHLTHLocalization.choose(
                english: "Active time", norwegian: "Aktiv tid"))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(elapsedText(elapsed))
                .font(.system(size: simpleHeroSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Active time", norwegian: "Aktiv tid"))
                .accessibilityValue(elapsedText(elapsed))
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    simpleDistanceMetric(distance)
                    simplePaceMetric(current: currentPace, average: averagePace,
                                     isIndoor: isIndoor, isTreadmill: isTreadmill)
                }
                VStack(alignment: .leading, spacing: 14) {
                    simpleDistanceMetric(distance)
                    simplePaceMetric(current: currentPace, average: averagePace,
                                     isIndoor: isIndoor, isTreadmill: isTreadmill)
                }
            }
            stepFooter(at: date)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
        .transaction { $0.animation = nil }
        .accessibilityIdentifier("athlth-simple-live-endurance")
    }

    private func simpleWalkingReferencePanel(
        distance: Double, elapsed: TimeInterval, averagePace: Double?, at date: Date
    ) -> some View {
        let gold = ATHLTHTrainDesign.bronze
        return VStack(alignment: .leading, spacing: 12) {
            Label(ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur"),
                  systemImage: "figure.walk")
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(gold.opacity(0.25), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text(elapsedText(elapsed))
                        .font(.system(size: simpleHeroSize, weight: .bold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    Text(ATHLTHLocalization.choose(english: "Active time", norwegian: "Aktiv tid"))
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(gold.opacity(0.15), in: Capsule())
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.horizontal, 18)
            }
            .frame(width: 220, height: 190)
            .frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 8) {
                simpleDistanceMetric(distance)
                    .padding(12).athlthPlanCard(radius: 14)
                simplePaceMetric(current: nil, average: averagePace,
                                 isIndoor: false, isTreadmill: false)
                    .padding(12).athlthPlanCard(radius: 14)
            }
            stepFooter(at: date)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
        .transaction { $0.animation = nil }
        .accessibilityIdentifier("athlth-simple-live-endurance")
    }

    private func simpleDistanceMetric(_ distance: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(String(format: "%.2f", distance) + (isMetric ? " km" : " mi"))
                .font(.title.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func simplePaceMetric(
        current: Double?, average: Double?, isIndoor: Bool, isTreadmill: Bool
    ) -> some View {
        let value = workout.walking ? average : current
        let title = workout.walking
            ? ATHLTHLocalization.choose(english: "Average pace", norwegian: "Snittempo")
            : isTreadmill
                ? ATHLTHLocalization.choose(english: "Belt pace", norwegian: "Mølletempo")
                : ATHLTHLocalization.choose(english: "Current pace", norwegian: "Tempo nå")
        return VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(paceValue(value) + (value == nil ? "" : (isMetric ? " /km" : " /mi")))
                .font(.title.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: true, vertical: false)
            if !workout.walking, let average {
                Text(ATHLTHLocalization.choose(english: "Avg.", norwegian: "Snitt") +
                     " " + paceValue(average) + (isMetric ? " /km" : " /mi"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            if isIndoor && !isTreadmill && !workout.walking {
                Text(ATHLTHLocalization.choose(
                    english: "Pace unavailable indoors", norwegian: "Tempo ikke tilgjengelig innendørs"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The existing detailed walking layout remains available in Advanced.
    private func walkingMetricsPanel(
        distance: Double,
        elapsed: TimeInterval,
        averagePace: Double?,
        at date: Date
    ) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Label(ATHLTHLocalization.choose(
                    english: "WALK IN PROGRESS", norwegian: "GÅTUR PÅGÅR"
                ), systemImage: "figure.walk")
                    .font(.caption.weight(.semibold))
                    .tracking(1)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                Spacer()
                Circle().fill(ATHLTHTheme.accentDeep).frame(width: 7, height: 7)
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(ATHLTHLocalization.choose(
                        english: "DISTANCE", norwegian: "DISTANSE"
                    ))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.2f", distance))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(isMetric ? "km" : "mi")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(Color.black.opacity(0.08))
                    .frame(width: 1, height: 97)

                VStack(alignment: .leading, spacing: 7) {
                    Text(ATHLTHLocalization.choose(
                        english: "ACTIVE TIME", norwegian: "AKTIV TID"
                    ))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(elapsedText(elapsed))
                        .font(.system(size: 38, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.65)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().opacity(0.55)

            HStack(spacing: 8) {
                Image(systemName: "speedometer")
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                Text(ATHLTHLocalization.choose(
                    english: "Average pace", norwegian: "Snittempo"
                ))
                Spacer(minLength: 8)
                Text(paceValue(averagePace) + (isMetric ? " /km" : " /mi"))
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .font(.subheadline)

            stepFooter(at: date)
        }
        .foregroundStyle(ATHLTHTheme.primaryText)
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 23)
        .transaction { $0.animation = nil }
    }

    private func nextStepPreview(_ step: WatchRunningWorkoutStep,
                                 position: ATHLTHRunningIntervalPosition?) -> String {
        let label: String
        if let position, !position.isRecovery {
            label = ATHLTHLocalization.choose(english: "Next interval", norwegian: "Neste drag") +
                " \(position.ordinal) / \(position.total)"
        } else {
            label = ATHLTHLocalization.choose(english: "Next", norwegian: "Neste")
        }
        return label + " · " + step.title
    }

    /// One compact, stable footer inside the main metric card; never show
    /// the previous 242-point circular step card above workout metrics.
    @ViewBuilder
    private func stepFooter(at date: Date) -> some View {
        if let plan = workout.structuredRunningWorkout,
           let index = workout.structuredStepIndex,
           plan.steps.indices.contains(index),
           workout.structuredWorkoutComplete != true {
            let step = plan.steps[index]
            let interval = ATHLTHRunningIntervalPosition.resolve(
                steps: plan.steps, currentIndex: index
            )
            let remainingTime = step.durationSeconds.map { target in
                max(0, target - max(0,
                    workout.elapsed(at: date) -
                        (workout.structuredStepStartElapsedTime ?? 0)
                ))
            }
            let elapsed = max(0, workout.elapsed(at: date) -
                (workout.structuredStepStartElapsedTime ?? 0))
            let remainingMeters = step.distanceMeters.map { target in
                max(0, target - max(0,
                    workout.distanceMeters -
                        (workout.structuredStepStartDistanceMeters ?? 0)
                ))
            }
            VStack(alignment: .leading, spacing: 8) {
                Divider().opacity(0.45)
                HStack(alignment: .center, spacing: 13) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.phase == "free"
                            ? (workout.walking
                                ? ATHLTHLocalization.choose(english: "Free walking", norwegian: "Fri gange")
                                : ATHLTHLocalization.choose(english: "Free running", norwegian: "Fri løping"))
                            : step.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.78)
                        if let interval, !interval.isRecovery {
                            Text(ATHLTHLocalization.choose(english: "Interval", norwegian: "Drag") +
                                 " \(interval.ordinal) / \(interval.total)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                        if plan.steps.indices.contains(index + 1) {
                            let next = plan.steps[index + 1]
                            let nextPosition = interval?.isRecovery == true
                                ? ATHLTHRunningIntervalPosition.resolve(steps: plan.steps, currentIndex: index + 1)
                                : nil
                            Text(nextStepPreview(next, position: nextPosition))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTrainDesign.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 5)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(step.measure == .open
                             ? ATHLTHLocalization.choose(
                                english: "ELAPSED", norwegian: "MEDGÅTT")
                             : ATHLTHLocalization.choose(
                                english: "REMAINING", norwegian: "GJENSTÅR"))
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                        if let remainingTime, step.measure == .time {
                            Text(ATHLTHRunStepCountdown.display(remainingTime))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        } else if let remainingMeters, step.measure == .distance {
                            Text(String(format: "%.0f m", ceil(remainingMeters)))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        } else {
                            Text(ATHLTHRunStepCountdown.display(floor(elapsed)))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.73)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .background(
                    ATHLTHTrainDesign.paleGold.opacity(0.32),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .padding(.horizontal, workout.walking ? 0 : 15)
                .padding(.bottom, workout.walking ? 0 : 14)
            }
        }
    }

    private func heroMetric(
        title: String,
        value: String,
        unit: String?
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 7
        ) {
            Text(title)
                .font(
                    .system(
                        size: 12,
                        weight: .bold
                    )
                )
                .tracking(1.5)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

            HStack(
                alignment: .lastTextBaseline,
                spacing: 5
            ) {
                Text(value)
                    .font(
                        .system(
                            size: 74,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .minimumScaleFactor(0.62)
                    .lineLimit(1)

                if let unit {
                    Text(unit)
                        .font(
                            .title3
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                }
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: 172,
            alignment: .leading
        )
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func focusedMetric(
        title: String,
        value: String,
        unit: String?
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 5
        ) {
            Text(title)
                .font(
                    .system(
                        size: 10,
                        weight: .bold
                    )
                )
                .tracking(1.05)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

            HStack(
                alignment: .lastTextBaseline,
                spacing: 3
            ) {
                Text(value)
                    .font(
                        .system(
                            size: 35,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .minimumScaleFactor(0.56)
                    .lineLimit(1)

                if let unit {
                    Text(unit)
                        .font(
                            .caption
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                }
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: 105,
            alignment: .leading
        )
        .padding(.horizontal, 12)
    }

    private var focusedDivider: some View {
        Rectangle()
            .fill(
                Color.black.opacity(0.055)
            )
            .frame(
                width: 0.7,
                height: 94
            )
    }








    private func paceValue(
        _ seconds: TimeInterval?
    ) -> String {
        guard let seconds,
              seconds.isFinite,
              seconds > 0
        else {
            return "—"
        }

        let rounded =
            Int(seconds.rounded())
        return String(
            format:
                "%d:%02d",
            rounded / 60,
            rounded % 60
        )
    }

    private func elapsedText(
        _ seconds: TimeInterval
    ) -> String {
        let total =
            max(
                Int(seconds.rounded()),
                0
            )
        let hours = total / 3600
        let minutes =
            (total % 3600) / 60
        let remainder =
            total % 60

        if hours > 0 {
            return String(
                format:
                    "%d:%02d:%02d",
                hours,
                minutes,
                remainder
            )
        }

        return String(
            format:
                "%02d:%02d",
            minutes,
            remainder
        )
    }
}

/// Isolated live interval card keeps the heavyweight SwiftUI timeline
/// metadata out of the already-large iPhone workout screen view tree.
private struct IPhoneStructuredStepCard: View {
    @EnvironmentObject private var recorder: IPhoneWorkoutStore
    let workout: PhoneWorkout
    let step: WatchRunningWorkoutStep

    var body: some View {
        if step.phase == "free" {
            freeRunningStageCard
        } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(ATHLTHLocalization.choose(
                                english: "WORKOUT STEP", norwegian: "ØKTSTEG"
                            ))
                            .font(.caption.weight(.bold))
                            .tracking(1.4)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            TimelineView(
                                .periodic(
                                    from: .now,
                                    by: 1
                                )
                            ) { context in
                                let progress =
                                    recorder
                                        .currentStructuredStepProgress(
                                            at:
                                                context.date
                                        )

                                VStack(
                                    alignment: .leading,
                                    spacing: 8
                                ) {
                                    HStack {
                                        Text(step.title)
                                            .font(.headline)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)

                                        Spacer()

                                        if let active =
                                            recorder.active,
                                           let plan =
                                            active
                                                .structuredRunningWorkout {
                                            if plan.steps.count > 1 {
                                                Text(ATHLTHLocalization.choose(
                                                    english: "Step", norwegian: "Steg"
                                                ) + " \((active.structuredStepIndex ?? 0) + 1) / \(plan.steps.count)")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }

                                    Text("DENNE DELEN")
                                        .font(.caption2.weight(.semibold))
                                    ProgressView(value: step.measure == .open ? 0 : progress)
                                        .tint(ATHLTHTheme.accent)
                                        .opacity(step.measure == .open ? 0.3 : 1)
                                    if let plan = workout.structuredRunningWorkout {
                                        Text("HELE ØKTEN")
                                            .font(.caption2.weight(.semibold))
                                        ProgressView(value:
                                            ATHLTHRunningStepEngine.overallProgress(
                                                steps: plan.steps,
                                                index: workout.structuredStepIndex ?? 0,
                                                currentStepProgress: progress
                                            )
                                        )
                                        .tint(ATHLTHTheme.accentDeep)
                                    }

                                    if workout.awaitingMainStart == true {
                                        Label(ATHLTHLocalization.choose(
                                            english: "Ready for main section",
                                            norwegian: "Klar for hoveddel"
                                        ), systemImage: "figure.run.circle.fill")
                                            .font(.title3.weight(.bold))
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    } else {
                                    ZStack {
                                        Circle()
                                            .stroke(ATHLTHTheme.accent.opacity(0.14),
                                                    lineWidth: 8)
                                        Circle()
                                            .trim(from: 0, to: min(max(progress, 0), 1))
                                            .stroke(ATHLTHTheme.accentDeep,
                                                    style: StrokeStyle(
                                                        lineWidth: 8, lineCap: .round))
                                            .rotationEffect(.degrees(-90))

                                        VStack(spacing: 6) {
                                            Text(structuredRemainingText(
                                                step: step, workout: workout,
                                                date: context.date
                                            ))
                                            .font(.system(
                                                size: 57, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .minimumScaleFactor(0.45)
                                            .lineLimit(1)
                                            .contentTransition(.numericText(countsDown: true))
                                            Text(ATHLTHLocalization.choose(
                                                english: step.measure == .open ? "ELAPSED" : "REMAINING",
                                                norwegian: step.measure == .open ? "MEDGÅTT" : "GJENSTÅR"))
                                                .font(.caption2.weight(.bold))
                                                .tracking(1.5)
                                        }
                                        .padding(.horizontal, 16)
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                    }
                                    .frame(width: 242, height: 242)
                                    .frame(maxWidth: .infinity)

                                    }

                                    if let pace = step.targetPaceMinSecondsPerKilometer,
                                       pace.isFinite, pace > 0 {
                                        Label(String(format: "%.1f km/t · %d:%02d /km",
                                            3_600 / pace, Int(pace) / 60, Int(pace) % 60),
                                            systemImage: "speedometer")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    if let incline = step.targetTreadmillInclinePercent,
                                       incline.isFinite {
                                        Label(String(format: "%.1f %% mål stigning", incline),
                                              systemImage: "mountain.2")
                                            .font(.subheadline.weight(.medium))
                                    }
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(ATHLTHLocalization.choose(
                                                english: "PACE", norwegian: "TEMPO"
                                            ))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            if let pace = workout.currentPaceSecondsPerKilometer,
                                               pace.isFinite, pace > 0 {
                                                Text(String(format: "%d:%02d /km",
                                                    Int(pace) / 60, Int(pace) % 60))
                                                .font(.headline.monospacedDigit())
                                            } else {
                                                Text("—").font(.headline)
                                            }
                                        }
                                        if let zone = step.targetHeartRateZone {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(ATHLTHLocalization.choose(
                                                    english: "TARGET ZONE", norwegian: "MÅLSONE"
                                                ))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                Text("\(zone)")
                                                    .font(.headline.monospacedDigit())
                                            }
                                        }
                                        Spacer()
                                    }

                                    let effortSeconds = max(
                                        workout.elapsed(at: context.date) -
                                            (workout.structuredStepStartElapsedTime ?? 0), 0
                                    )
                                    let effortMeters = max(
                                        workout.distanceMeters -
                                            (workout.structuredStepStartDistanceMeters ?? 0), 0
                                    )
                                    if let ghostLead = recorder.intervalGhostLiveLeadMeters(at: context.date) ??
                                        ATHLTHIntervalGhostPacer.leadMeters(
                                            step: step,
                                            elapsedSeconds: effortSeconds,
                                            distanceMeters: effortMeters
                                        ) {
                                        let solo = workout.structuredRunningWorkout?.soloGhostRace == true
                                        Label(
                                            (solo ? "Ghost Race" : ATHLTHLocalization.choose(
                                                english: "Interval Ghost",
                                                norwegian: "Intervall-Ghost"
                                            )) + " · \(Int(abs(ghostLead).rounded())) m " +
                                            ATHLTHLocalization.choose(
                                                english: ghostLead >= 0 ? "ahead" : "behind",
                                                norwegian: ghostLead >= 0 ? "foran" : "bak"
                                            ),
                                            systemImage: "figure.run.circle"
                                        )
                                        .font(.subheadline.weight(.semibold))
                                        if solo, let pace = step.ghostPaceSecondsPerKilometer,
                                           let gap = ATHLTHSoloGhostComparison.timeGap(leadMeters: ghostLead, pace: pace) {
                                            Text("\(Int(abs(gap).rounded())) sek \(gap >= 0 ? "foran" : "bak") · Ghost \(GhostTargetPaceFormatter.text(secondsPerKilometer: pace))/km")
                                                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                        }
                                    }

                                    HStack(spacing: 8) {
                                        if let next = recorder.nextStructuredStep {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "Next", norwegian: "Neste"
                                                ) + ": \(next.title)",
                                                systemImage: "arrow.right.circle"
                                            )
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(2)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .frame(height: 42, alignment: .leading)
                                }
                            }
                        }
        .padding(17)
        .frame(maxWidth: .infinity)
        .athlthPlanCard(radius: 21)
        }
    }

    /// Interval selection does not replace an already-running free segment:
    /// show the real elapsed time and distance until Start interval is tapped.
    private var freeRunningStageCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 10) {
                    Image(systemName: "figure.run")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(width: 44, height: 44)
                        .background(ATHLTHTrainDesign.paleGold.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "FREE RUNNING", norwegian: "FRI LØPING"
                        ))
                        .font(.caption2.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        Text(ATHLTHLocalization.choose(
                            english: "Recording continues", norwegian: "Registreringen fortsetter"
                        ))
                        .font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }

                HStack(alignment: .firstTextBaseline, spacing: 13) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "TIME SO FAR", norwegian: "TID SÅ LANGT"
                        ))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        Text(ATHLTHRunStepCountdown.display(
                            max(workout.elapsed(at: context.date), 0)
                        ))
                        .font(.system(size: 31, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "DISTANCE SO FAR", norwegian: "DISTANSE SÅ LANGT"
                        ))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        Text(String(format: "%.2f km", workout.distanceMeters / 1000))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                    }
                }

                if let next = recorder.nextStructuredStep {
                    Divider().opacity(0.6)
                    Label(ATHLTHLocalization.choose(
                        english: "Ready when you are: ", norwegian: "Klar når du er: "
                    ) + next.title, systemImage: "arrow.right.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .lineLimit(2)
                    Text(ATHLTHLocalization.choose(
                        english: "Start the next part with the button below. All running up to that moment is included in the summary.",
                        norwegian: "Start neste del med knappen nedenfor. All løping fram til da blir med i sammendraget."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(19)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard(radius: 21)
            .transaction { $0.animation = nil }
        }
    }

    private func routeDistanceText(
        _ meters: Double
    ) -> String {
        if meters >= 1_000 {
            return String(
                format: "%.1f km",
                meters / 1_000
            )
        }

        return "\(Int(meters.rounded())) m"
    }

    private func structuredRemainingText(
        step: WatchRunningWorkoutStep,
        workout: PhoneWorkout,
        date: Date
    ) -> String {
        switch step.measure {
        case .time:
            guard let target =
                step.durationSeconds
            else {
                return ATHLTHLocalization.choose(english: "Open step", norwegian: "Åpent steg")
            }

            let used =
                max(
                    workout.elapsed(at: date) -
                        (
                            workout
                                .structuredStepStartElapsedTime ??
                            0
                        ),
                    0
                )
            let remaining =
                max(target - used, 0)

            return
                ATHLTHRunStepCountdown.display(remaining)

        case .distance:
            guard let target =
                step.distanceMeters
            else {
                return ATHLTHLocalization.choose(english: "Open step", norwegian: "Åpent steg")
            }

            let used =
                max(
                    workout.distanceMeters -
                        (
                            workout
                                .structuredStepStartDistanceMeters ??
                            0
                        ),
                    0
                )

            return routeDistanceText(
                max(target - used, 0)
            ) + " remaining"

        case .open:
            let elapsed = max(workout.elapsed(at: date) -
                (workout.structuredStepStartElapsedTime ?? 0), 0)
            return ATHLTHRunStepCountdown.display(elapsed)
        }
    }


}

struct IPhoneWorkoutView: View {
    @EnvironmentObject private var recorder: IPhoneWorkoutStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var pets: ATHLTHPetStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var socialCompanion =
        SocialWorkoutCompanionStore()
    @State private var confirmFinish = false
    @State private var showingSpotifyControls = false
    @State private var followMe = true
    @State private var showingTreadmillInclineEditor = false
    @State private var showingLiveAudioCoach = false
    @State private var showingAIConversation = false
    @State private var showingTreadmillSpeedEditor = false
    @State private var completedTreadmillSpeedWorkout: PhoneWorkout?
    @State private var addRunningWorkoutID: UUID?
    @State private var showingWorkoutOverview = false
    @State private var showingManualEnvironmentChoice = false
    @State private var showingAutomaticIndoorSuggestion = false
    @State private var treadmillInclineDraft = 0.0
    @State private var treadmillInclineEditingWorkoutID:
        UUID?
    @State private var routeCamera:
        MapCameraPosition = .automatic
    @State private var routeDisplayProjection = ATHLTHLiveRouteDisplayProjection()

    @ViewBuilder
    private func liveDurationAdjustment(_ workout: PhoneWorkout, at now: Date) -> some View {
        if workout.resumedAt != nil, workout.awaitingMainStart != true,
           workout.structuredWorkoutComplete != true,
           let index = workout.structuredStepIndex, let plan = workout.structuredRunningWorkout,
           plan.steps.indices.contains(index), plan.steps[index].measure == .time,
           let duration = plan.steps[index].durationSeconds {
            let step = plan.steps[index]
            let elapsed = max(0, workout.elapsed(at: now) - (workout.structuredStepStartElapsedTime ?? 0))
            let canExtend = ATHLTHLiveStepDurationAdjustment.adjustedDuration(
                original: duration, elapsed: elapsed, delta: 30,
                phase: step.phase, countdownProtected: false) != nil
            let canShorten = ATHLTHLiveStepDurationAdjustment.adjustedDuration(
                original: duration, elapsed: elapsed, delta: -30,
                phase: step.phase, countdownProtected: false) != nil
            if canExtend || canShorten {
                VStack(alignment: .leading, spacing: 8) {
                    Text(ATHLTHLocalization.choose(english: "Adjust current step", norwegian: "Juster pågående deløkt"))
                        .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(
                        english: "Only this workout changes. Recorded time and distance are kept.",
                        norwegian: "Gjelder kun denne økten. Registrert tid og distanse beholdes."))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button {
                            _ = recorder.adjustCurrentTimedStep(workoutID: workout.id, stepID: step.id, seconds: -30)
                        } label: {
                            Label("30 s", systemImage: "minus.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(!canShorten)
                        Button {
                            _ = recorder.adjustCurrentTimedStep(workoutID: workout.id, stepID: step.id, seconds: 30)
                        } label: {
                            Label("30 s", systemImage: "plus.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(!canExtend)
                    }
                    .buttonStyle(.bordered)
                    .tint(ATHLTHPlanDesign.accentInk)
                }
                .padding(12)
                .athlthPlanCard(radius: 16)
                .accessibilityIdentifier("athlth-phone-live-duration-adjustment")
            }
        }
    }

    private func runningPulseZones(
        for workout: PhoneWorkout, at now: Date
    ) -> some View {
        let activeStep: WatchRunningWorkoutStep? = {
            guard let plan = workout.structuredRunningWorkout,
                  let index = workout.structuredStepIndex,
                  plan.steps.indices.contains(index)
            else { return nil }
            return plan.steps[index]
        }()
        // Only measurements collected by this specific native workout count.
        let freshPulse = recorder.freshWorkoutHeartRate(at: now)
        let maximum = workout.structuredRunningWorkout?.heartRateZoneMaximumBPM ??
            ATHLTHHeartRateZones.resolvedMaximumBPM(
                configured: session.onboardingProfile?.maximumHeartRateBPM,
                dateOfBirth: session.onboardingProfile?.dateOfBirth,
                now: now,
                usesFemaleEstimate: session.onboardingProfile?.healthSex == .female
            )
        return ATHLTHRunningPulseZoneGauge(
            heartRateBPM: freshPulse,
            maximumHeartRateBPM: maximum,
            targetHeartRateZone: activeStep?.targetHeartRateZone,
            targetMinimumBPM: nil,
            targetMaximumBPM: nil,
            targetPercentMin: activeStep?.targetHeartRatePercentMin,
            targetPercentMax: activeStep?.targetHeartRatePercentMax
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if let workout = recorder.active {
                    VStack(
                        alignment: .leading,
                        spacing: 13
                    ) {
                        premiumWorkoutHeader(workout)
                        TrainTogetherStatusStrip()
                        if workout.sharedCardioHoldAtBoundaries == true,
                           let user = recorder.recordingAccountID {
                            Button {
                                if let room = social.recordingWorkoutSessionID,
                                   let context = SharedWorkoutActionContext.current(social: social, sessionID: room) {
                                    // First restore local control. Best-effort cancellation
                                    // affects only the exact shared interval request.
                                    Task {
                                        guard let actions = try? await SharedWorkoutActionAPI.load(context),
                                              social.currentUserID == user,
                                              social.recordingWorkoutSessionID == room,
                                              recorder.active?.id == workout.id,
                                              recorder.active?.sharedCardioHoldAtBoundaries != true,
                                              let clock = actions.first(where: { $0.isClock && $0.payload.cardioBoundary != nil && ["pending","accepted"].contains($0.status) })
                                        else { return }
                                        SharedWorkoutClockExit.record(clock.id, context: context)
                                        let status = clock.status == "pending" && clock.recipientID == user ? "declined" : "cancelled"
                                        try? await SharedWorkoutActionAPI.respond(context, action: clock, status: status)
                                    }
                                }
                                _ = recorder.setSharedCardioWaiting(false, workoutID: workout.id, userID: user)
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Return to own interval plan", norwegian: "Tilbake til egen intervallplan"), systemImage: "link.badge.minus")
                                    .font(.caption.weight(.medium))
                            }.buttonStyle(.bordered).tint(ATHLTHTrainTogetherDesign.accent)
                        }

                        IPhoneWorkoutLiveMetricsPanel(
                            workout: workout,
                            isMetric:
                                settings
                                    .measurementPreference ==
                                .metric,
                            simpleMode: usesSimplePresentation(workout)
                        )
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)

                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            liveDurationAdjustment(workout, at: tick.date)
                        }

                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            runningPulseZones(
                                for: workout, at: context.date
                            )
                            .frame(maxWidth: 720)
                            .frame(maxWidth: .infinity)
                        }

                        if let message =
                            recorder.message,
                           !message.isEmpty {
                            compactStatusMessage(
                                message
                            )
                        }
                    }
                    .listRowInsets(
                        EdgeInsets(
                            top: 10,
                            leading: 14,
                            bottom: 6,
                            trailing: 14
                        )
                    )
                    .listRowBackground(
                        Color.clear
                    )
                    .listRowSeparator(
                        .hidden
                    )

                    if let ghostTitle = workout.ghostRaceTitle {
                        Section {
                            ATHLTHGhostLiveComparisonTable(
                                name: ghostTitle,
                                distanceMeters: workout.distanceMeters,
                                signedLeadMeters: workout.ghostDistanceDeltaMeters,
                                timeGapSeconds: workout.ghostTimeDeltaSeconds
                            )
                            if realtime.selectedLiveGhostSessionID != nil {
                                liveGhostConnectionLabel
                            }
                            Button {
                                recorder.disableGhostDuringWorkout()
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Turn off Ghost Race",
                                        norwegian: "Slå av Ghost Race"
                                    ), systemImage: "eye.slash"
                                )
                                .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        } header: {
                            Text("Ghost")
                        }
                    }

                    if workout.plannedRouteTitle != nil {
                        Section("Route Guardian") {
                            HStack {
                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    Text(
                                        workout
                                            .plannedRouteTitle ??
                                        "Route"
                                    )
                                    .font(
                                        .headline
                                    )

                                    if let remaining =
                                        workout
                                            .routeRemainingMeters {
                                        Text(
                                            routeDistanceText(
                                                remaining
                                            ) +
                                            " remaining"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(
                                            .secondary
                                        )
                                    }
                                }

                                Spacer()

                                if let progress =
                                    workout
                                        .routeProgressPercent {
                                    Text(
                                        "\(Int(progress.rounded()))%"
                                    )
                                    .font(
                                        .title3
                                            .weight(.bold)
                                    )
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        ATHLTHTheme.vitality
                                    )
                                }
                            }

                            if let progress =
                                workout
                                    .routeProgressPercent {
                                ProgressView(
                                    value:
                                        min(
                                            max(
                                                progress,
                                                0
                                            ),
                                            100
                                        ),
                                    total: 100
                                )
                                .tint(
                                    ATHLTHTheme.vitality
                                )
                            }

                            if let deviation =
                                workout
                                    .routeDeviationMeters {
                                let threshold =
                                    workout
                                        .routeAlertConfiguration?
                                        .deviationMeters ??
                                    80
                                Label(
                                    deviation > threshold
                                        ? "\(Int(deviation.rounded())) m off route"
                                        : "On route",
                                    systemImage:
                                        deviation > threshold
                                            ? "exclamationmark.triangle.fill"
                                            : "location.fill"
                                )
                                .foregroundStyle(
                                    deviation > threshold
                                        ? .orange
                                        : ATHLTHTheme
                                            .vitality
                                )
                            }

                            HStack(alignment: .center, spacing: 12) {
                                let cue = recorder.liveRouteNavigationCue
                                Image(systemName: cue?.symbol ?? "arrow.up")
                                    .font(.system(size: 25, weight: .semibold))
                                    .foregroundStyle(
                                        cue?.offRoute == true
                                            ? Color.orange : ATHLTHPlanDesign.accentInk
                                    )
                                    .frame(width: 37)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(ATHLTHLocalization.choose(
                                        english: cue?.offRoute == true
                                            ? "BACK TO ROUTE" : "NEXT TURN",
                                        norwegian: cue?.offRoute == true
                                            ? "TILBAKE TIL RUTEN" : "NESTE SVING"
                                    ))
                                    .font(.caption2.weight(.bold))
                                    .tracking(1.2)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    Text(cue?.text(norwegian: ATHLTHLocalization.isNorwegian)
                                        ?? ATHLTHLocalization.choose(
                                            english: "Follow the highlighted route.",
                                            norwegian: "Følg den markerte ruten videre."
                                        ))
                                        .font(.subheadline.weight(.semibold))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 2)
                                if let meters = cue?.distanceMeters {
                                    Text(meters < 1000
                                        ? String(format: "%.0f m", meters)
                                        : String(format: "%.1f km", meters / 1000))
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                }
                            }
                            .padding(11)
                            .background(
                                ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 15)
                            )

                            if recorder.canRunBackToStart {
                                Button {
                                    recorder.startReturnToRouteStart()
                                } label: {
                                    Label(
                                        ATHLTHLocalization.choose(
                                            english: "Run back to start",
                                            norwegian: "Løp tilbake til start"
                                        ),
                                        systemImage: "arrow.uturn.backward"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(ATHLTHPlanDesign.accentInk)
                            }

                            if let toStart =
                                workout
                                    .routeDistanceToStartMeters,
                               toStart > 250,
                               (
                                    workout
                                        .routeProgressPercent ??
                                    0
                               ) < 3 {
                                Button {
                                    openDirectionsToStart(
                                        workout
                                    )
                                } label: {
                                    Label(
                                        routeDistanceText(
                                            toStart
                                        ) +
                                        " to start · Directions",
                                        systemImage:
                                            "arrow.triangle.turn.up.right.diamond.fill"
                                    )
                                }
                            }
                        }
                    }

                    // Historical and target Ghost races use a fixed route,
                    // not the cloud-based Live Ghost location feed.
                    if let reference = ghostRace.reference,
                       workout.ghostRaceTitle != nil,
                       workout.runEnvironment == .outdoor {
                        ATHLTHGhostRaceLiveCourseMap(
                            reference: reference,
                            comparison: ghostRace.comparison,
                            runnerTrail: workout.points.map {
                                $0.location.coordinate
                            },
                            paused: workout.resumedAt == nil,
                            mapHeight: 300
                        )
                        .listRowInsets(EdgeInsets(
                            top: 8, leading: 14, bottom: 10, trailing: 14
                        ))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    if let liveSession = realtime.currentSession,
                       realtime.isSharingLiveLocation {
                        Section("Live") {
                            NavigationLink {
                                ATHLTHLiveWorkoutMapView(
                                    session: liveSession
                                )
                            } label: {
                                Label(
                                    liveSession.ghostChallengeID == nil
                                        ? "View live workout"
                                        : "View live Ghost Run",
                                    systemImage:
                                        "location.circle.fill"
                                )
                            }

                            Text(
                                liveSession.ghostChallengeID == nil
                                    ? "Your latest position is shared only with the audience selected in Social Privacy."
                                    : "This Ghost Run live position is private to the race participants."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }

                    if workout.runEnvironment == .outdoor &&
                       ghostRace.reference == nil {
                        premiumWorkoutMap(
                            workout
                        )
                        .listRowInsets(
                            EdgeInsets(
                                top: 6,
                                leading: 14,
                                bottom: 8,
                                trailing: 14
                            )
                        )
                        .listRowBackground(
                            Color.clear
                        )
                        .listRowSeparator(
                            .hidden
                        )
                    }
                }
                if recorder.active == nil {
                    premiumHistoryHeader
                        .listRowInsets(
                            EdgeInsets(
                                top: 10,
                                leading: 14,
                                bottom: 4,
                                trailing: 14
                            )
                        )
                        .listRowBackground(
                            Color.clear
                        )
                        .listRowSeparator(
                            .hidden
                        )

                    if let workout = recorder.lastCompletedWorkout,
                       workout.end != nil, usesSimplePresentation(workout) {
                        simpleCompletedWorkoutCard(workout)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else if let workout = recorder.lastCompletedWorkout,
                       workout.measuredActiveCalories != nil || workout.measuredAverageHeartRate != nil || workout.measuredMaximumHeartRate != nil {
                        Section(ATHLTHLocalization.choose(english: "Measured workout metrics", norwegian: "Målte treningsdata")) {
                            HStack {
                                if let value = workout.measuredActiveCalories {
                                    completionMetric(title: "KCAL", value: "\(Int(value.rounded()))")
                                }
                                if let value = workout.measuredAverageHeartRate {
                                    completionMetric(title: ATHLTHLocalization.choose(english: "AVG HR", norwegian: "SNITT PULS"), value: "\(Int(value.rounded())) bpm")
                                }
                                if let value = workout.measuredMaximumHeartRate {
                                    completionMetric(title: ATHLTHLocalization.choose(english: "MAX HR", norwegian: "MAKS PULS"), value: "\(Int(value.rounded())) bpm")
                                }
                            }
                        }
                    }

                    if let completion =
                        recorder.lastRouteCompletion {
                        Section("Route complete") {
                            HStack {
                                completionMetric(
                                    title: "MATCH",
                                    value:
                                        "\(Int(completion.routeMatchPercent.rounded()))%"
                                )
                                completionMetric(
                                    title: "AVG DEV.",
                                    value:
                                        "\(Int(completion.averageDeviationMeters.rounded())) m"
                                )
                                completionMetric(
                                    title: "MAX DEV.",
                                    value:
                                        "\(Int(completion.maxDeviationMeters.rounded())) m"
                                )
                            }

                            if completion.personalBest {
                                Label(
                                    "New personal best",
                                    systemImage:
                                        "trophy.fill"
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .premiumGold
                                )
                            }

                            if let rank =
                                    completion
                                        .leaderboardRank,
                               let fieldSize =
                                    completion
                                        .leaderboardFieldSize {
                                Label(
                                    "Leaderboard #\(rank) of \(fieldSize)",
                                    systemImage:
                                        "list.number"
                                )
                                .font(
                                    .caption
                                        .weight(.semibold)
                                )
                                .foregroundStyle(
                                    ATHLTHTheme.vitality
                                )
                            } else {
                                Label(
                                    completion.leaderboardEligible
                                        ? "Eligible for route leaderboard"
                                        : "Route match was below leaderboard requirements",
                                    systemImage:
                                        completion.leaderboardEligible
                                            ? "checkmark.seal.fill"
                                            : "info.circle"
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    completion.leaderboardEligible
                                        ? ATHLTHTheme.vitality
                                        : .secondary
                                )
                            }
                        }
                    }

                    if let message = recorder.message {
                        Section {
                            Text(message)
                                .font(.footnote)
                        }
                    }

                    Section("Saved iPhone workouts") {
                        ForEach(
                            recorder.history.prefix(20)
                        ) { workout in
                            VStack(
                                alignment: .leading,
                                spacing: 6
                            ) {
                                Text(workout.title)
                                    .font(.headline)
                                Text(
                                    workout.start.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    )
                                )
                                if workout.id == recorder.lastCompletedWorkout?.id, let finishedAt = workout.end {
                                    ATHLTHPostWorkoutFeedbackCard(workoutID: workout.id, finishedAt: finishedAt, startedAt: workout.start)
                                }
                                let result = ATHLTHPhoneWorkoutResultBreakdown(
                                    workout: workout
                                )
                                Text(
                                    String(
                                        format: "%.2f km · %.0f min",
                                        result.distanceMeters / 1000,
                                        result.activeSeconds / 60
                                    )
                                )
                                if let plan = workout.structuredRunningWorkout, plan.soloGhostRace == true,
                                   let step = plan.steps.first, let pace = step.ghostPaceSecondsPerKilometer,
                                   let race = result.segments.first(where: { $0.index == 0 }),
                                   let comparison = ATHLTHSoloGhostComparison.result(
                                       elapsed: race.activeSeconds, meters: race.distanceMeters, pace: pace,
                                       targetMeters: step.distanceMeters, targetSeconds: step.durationSeconds) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("Ghost Race · resultat").font(.subheadline.weight(.semibold))
                                        Text(soloGhostOutcome(comparison.outcome))
                                            .font(.headline)
                                        Text("\(Int(abs(comparison.timeGapSeconds).rounded())) sek \(comparison.timeGapSeconds >= 0 ? "foran" : "bak")")
                                            .font(.caption.monospacedDigit())
                                        if step.distanceMeters == nil || comparison.outcome == .incomplete {
                                            Text("\(Int(abs(comparison.leadMeters).rounded())) m \(comparison.leadMeters >= 0 ? "foran" : "bak")")
                                                .font(.caption.monospacedDigit())
                                        }
                                        Text("Ghost \(GhostTargetPaceFormatter.text(secondsPerKilometer: pace))/km")
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text("Løpsdel: " + ATHLTHRunStepCountdown.display(race.activeSeconds))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                if result.pausedSeconds > 0.5 {
                                    Text(
                                        ATHLTHLocalization.choose(
                                            english: "Paused / inactive: ",
                                            norwegian: "Pause / inaktiv: "
                                        ) + ATHLTHRunStepCountdown.display(
                                            result.pausedSeconds
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                if !result.segments.isEmpty {
                                    DisclosureGroup(
                                        ATHLTHLocalization.choose(
                                            english: "Time per workout phase",
                                            norwegian: "Tid per øktdel"
                                        )
                                    ) {
                                        VStack(alignment: .leading, spacing: 10) {
                                            ForEach(result.segments) { phase in
                                                HStack(alignment: .firstTextBaseline) {
                                                    Text(phase.title)
                                                        .font(.subheadline.weight(.medium))
                                                    Spacer(minLength: 8)
                                                    VStack(alignment: .trailing, spacing: 3) {
                                                        Text(ATHLTHRunStepCountdown.display(
                                                            phase.activeSeconds
                                                        ))
                                                        .font(.subheadline.monospacedDigit())
                                                        Text(String(
                                                            format: "%.2f km",
                                                            phase.distanceMeters / 1000
                                                        ))
                                                        .font(.caption.monospacedDigit())
                                                        .foregroundStyle(.secondary)
                                                        if phase.isUserReported {
                                                            Text(ATHLTHLocalization.choose(
                                                                english: "Estimated / entered",
                                                                norwegian: "Estimert / oppgitt"
                                                            ))
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                        }
                                                    }
                                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                                }
                                            }
                                        }
                                        .padding(.top, 9)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                }

                                if workout.runEnvironment == .treadmill &&
                                   workout.indoorVenue != .indoorRunning {
                                    if workout.treadmillSpeedKilometersPerHour != nil {
                                        Text(ATHLTHLocalization.choose(
                                            english: "Distance from entered belt speed",
                                            norwegian: "Distanse fra oppgitt møllehastighet"
                                        ))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                    if let loggedAverage =
                                        workout.averageLoggedTreadmillSpeedKilometersPerHour {
                                        Text(ATHLTHLocalization.format(
                                            english: "Logged average belt speed: %.1f km/h",
                                            norwegian: "Registrert snitthastighet: %.1f km/t",
                                            loggedAverage
                                        ))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                    }
                                    if let entries = workout.treadmillSpeedHistory,
                                       entries.count > 1 {
                                        Text(ATHLTHLocalization.format(
                                            english: "%d manual speed entries saved",
                                            norwegian: "%d manuelle hastighetsmålinger lagret",
                                            entries.count
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    }
                                    if workout.end != nil {
                                        Button(ATHLTHLocalization.choose(
                                            english: "Edit treadmill speed timeline",
                                            norwegian: "Juster møllefart i etterkant"
                                        )) {
                                            completedTreadmillSpeedWorkout = workout
                                        }
                                        .font(.caption.weight(.semibold))
                                        .tint(ATHLTHTheme.accentDeep)
                                    }
                                    HStack(spacing: 8) {
                                        Label(
                                            ATHLTHLocalization.format(
                                                english:
                                                    "%.1f%% incline",
                                                norwegian:
                                                    "%.1f%% stigning",
                                                workout
                                                    .treadmillInclinePercent ??
                                                0
                                            ),
                                            systemImage:
                                                "arrow.up.right"
                                        )
                                        .font(
                                            .caption
                                                .weight(
                                                    .semibold
                                                )
                                        )

                                        Spacer()

                                        Button(
                                            ATHLTHLocalization.choose(
                                                english: "Adjust",
                                                norwegian: "Juster"
                                            )
                                        ) {
                                            treadmillInclineEditingWorkoutID =
                                                workout.id
                                            treadmillInclineDraft =
                                                recorder
                                                    .treadmillInclinePercent(
                                                        for:
                                                            workout.id
                                                    ) ??
                                                workout
                                                    .treadmillInclinePercent ??
                                                0
                                            showingTreadmillInclineEditor =
                                                true
                                        }
                                        .buttonStyle(.borderless)
                                        .font(
                                            .caption
                                                .weight(
                                                    .semibold
                                                )
                                        )
                                    }
                                }

                                if workout.healthID == nil || workout.healthRoutePending == true {
                                    Button(
                                        workout.healthID == nil ? "Kopier til Apple Helse" : "Prøv GPS-overføring på nytt"
                                    ) {
                                        Task {
                                            await health
                                                .requestAuthorization()
                                            await recorder
                                                .retryHealthSave(
                                                    workout
                                                )
                                        }
                                    }
                                    .disabled(
                                        recorder.saving
                                    )
                                } else {
                                    Label(
                                        "Saved to Apple Health",
                                        systemImage:
                                            "checkmark.circle"
                                    )
                                    .font(.caption)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            // Realtime sensor updates must not change the viewport anchor.
            // Particularly important when a planned phase adds/removes labels.
            .defaultScrollAnchor(.top, for: .sizeChanges)
            .scrollContentBackground(.hidden)
            .background {
                ATHLTHPremiumCanvas(
                    accent:
                        ATHLTHTheme
                            .accentDeep
                            .opacity(0.12)
                )
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let workout = recorder.active {
                    VStack(spacing: 6) {
                        ATHLTHLiveWorkoutTopStrip(
                            title: workout.walking
                                ? ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
                                : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"),
                            subtitle: workout.title,
                            spotifyExpanded: showingSpotifyControls,
                            addEnabled: !workout.walking && workout.resumedAt != nil && !recorder.saving,
                            finishDisabled: recorder.saving,
                            onOverview: { showingWorkoutOverview = true },
                            recordingPaused: workout.resumedAt == nil,
                            onToggleRecordingPause: recorder.saving ? nil : {
                                guard let current = recorder.active, current.id == workout.id else { return }
                                if current.resumedAt == nil { recorder.resume() }
                                else { recorder.pause() }
                            },
                            onMinimize: {
                                recorder.minimizeWorkout()
                                dismiss()
                            },
                            onSpotify: {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                    showingSpotifyControls.toggle()
                                }
                            },
                            onAdd: { addRunningWorkoutID = workout.id },
                            onFinish: { confirmFinish = true }
                        )
                        if showingSpotifyControls {
                            ATHLTHLiveSpotifyExpandedBar()
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if workout.audioCoachConfiguration?.enabled == true {
                            HStack {
                                ATHLTHWorkoutAudioDock(
                                    showSpotifyLauncher: false,
                                    inlinePopovers: true,
                                    compactAlignment: .leading,
                                    coachVisible: true,
                                    coachEnabled: true,
                                    coachPaused: recorder.coachSpeechPaused,
                                    coachManagedOnWatch: false,
                                    canReplayCoach: recorder.canReplayLastCoachMessage,
                                    onCoachStatus: { recorder.announceCoachStatusNow() },
                                    onCoachTogglePause: {
                                        recorder.setCoachSpeechPaused(!recorder.coachSpeechPaused)
                                    },
                                    onCoachReplay: { recorder.replayLastCoachMessage() },
                                    onCoachSettings: { showingLiveAudioCoach = true }
                                )
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                    .background(ATHLTHTheme.canvasTop)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let workout = recorder.active {
                    VStack(spacing: 0) {
                        runningNextControl(workout)
                    }
                }
            }
            .accessibilityHidden(hasValidLiveRunningSummary)
            .allowsHitTesting(!hasValidLiveRunningSummary)
            .overlay { liveRunningSummaryOverlay }
            .onAppear {
                if recorder.indoorSuggestionAvailable {
                    showingAutomaticIndoorSuggestion = true
                }
            }
            .onChange(of: recorder.indoorSuggestionAvailable) { _, available in
                if available { showingAutomaticIndoorSuggestion = true }
            }
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Are you running indoors?",
                    norwegian: "Trener du innendørs?"
                ),
                isPresented: $showingAutomaticIndoorSuggestion,
                titleVisibility: .visible
            ) {
                ForEach(ATHLTHIndoorRunVenue.allCases) { venue in
                    Button(venue.title) {
                        _ = recorder.switchRunningEnvironmentToIndoor(venue)
                    }
                }
                Button(ATHLTHLocalization.choose(
                    english: "Continue outdoors", norwegian: "Fortsett utendørs"
                )) {
                    recorder.dismissIndoorSuggestion()
                }
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Less than 100 metres of reliable GPS movement in 15 minutes. Choose your running environment. Your workout continues.",
                    norwegian: "Under 100 meter pålitelig GPS-forflytning på 15 minutter. Velg treningsmiljø – økten fortsetter."
                ))
            }
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Change running environment",
                    norwegian: "Endre treningsmiljø"
                ),
                isPresented: $showingManualEnvironmentChoice,
                titleVisibility: .visible
            ) {
                ForEach(ATHLTHIndoorRunVenue.allCases) { venue in
                    Button(venue.title) {
                        _ = recorder.switchRunningEnvironmentToIndoor(venue)
                    }
                }
                Button(ATHLTHLocalization.choose(
                    english: recorder.active?.runEnvironment == .outdoor
                        ? "Continue outdoors" : "Cancel",
                    norwegian: recorder.active?.runEnvironment == .outdoor
                        ? "Fortsett utendørs" : "Avbryt"
                )) {
                    recorder.dismissIndoorSuggestion()
                }
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Indoor running does not use GPS. Treadmill distance needs entered belt speed.",
                    norwegian: "Innendørs løping bruker ikke GPS. Distanse på tredemølle krever oppgitt møllehastighet."
                ))
            }
            .sheet(isPresented: $showingLiveAudioCoach.keepingPresentedWhenInactive(scenePhase)) {
                IPhoneAudioCoachLiveSheet()
                    .environmentObject(recorder)
                    .environmentObject(settings)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingWorkoutOverview.keepingPresentedWhenInactive(scenePhase)) {
                NavigationStack {
                    List {
                        if let workout = recorder.active {
                            let steps = workout.structuredRunningWorkout?.steps ?? []
                            if !steps.isEmpty {
                                ForEach(steps.indices, id: \.self) { index in
                                    let step = steps[index]
                                    HStack(spacing: 11) {
                                        Image(systemName: "list.number")
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("\(index + 1). " + step.title)
                                                .font(.subheadline.weight(.semibold))
                                            if let duration = step.durationSeconds, duration > 0 {
                                                Text(ATHLTHWorkoutDurationEstimator.conciseDuration(duration))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            } else if let meters = step.distanceMeters, meters > 0 {
                                                Text(String(format: "%.0f m", meters))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        if index == (workout.structuredStepIndex ?? 0) {
                                            Text(ATHLTHLocalization.choose(
                                                english: "Now", norwegian: "Nå"
                                            ))
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        }
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            } else {
                                Label(
                                    workout.walking
                                        ? ATHLTHLocalization.choose(
                                            english: "Free walk", norwegian: "Fri gåtur"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "Free run", norwegian: "Fri løping"
                                        ),
                                    systemImage: workout.walking
                                        ? "figure.walk" : "figure.run"
                                )
                            }
                        }
                    }
                    .navigationTitle(ATHLTHLocalization.choose(
                        english: "Workout overview", norwegian: "Øktoversikt"
                    ))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(ATHLTHLocalization.choose(
                                english: "Done", norwegian: "Ferdig"
                            )) { showingWorkoutOverview = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .accessibilityIdentifier("athlth-run-live-workout-overview")
            }
            .sheet(isPresented: Binding(
                get: { addRunningWorkoutID != nil },
                set: { if !$0 { addRunningWorkoutID = nil } }
            ).keepingPresentedWhenInactive(scenePhase)) {
                if let workoutID = addRunningWorkoutID {
                    ActiveHybridWorkoutPicker(runningOnly: true) { session, startNow in
                        guard let template = session.runningWorkout else { return false }
                        return recorder.appendRunningIntervalsDuringWorkout(
                            template, expectedWorkoutID: workoutID, startNow: startNow
                        )
                    }
                    .environmentObject(runningLibrary)
                }
            }
            .sheet(item: $completedTreadmillSpeedWorkout.keepingPresentedItemWhenInactive(scenePhase)) { workout in
                TreadmillSpeedHistoryCorrectionView(workout: workout) { entries in
                    recorder.correctCompletedTreadmillSpeeds(
                        entries, workoutID: workout.id
                    )
                }
                .presentationDetents([.large])
            }
            .sheet(isPresented: $showingTreadmillSpeedEditor.keepingPresentedWhenInactive(scenePhase)) {
                TreadmillSpeedEditorView(
                    initialValue:
                        recorder.active?.treadmillSpeedHistory?.last?.kilometersPerHour ??
                        recorder.active?.treadmillSpeedKilometersPerHour ?? 0,
                    onSave: { recorder.setTreadmillSpeedKilometersPerHour($0) },
                    onHistorySave: { recorder.recordTreadmillHistoricalSpeedKilometersPerHour($0) }
                )
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showingAIConversation.keepingPresentedWhenInactive(scenePhase)) {
                ATHLTHGroqVoiceCoachView()
                    .environmentObject(recorder)
                    .environmentObject(settings)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(
                isPresented:
                    $showingTreadmillInclineEditor.keepingPresentedWhenInactive(scenePhase)
            ) {
                TreadmillInclineEditorView(
                    initialValue:
                        treadmillInclineDraft
                ) { value in
                    if let workoutID =
                            treadmillInclineEditingWorkoutID {
                        recorder
                            .setCompletedTreadmillInclinePercent(
                                value,
                                workoutID:
                                    workoutID
                            )
                        treadmillInclineEditingWorkoutID =
                            nil
                    } else {
                        recorder
                            .setTreadmillInclinePercent(
                                value
                            )
                    }

                    treadmillInclineDraft =
                        value
                }
            }
            .sheet(isPresented: $confirmFinish.keepingPresentedWhenInactive(scenePhase)) {
                if let active = recorder.active {
                    ATHLTHWorkoutFinishSheet(
                        metrics: [
                            ATHLTHWorkoutFinishMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Elapsed", norwegian: "Varighet"
                                ),
                                value: "\(Int(max(0, active.elapsed(at: Date())) / 60)) min",
                                symbol: "clock"
                            ),
                            ATHLTHWorkoutFinishMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Distance", norwegian: "Distanse"
                                ),
                                value: String(
                                    format: "%.2f km",
                                    max(active.distanceMeters, 0) / 1000
                                ),
                                symbol: active.walking ? "figure.walk" : "figure.run"
                            )
                        ],
                        progress: nil,
                        remainingWarning: nil,
                        saveExplanation: ATHLTHLocalization.choose(
                            english: "The recorded activity will be saved. You can review the full workout summary afterwards.",
                            norwegian: "Den registrerte aktiviteten lagres. Du kan se hele treningssammendraget etterpå."
                        ),
                        saving: recorder.saving,
                        onFinish: {
                            Task {
                                await recorder.finish()
                                guard recorder.active == nil else { return }
                                confirmFinish = false
                                await realtime.leaveCurrentLiveWorkout()
                            }
                        },
                        onContinue: { confirmFinish = false },
                        simpleMode: usesSimplePresentation(active),
                        onGoToSummary: active.canBeginLiveExerciseTransition &&
                            social.recordingWorkoutSessionID == nil && ghostRace.reference == nil &&
                            !recorder.automaticPauseActive ? {
                                guard recorder.beginLiveExerciseTransition(workoutID: active.id,
                                    expectedStepIndex: active.structuredStepIndex ?? 0) else { return }
                                confirmFinish = false
                            } : nil
                    )
                }
            }
            .interactiveDismissDisabled(recorder.saving)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(
                        for: .seconds(5)
                    )

                    guard !Task.isCancelled else {
                        break
                    }

                    recorder.checkpoint()
                    await publishLivePointIfNeeded()
                }
            }
        }
        .task(
            id: (social.recordingWorkoutSessionID?.uuidString ?? "") + ":" +
                (recorder.active?.id.uuidString ?? "") + ":" +
                (social.currentUserID?.uuidString ?? "")
        ) {
            guard let sessionID = social.recordingWorkoutSessionID,
                  let userID = social.currentUserID,
                  recorder.recordingAccountID == userID,
                  let workoutID = recorder.active?.id else { return }

            while !Task.isCancelled {
                guard let workout = recorder.active, workout.id == workoutID,
                      recorder.recordingAccountID == userID,
                      social.recordingWorkoutSessionID == sessionID,
                      social.currentUserID == userID else {
                    return
                }

                let displayName =
                    social
                        .workoutParticipants
                        .first {
                            $0.sessionID ==
                                sessionID &&
                            $0.userID ==
                                userID
                        }?
                        .displayNameSnapshot ??
                    ATHLTHLocalization.choose(
                        english: "You",
                        norwegian: "Deg"
                    )

                let elapsed =
                    workout
                        .accumulatedSeconds +
                    (
                        workout
                            .resumedAt
                            .map {
                                max(
                                    Date()
                                        .timeIntervalSince(
                                            $0
                                        ),
                                    0
                                )
                            } ??
                        0
                    )

                await socialCompanion
                    .publishCardio(
                        sessionID:
                            sessionID,
                        userID:
                            userID,
                        displayName:
                            displayName,
                        walking:
                            workout.walking,
                        title:
                            workout
                                .workoutTitle,
                        distanceMeters:
                            workout
                                .distanceMeters,
                        elapsedSeconds:
                            elapsed,
                        paceSecondsPerKilometer:
                            workout
                                .currentPaceSecondsPerKilometer,
                        progress: workout.structuredRunningWorkout.flatMap { plan in
                            SocialWorkoutProgress.counted(
                                planned: plan.steps.indices.filter { plan.steps[$0].phase != "recovery" && plan.steps[$0].phase != "rest" },
                                completed: Set((workout.recordedRunningSteps ?? []).map(\.index)))
                        },
                        progressItems: workout.structuredRunningWorkout.map { plan in
                            let done = Set((workout.recordedRunningSteps ?? []).map(\.index))
                            return plan.steps.enumerated().map { index, step in
                                SocialWorkoutProgressItem(id: String(index), title: step.title,
                                    completed: done.contains(index), current: index == workout.structuredStepIndex && !done.contains(index),
                                    phase: step.phase)
                            }
                        },
                        heartRateBPM: recorder.freshWorkoutHeartRate(at: Date()),
                        readyCardioBoundary: workout.sharedCardioBoundary(),
                        automaticCardioConsentID: scenePhase == .active && workout.sharedCardioHoldAtBoundaries == true
                            ? workout.automaticCardioConsentID : nil
                    )

                try? await Task.sleep(
                    for: .seconds(3)
                )
            }
        }
        // Keep publishing progress while a separate task waits for the agreed
        // boundary. A countdown must not starve either athlete's live state.
        .task(id: (social.recordingWorkoutSessionID?.uuidString ?? "") + ":" +
                  (recorder.active?.id.uuidString ?? "") + ":" +
                  (social.currentUserID?.uuidString ?? "")) {
            guard let sessionID = social.recordingWorkoutSessionID,
                  let userID = social.currentUserID, let workoutID = recorder.active?.id else { return }
            while !Task.isCancelled, social.recordingWorkoutSessionID == sessionID,
                  social.currentUserID == userID, recorder.active?.id == workoutID {
                if scenePhase == .active, let boundary = recorder.active?.sharedCardioBoundary() {
                    await followAgreedCardioBoundary(boundary, workoutID: workoutID,
                        sessionID: sessionID, userID: userID)
                }
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
            }
        }
        .onAppear {
            recorder.liveViewDidAppear()
            updateScreenAwakeState()
        }
        .onDisappear {
            recorder.liveViewDidDisappear()
            ATHLTHWorkoutScreenAwake.set(
                false,
                reason: "iphone-live-workout"
            )
        }
        .onChange(
            of: recorder.active?.id
        ) { _, _ in
            updateScreenAwakeState()
        }
        .onChange(
            of: scenePhase
        ) { _, _ in
            updateScreenAwakeState()
        }
        .athlthWorkoutLowLight(
            active: recorder.active?.resumedAt != nil,
            obstructed: confirmFinish || showingLiveAudioCoach || showingWorkoutOverview ||
                addRunningWorkoutID != nil || showingTreadmillSpeedEditor ||
                showingTreadmillInclineEditor || showingAIConversation ||
                showingManualEnvironmentChoice || showingAutomaticIndoorSuggestion ||
                (recorder.active?.structuredRunningWorkout?.steps.isEmpty == false &&
                 recorder.active?.structuredWorkoutComplete != true) ||
                recorder.active?.plannedRouteID != nil || ghostRace.reference != nil
        ) { now in
            let tr = ATHLTHWorkoutLowLightMetrics.tr
            guard let workout = recorder.active else {
                return ATHLTHWorkoutLowLightMetrics(title: "ATHLTH", primaryLabel: tr("Workout", "Trening"),
                    primaryValue: "—", leftLabel: tr("Distance", "Distanse"), leftValue: "—",
                    rightLabel: tr("Time", "Tid"), rightValue: "—")
            }
            let elapsed = workout.elapsed(at: now)
            let metric = settings.measurementPreference == .metric
            let factor = metric ? 1.0 : 1.609344
            let unit = metric ? "/km" : "/mi"
            let distance = String(format: "%.2f %@", max(0, workout.distanceMeters.isFinite ? workout.distanceMeters : 0) / (1000 * factor), metric ? "km" : "mi")
            let indoor = ATHLTHPhoneRunEnvironmentPolicy.isIndoor(workout.runEnvironment)
            let treadmill = workout.runEnvironment == .treadmill && workout.indoorVenue != .indoorRunning
            let pace = indoor ? (treadmill ? workout.treadmillSpeedKilometersPerHour.flatMap { $0 > 0 ? 3600 / $0 : nil } : nil) : workout.currentPaceSecondsPerKilometer
            let paceText = ATHLTHWorkoutLowLightMetrics.pace(pace.map { $0 * factor }, unit: unit)
            let average = ATHLTHRunningPace.average(elapsedSeconds: elapsed, distanceMeters: workout.distanceMeters)
            let pulse = recorder.freshWorkoutHeartRate(at: now)
            let paceLabel = treadmill ? tr("Belt pace", "Mølletempo") : tr("Current pace", "Tempo nå")
            return ATHLTHWorkoutLowLightMetrics(
                title: workout.walking ? tr("Walking", "Gåtur") : tr("Running", "Løping"),
                primaryLabel: workout.walking ? tr("Distance", "Distanse") : paceLabel,
                primaryValue: workout.walking ? distance : paceText,
                secondary: tr("Average pace", "Snittempo") + " · " + ATHLTHWorkoutLowLightMetrics.pace(average.map { $0 * factor }, unit: unit),
                leftLabel: workout.walking ? paceLabel : tr("Distance", "Distanse"),
                leftValue: workout.walking ? paceText : distance,
                rightLabel: tr("Time", "Tid"), rightValue: ATHLTHWorkoutLowLightMetrics.duration(elapsed),
                footer: ATHLTHWorkoutLowLightMetrics.pulseLine(pulse, maximum:
                    workout.structuredRunningWorkout?.heartRateZoneMaximumBPM ??
                    ATHLTHHeartRateZones.resolvedMaximumBPM(
                        configured: session.onboardingProfile?.maximumHeartRateBPM,
                        dateOfBirth: session.onboardingProfile?.dateOfBirth,
                        now: now,
                        usesFemaleEstimate: session.onboardingProfile?.healthSex == .female
                    ))
            )
        }
    }

    private func updateScreenAwakeState() {
        ATHLTHWorkoutScreenAwake.set(
            recorder.active != nil &&
                scenePhase == .active,
            reason: "iphone-live-workout"
        )
    }

    private var premiumHistoryHeader:
        some View {
        HStack {
            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "iPhone workouts",
                        norwegian:
                            "iPhone-økter"
                    )
                )
                .font(
                    .system(
                        size: 31,
                        weight: .bold,
                        design: .rounded
                    )
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Workouts recorded on this iPhone",
                        norwegian:
                            "Økter registrert på denne iPhonen"
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(
                        .system(
                            size: 14,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .accentDeep
                    )
                    .frame(
                        width: 40,
                        height: 40
                    )
                    .background(
                        Color.white
                            .opacity(0.90),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private func usesSimplePresentation(_ workout: PhoneWorkout) -> Bool {
        workout.simplePresentation ?? !settings.resolvedAdvancedSetup(
            for: workout.walking ? .walking : .running)
    }

    private func simpleCompletedWorkoutCard(_ workout: PhoneWorkout) -> some View {
        let elapsed = workout.elapsed(at: workout.end ?? Date())
        let metricUnits = settings.measurementPreference == .metric
        let distance = workout.distanceMeters / (metricUnits ? 1000 : 1609.344)
        var metrics = [
            ATHLTHWorkoutDisplayMetric(icon: "clock",
                label: ATHLTHLocalization.choose(english: "Active time", norwegian: "Aktiv tid"),
                value: ATHLTHRunStepCountdown.display(max(0, elapsed))),
            ATHLTHWorkoutDisplayMetric(icon: workout.walking ? "figure.walk" : "figure.run",
                label: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                value: String(format: "%.2f %@", max(0, distance), metricUnits ? "km" : "mi"))
        ]
        if let value = workout.measuredAverageHeartRate, value.isFinite, value > 0 {
            metrics.append(.init(icon: "heart",
                label: ATHLTHLocalization.choose(english: "Average heart rate", norwegian: "Snittpuls"),
                value: String(format: "%.0f bpm", value)))
        }
        if let value = workout.measuredMaximumHeartRate, value.isFinite, value > 0 {
            metrics.append(.init(icon: "heart.fill",
                label: ATHLTHLocalization.choose(english: "Max heart rate", norwegian: "Makspuls"),
                value: String(format: "%.0f bpm", value)))
        }
        if let value = workout.measuredActiveCalories, value.isFinite, value >= 0 {
            metrics.append(.init(icon: "flame",
                label: ATHLTHLocalization.choose(english: "Active calories", norwegian: "Aktive kalorier"),
                value: String(format: "%.0f kcal", value)))
        }
        return VStack(alignment: .leading, spacing: 14) {
            Label(ATHLTHLocalization.choose(english: "Workout completed", norwegian: "Økt fullført"),
                  systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(workout.title)
                .font(.title.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            ATHLTHWorkoutMetricGrid(metrics: metrics)
            Button {
                dismiss()
            } label: {
                Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHTrainDesign.ink, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .athlthPlanCard(radius: 24)
        .accessibilityIdentifier("athlth-simple-endurance-result")
    }

    private func premiumWorkoutHeader(
        _ workout: PhoneWorkout
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            Button {
                if workout.runEnvironment == .treadmill &&
                   workout.indoorVenue != .indoorRunning {
                    treadmillInclineEditingWorkoutID = nil
                    treadmillInclineDraft = workout.treadmillInclinePercent ?? 0
                    showingTreadmillInclineEditor = true
                } else {
                    showingManualEnvironmentChoice = true
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: workout.runEnvironment == .treadmill
                          ? "figure.run.treadmill" : "location.fill")
                    Text(workout.runEnvironment == .treadmill
                         ? ATHLTHLocalization.choose(english: "Indoor", norwegian: "Inne")
                         : "GPS")
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(Color.white.opacity(0.88), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-run-environment-menu")

            if workout.runEnvironment == .treadmill &&
               workout.indoorVenue != .indoorRunning {
                Button { showingTreadmillSpeedEditor = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "speedometer")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(workout.treadmillSpeedKilometersPerHour.map {
                                ATHLTHLocalization.format(
                                    english: "Belt speed · %.1f km/h",
                                    norwegian: "Møllehastighet · %.1f km/t", $0
                                )
                            } ?? ATHLTHLocalization.choose(
                                english: "Enter belt speed", norwegian: "Oppgi møllehastighet"
                            ))
                            .font(.subheadline.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "Distance calculated from entered speed and active time",
                                norwegian: "Distanse beregnes fra oppgitt hastighet og aktiv tid"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer()
                        Image(systemName: "slider.horizontal.3")
                    }
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(14)
                    .background(Color.white.opacity(0.93), in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
            }

            Text(workout.title == "Free Run"
                 ? ATHLTHLocalization.choose(english: "Free Run", norwegian: "Fri løping")
                 : workout.title)
                .font(
                    .system(
                        size: 35,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            HStack(spacing: 7) {
                Image(
                    systemName:
                        "location.fill"
                )
                .foregroundStyle(
                    ATHLTHTheme.accentDeep
                )

                Text(
                    workout.runEnvironment == .treadmill
                        ? ATHLTHLocalization.choose(
                            english: "Indoor run · recorded with iPhone",
                            norwegian: "Innendørs løping · registreres med iPhone"
                        )
                        : ATHLTHLocalization.choose(
                            english:
                                "Outdoor run · recorded with iPhone",
                            norwegian:
                                "Utendørs · registreres med iPhone"
                        )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }
        }
    }

    private func compactStatusMessage(
        _ message: String
    ) -> some View {
        HStack(spacing: 9) {
            Image(
                systemName:
                    message
                        .localizedCaseInsensitiveContains(
                            "GPS"
                        )
                        ? "location.circle"
                        : "info.circle"
            )
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )

            Text(message)
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(
            .horizontal,
            12
        )
        .frame(minHeight: 42)
        .background(
            Color.white.opacity(0.82),
            in:
                RoundedRectangle(
                    cornerRadius: 15,
                    style: .continuous
                )
        )
    }

    private func premiumWorkoutMap(
        _ workout: PhoneWorkout
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            HStack {
                Text(
                    workout.plannedRouteTitle ==
                        nil
                        ? ATHLTHLocalization
                            .choose(
                                english: "Route",
                                norwegian: "Rute"
                            )
                        : workout
                            .plannedRouteTitle ??
                            "Route"
                )
                .font(
                    .headline.weight(
                        .bold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
                .lineLimit(1)

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(
                            ATHLTHTheme
                                .vitality
                        )
                        .frame(
                            width: 7,
                            height: 7
                        )

                    Text(
                        ATHLTHLocalization.choose(
                            english: "Live",
                            norwegian: "Live"
                        )
                    )
                    .font(
                        .caption.weight(
                            .semibold
                        )
                    )
                }
                .foregroundStyle(
                    ATHLTHTheme.vitality
                )
                .padding(
                    .horizontal,
                    10
                )
                .frame(height: 29)
                .background(
                    ATHLTHTheme
                        .vitality
                        .opacity(0.09),
                    in: Capsule()
                )
            }

            Map(
                position: $routeCamera
            ) {
                if let route =
                    workout
                        .plannedRouteCoordinates,
                   route.count >= 2 {
                    MapPolyline(
                        coordinates:
                            displayRouteCoordinates(
                                route
                            )
                    )
                    .stroke(
                        ATHLTHTheme
                            .vitality
                            .opacity(0.75),
                        style:
                            StrokeStyle(
                                lineWidth: 6,
                                lineCap: .round,
                                lineJoin: .round
                            )
                    )
                }

                if workout.points.count >= 2 {
                    MapPolyline(
                        coordinates:
                            displayWorkoutCoordinates(
                                workout.points
                            )
                    )
                    .stroke(
                        ATHLTHTheme
                            .accentDeep,
                        style:
                            StrokeStyle(
                                lineWidth: 5,
                                lineCap: .round,
                                lineJoin: .round
                            )
                    )
                }

                if let last = workout.points.last,
                   (-5...30).contains(Date().timeIntervalSince(last.timestamp)) {
                    Annotation(
                        "",
                        coordinate:
                            last.location
                                .coordinate
                    ) {
                        ZStack {
                            Circle()
                                .fill(
                                    ATHLTHTheme
                                        .accentDeep
                                        .opacity(
                                            0.16
                                        )
                                )
                                .frame(
                                    width: 34,
                                    height: 34
                                )

                            Circle()
                                .fill(
                                    ATHLTHTheme
                                        .accentDeep
                                )
                                .frame(
                                    width: 13,
                                    height: 13
                                )
                                .overlay {
                                    Circle()
                                        .stroke(
                                            .white,
                                            lineWidth:
                                                3
                                        )
                                }
                        }
                    }
                } else {
                    // Immediately shows the operating system's live blue dot
                    // before the route recorder has accepted its first point.
                    UserAnnotation()
                }
            }
            .frame(height: 265)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
                .stroke(
                    Color.black.opacity(
                        0.05
                    ),
                    lineWidth: 0.8
                )
            }
            .mapControls {
                MapCompass()
                MapUserLocationButton()
            }
            .onAppear {
                routeCamera = followMe
                    ? .userLocation(fallback: .region(workoutMapRegion(for: workout)))
                    : .region(workoutMapRegion(for: workout))
            }
            .onChange(
                of:
                    recorder
                        .active?
                        .points
                        .count
            ) { _, _ in
                guard followMe,
                      let last =
                        recorder
                            .active?
                            .points
                            .last
                else {
                    return
                }

                routeCamera =
                    .region(
                        followRegion(
                            around:
                                last
                                    .location
                                    .coordinate
                        )
                    )
            }

            HStack(spacing: 9) {
                Button {
                    followMe.toggle()

                    if followMe,
                       let last =
                        recorder
                            .active?
                            .points
                            .last {
                        routeCamera =
                            .region(
                                followRegion(
                                    around:
                                        last
                                            .location
                                            .coordinate
                                )
                            )
                    }
                } label: {
                    Label(
                        followMe
                            ? ATHLTHLocalization
                                .choose(
                                    english:
                                        "Following",
                                    norwegian:
                                        "Følger"
                                )
                            : ATHLTHLocalization
                                .choose(
                                    english:
                                        "Follow",
                                    norwegian:
                                        "Følg"
                                ),
                        systemImage:
                            followMe
                                ? "location.fill"
                                : "location"
                    )
                    .font(
                        .subheadline
                            .weight(
                                .semibold
                            )
                    )
                    .foregroundStyle(
                        followMe
                            ? Color.white
                            : ATHLTHTheme
                                .accentDeep
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 46)
                    .background(
                        followMe
                            ? ATHLTHTheme
                                .accentDeep
                            : Color.white,
                        in:
                            RoundedRectangle(
                                cornerRadius: 15,
                                style:
                                    .continuous
                            )
                    )
                }
                .buttonStyle(.plain)

                Button {
                    routeCamera =
                        .region(
                            workoutMapRegion(
                                for: workout
                            )
                        )
                    followMe = false
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Show route",
                            norwegian:
                                "Vis rute"
                        ),
                        systemImage: "map"
                    )
                    .font(
                        .subheadline
                            .weight(
                                .semibold
                            )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 46)
                    .background(
                        Color.white,
                        in:
                            RoundedRectangle(
                                cornerRadius: 15,
                                style:
                                    .continuous
                            )
                    )
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: 15,
                            style: .continuous
                        )
                        .stroke(
                            Color.black
                                .opacity(
                                    0.045
                                ),
                            lineWidth: 0.7
                        )
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            Color.white.opacity(0.88),
            in:
                RoundedRectangle(
                    cornerRadius: 23,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 23,
                style: .continuous
            )
            .stroke(
                Color.black.opacity(0.045),
                lineWidth: 0.8
            )
        }
        .shadow(
            color:
                ATHLTHTheme.accentDeep
                    .opacity(0.06),
            radius: 14,
            y: 5
        )
    }

    private var hasValidLiveRunningSummary: Bool {
        guard let workout = recorder.active else { return false }
        return liveRunningSummaryEvidence(workout, at: Date()) != nil
    }

    private func liveRunningSummaryEvidence(
        _ workout: PhoneWorkout, at date: Date
    ) -> (totals: ATHLTHInProgressWorkoutSummaryPolicy.Totals,
          rows: [ATHLTHInProgressWorkoutSummaryPolicy.RunningRow], transitionSeconds: TimeInterval)? {
        guard workout.currentLiveExerciseTransition != nil,
              let plan = workout.structuredRunningWorkout, let index = workout.structuredStepIndex
        else { return nil }
        let completed = workout.recordedRunningSteps ?? []
        let transitions = Set(plan.steps.indices.filter { plan.steps[$0].isLiveExerciseTransition == true })
        let elapsed = workout.elapsed(at: date)
        let seconds = max(0, elapsed - (workout.structuredStepStartElapsedTime ?? 0))
        guard let totals = ATHLTHInProgressWorkoutSummaryPolicy.confirmedRunningTotals(
            completed: completed, transitionIndices: transitions,
            currentTransitionIndex: index, currentTransitionSeconds: seconds, confirmedElapsed: elapsed
        ), let grouped = ATHLTHInProgressWorkoutSummaryPolicy.groupedRunningRows(
            completed: completed, transitionIndices: transitions, exercisePauseIndices: []
        ), grouped.allSatisfy({ plan.steps.indices.contains($0.index) }) else { return nil }
        return (totals, grouped, seconds)
    }

    @ViewBuilder
    private var liveRunningSummaryOverlay: some View {
        if let workout = recorder.active, let transition = workout.currentLiveExerciseTransition {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                liveRunningSummary(workout, transition: transition, at: context.date)
            }
        }
    }

    @ViewBuilder
    private func liveRunningSummary(
        _ workout: PhoneWorkout, transition: WatchRunningWorkoutStep, at date: Date
    ) -> some View {
        if let plan = workout.structuredRunningWorkout, let index = workout.structuredStepIndex,
           let evidence = liveRunningSummaryEvidence(workout, at: date) {
            let rows = evidence.rows.map { step -> ATHLTHInProgressWorkoutSummaryView.Row in
                let id = plan.steps[step.index].id
                if step.kind != .exercise {
                    return .pause(id: id, seconds: step.seconds, ongoing: false,
                        betweenExercises: step.kind == .betweenExercises)
                }
                let pace = ATHLTHRunningPace.average(elapsedSeconds: step.seconds, distanceMeters: step.meters)
                let detail = [
                    ATHLTHWorkoutSummaryEngine.durationText(step.seconds),
                    ATHLTHWorkoutSummaryEngine.distanceText(step.meters),
                    ATHLTHWorkoutSummaryEngine.paceText(pace)
                ].filter { $0 != "—" }.joined(separator: " · ")
                return .exercise(.init(id: id, title: step.title,
                    symbol: workout.walking ? "figure.walk" : "figure.run", detail: detail, openDetails: nil))
            }
            let meters = evidence.rows.reduce(0.0) { $0 + $1.meters }
            let upcoming = plan.steps.dropFirst(index + 1).map(\.title)
            ATHLTHInProgressWorkoutSummaryView(
                totals: evidence.totals,
                rows: rows + [.pause(id: transition.id, seconds: evidence.transitionSeconds,
                    ongoing: true, betweenExercises: true)],
                metrics: [ATHLTHWorkoutSummaryEngine.distanceText(meters)].filter { $0 != "—" },
                upcoming: upcoming,
                onAdd: nil,
                onStartNext: {
                    recorder.startNextLiveExercise(workoutID: workout.id, transitionID: transition.id)
                },
                onFinish: { confirmFinish = true },
                onMinimize: { recorder.minimizeWorkout(); dismiss() },
                recordingPaused: workout.resumedAt == nil || recorder.saving,
                onToggleRecordingPause: recorder.saving ? nil : {
                    guard let active = recorder.active, active.id == workout.id,
                          active.currentLiveExerciseTransition?.id == transition.id else { return }
                    if active.resumedAt == nil { recorder.resume() }
                    else { recorder.pause() }
                },
                onAddWorkout: workout.walking ? nil : { addRunningWorkoutID = workout.id },
                startNextLabel: upcoming.isEmpty ? ATHLTHLocalization.choose(
                    english: workout.walking ? "Continue free walking" : "Continue free running",
                    norwegian: workout.walking ? "Fortsett med fri gåing" : "Fortsett med fri løping"
                ) : nil
            )
        }
    }

    /// Running and strength now use the same anchored action surface.
    /// Running continues to own its structured-step progression and
    /// Apple Health recording; this view only dispatches the Next command.
    private func runningNextControl(_ workout: PhoneWorkout) -> some View {
        let next = recorder.nextStructuredStep
        let hasNext = next != nil || workout.awaitingMainStart == true
        let mode: ATHLTHLiveWorkoutBottomMode
        if workout.awaitingMainStart == true {
            mode = .runningMain
        } else if let next,
                  next.phase == "interval" || next.phase == "work" {
            mode = .runningInterval
        } else if hasNext {
            mode = .runningNext
        } else {
            mode = .runningFree
        }

        return ATHLTHLiveWorkoutBottomDock(
            mode: mode,
            subtitle: hasNext ? next?.title : nil,
            primaryDisabled: recorder.saving || workout.resumedAt == nil,
            onPrimary: {
                if let transition = workout.currentLiveExerciseTransition {
                    recorder.startNextLiveExercise(workoutID: workout.id, transitionID: transition.id)
                } else if hasNext {
                    recorder.advanceStructuredStepManually()
                } else {
                    addRunningWorkoutID = workout.id
                }
            }
        ) {
            EmptyView()
        }
    }

    private func displayRouteCoordinates(_ coordinates: [RouteCoordinate]) -> [CLLocationCoordinate2D] {
        routeDisplayProjection.planned(coordinates)
    }

    private func displayWorkoutCoordinates(_ points: [PhoneRoutePoint]) -> [CLLocationCoordinate2D] {
        routeDisplayProjection.recorded(points)
    }

    private func routeDistanceText(
        _ meters: Double
    ) -> String {
        if meters >= 1_000 {
            return String(
                format: "%.1f km",
                meters / 1_000
            )
        }

        return "\(Int(meters.rounded())) m"
    }

    private func structuredRemainingText(
        step: WatchRunningWorkoutStep,
        workout: PhoneWorkout,
        date: Date
    ) -> String {
        switch step.measure {
        case .time:
            guard let target =
                step.durationSeconds
            else {
                return ATHLTHLocalization.choose(english: "Open step", norwegian: "Åpent steg")
            }

            let used =
                max(
                    workout.elapsed(at: date) -
                        (
                            workout
                                .structuredStepStartElapsedTime ??
                            0
                        ),
                    0
                )
            let remaining =
                max(target - used, 0)

            return
                ATHLTHRunStepCountdown.display(remaining)

        case .distance:
            guard let target =
                step.distanceMeters
            else {
                return ATHLTHLocalization.choose(english: "Open step", norwegian: "Åpent steg")
            }

            let used =
                max(
                    workout.distanceMeters -
                        (
                            workout
                                .structuredStepStartDistanceMeters ??
                            0
                        ),
                    0
                )

            return routeDistanceText(
                max(target - used, 0)
            ) + " remaining"

        case .open:
            return ATHLTHLocalization.choose(english: "Open step", norwegian: "Åpent steg")
        }
    }

    private func followRegion(
        around coordinate:
            CLLocationCoordinate2D
    ) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: coordinate,
            span:
                MKCoordinateSpan(
                    latitudeDelta: 0.008,
                    longitudeDelta: 0.008
                )
        )
    }

    private func openDirectionsToStart(
        _ workout: PhoneWorkout
    ) {
        guard let first =
                workout
                    .plannedRouteCoordinates?
                    .min(
                        by: {
                            $0.sequence <
                                $1.sequence
                        }
                    )
        else {
            return
        }

        let item =
            MKMapItem(
                placemark:
                    MKPlacemark(
                        coordinate:
                            CLLocationCoordinate2D(
                                latitude:
                                    first.latitude,
                                longitude:
                                    first.longitude
                            )
                    )
            )

        item.name =
            (workout.plannedRouteTitle ??
                "Route") +
            " · Start"

        item.openInMaps(
            launchOptions: [
                MKLaunchOptionsDirectionsModeKey:
                    MKLaunchOptionsDirectionsModeWalking
            ]
        )
    }

    @ViewBuilder
    private func completionMetric(
        title: String,
        value: String
    ) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(
                    .subheadline
                        .weight(.bold)
                )
                .monospacedDigit()

            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func workoutMapRegion(
        for workout: PhoneWorkout
    ) -> MKCoordinateRegion {
        let routeCoordinates =
            workout.plannedRouteCoordinates?
                .map(\.coordinate) ?? []
        let recordedCoordinates =
            workout.points.map {
                $0.location.coordinate
            }
        let coordinates =
            routeCoordinates.isEmpty
                ? recordedCoordinates
                : routeCoordinates + recordedCoordinates

        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center:
                    CLLocationCoordinate2D(
                        latitude: 0,
                        longitude: 0
                    ),
                span:
                    MKCoordinateSpan(
                        latitudeDelta: 0.01,
                        longitudeDelta: 0.01
                    )
            )
        }

        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude

        for coordinate in coordinates.dropFirst() {
            minLatitude =
                min(minLatitude, coordinate.latitude)
            maxLatitude =
                max(maxLatitude, coordinate.latitude)
            minLongitude =
                min(minLongitude, coordinate.longitude)
            maxLongitude =
                max(maxLongitude, coordinate.longitude)
        }

        let latitudeDelta =
            max(
                (maxLatitude - minLatitude) * 1.28,
                0.008
            )
        let longitudeDelta =
            max(
                (maxLongitude - minLongitude) * 1.28,
                0.008
            )

        return MKCoordinateRegion(
            center:
                CLLocationCoordinate2D(
                    latitude:
                        (minLatitude + maxLatitude) / 2,
                    longitude:
                        (minLongitude + maxLongitude) / 2
                ),
            span:
                MKCoordinateSpan(
                    latitudeDelta: latitudeDelta,
                    longitudeDelta: longitudeDelta
                )
        )
    }


    @ViewBuilder
    private var liveGhostConnectionLabel:
        some View {
        switch realtime
            .liveGhostConnectionState {
        case .live:
            Label(
                ATHLTHLocalization.choose(
                    english: "Live GPS",
                    norwegian: "Live GPS"
                ),
                systemImage:
                    "dot.radiowaves.left.and.right"
            )
            .foregroundStyle(
                ATHLTHTheme.vitality
            )

        case .delayed(let seconds):
            Label(
                ATHLTHLocalization.format(
                    english:
                        "Delayed · %d s",
                    norwegian:
                        "Forsinket · %d s",
                    seconds
                ),
                systemImage:
                    "clock.badge.exclamationmark"
            )
            .foregroundStyle(.orange)

        case .reconnecting(let seconds):
            Label(
                ATHLTHLocalization.format(
                    english:
                        "Reconnecting · %d s",
                    norwegian:
                        "Kobler til på nytt · %d s",
                    seconds
                ),
                systemImage:
                    "arrow.triangle.2.circlepath"
            )
            .foregroundStyle(.orange)

        case .waiting:
            Label(
                ATHLTHLocalization.choose(
                    english: "Waiting for GPS",
                    norwegian: "Venter på GPS"
                ),
                systemImage:
                    "location.slash"
            )
            .foregroundStyle(.secondary)
        }
    }


    @MainActor private func followAgreedCardioBoundary(_ boundary: SharedWorkoutCardioBoundary,
                                                      workoutID: UUID, sessionID: UUID, userID: UUID) async {
        guard boundary.completedStage != nil, let context = SharedWorkoutActionContext.current(social: social, sessionID: sessionID),
              context.userID == userID, recorder.recordingAccountID == userID,
              recorder.active?.id == workoutID, recorder.active?.sharedCardioBoundary() == boundary,
              let rows = try? await SharedWorkoutActionAPI.load(context) else { return }
        guard let action = rows.first(where: { $0.isClock && $0.status == "accepted" && $0.payload.cardioBoundary == boundary }),
              action.payload.automaticCardioConsent == nil ||
                localAutomaticConsentMatches(action, context: context, workoutID: workoutID),
              let accepted = action.respondedAt,
              recorder.active?.sharedCardioLastExitAt.map({ accepted > $0 }) ?? true,
              !SharedWorkoutClockExit.contains(action.id, context: context)
        else {
            await negotiateAutomaticCardioBoundary(boundary, rows: rows, context: context, workoutID: workoutID)
            return
        }
        let start = accepted.addingTimeInterval(8)
        let delay = start.timeIntervalSinceNow
        guard (-2...9).contains(delay), !Task.isCancelled else { return }
        // Revalidate the accepted immutable action shortly before its
        // scheduled boundary. A slow or failed request must not jump a stage.
        do {
            if delay > 1 { try await Task.sleep(for: .milliseconds(Int((delay - 1) * 1000))) }
            guard !Task.isCancelled, scenePhase == .active,
                  recorder.active?.id == workoutID, recorder.active?.sharedCardioBoundary() == boundary,
                  let latest = try? await SharedWorkoutActionAPI.load(context),
                  latest.contains(where: { $0.id == action.id && $0.status == "accepted" &&
                      $0.respondedAt == accepted && $0.payload.cardioBoundary == boundary }) else { return }
            if action.payload.automaticCardioConsent != nil {
                guard localAutomaticConsentMatches(action, context: context, workoutID: workoutID),
                      await peerAutomaticConsentMatches(action, context: context, boundary: boundary) else { return }
            }
            let remaining = start.timeIntervalSinceNow
            if remaining > 0 { try await Task.sleep(for: .milliseconds(Int(ceil(remaining * 1000)))) }
        } catch { return }
        guard !Task.isCancelled, scenePhase == .active,
              social.recordingWorkoutSessionID == sessionID, social.currentUserID == userID,
              recorder.recordingAccountID == userID,
              recorder.active?.sharedCardioLastExitAt.map({ accepted > $0 }) ?? true,
              SharedWorkoutActionContext.current(social: social, sessionID: sessionID) == context,
              (action.payload.automaticCardioConsent == nil ||
                localAutomaticConsentMatches(action, context: context, workoutID: workoutID)),
              !SharedWorkoutClockExit.contains(action.id, context: context) else { return }
        _ = recorder.advanceSharedCardioBoundary(workoutID: workoutID, boundary: boundary, startsAt: start)
    }

    @MainActor private func localAutomaticConsentMatches(_ action: SharedWorkoutAction,
        context: SharedWorkoutActionContext, workoutID: UUID) -> Bool {
        guard scenePhase == .active, social.currentUserID == context.userID,
              social.recordingWorkoutSessionID == context.sessionID,
              recorder.recordingAccountID == context.userID,
              let workout = recorder.active, workout.id == workoutID,
              workout.sharedCardioHoldAtBoundaries == true,
              let consent = action.payload.automaticCardioConsent,
              let local = workout.automaticCardioConsentID else { return false }
        return action.senderID == context.userID ? consent.sender == local :
            action.recipientID == context.userID && consent.recipient == local
    }

    @MainActor private func automaticPeerConsent(_ context: SharedWorkoutActionContext,
        boundary: SharedWorkoutCardioBoundary) async -> UUID? {
        guard let room = context.sessionID else { return nil }
        await socialCompanion.refresh(sessionID: room, includeChat: false)
        guard !Task.isCancelled, social.currentUserID == context.userID,
              social.recordingWorkoutSessionID == room, socialCompanion.errorMessage == nil else { return nil }
        let now = Date()
        return socialCompanion.liveStates.first {
            $0.sessionID == room && $0.userID == context.partnerID &&
            (-3...10).contains(now.timeIntervalSince($0.updatedAt)) &&
            $0.payload.readyCardioBoundary == boundary
        }?.payload.automaticCardioConsentID
    }

    @MainActor private func peerAutomaticConsentMatches(_ action: SharedWorkoutAction,
        context: SharedWorkoutActionContext, boundary: SharedWorkoutCardioBoundary) async -> Bool {
        guard let consent = action.payload.automaticCardioConsent,
              let peer = await automaticPeerConsent(context, boundary: boundary) else { return false }
        return action.senderID == context.userID ? consent.recipient == peer :
            action.recipientID == context.userID && consent.sender == peer
    }

    @MainActor private func negotiateAutomaticCardioBoundary(_ boundary: SharedWorkoutCardioBoundary,
        rows: [SharedWorkoutAction], context: SharedWorkoutActionContext, workoutID: UUID) async {
        guard let room = context.sessionID, scenePhase == .active,
              let workout = recorder.active, workout.id == workoutID,
              workout.sharedCardioHoldAtBoundaries == true,
              let local = workout.automaticCardioConsentID,
              let peer = await automaticPeerConsent(context, boundary: boundary),
              !Task.isCancelled, scenePhase == .active,
              recorder.active?.id == workoutID, recorder.active?.automaticCardioConsentID == local,
              recorder.active?.sharedCardioBoundary() == boundary,
              SharedWorkoutActionContext.current(social: social, sessionID: room) == context else { return }
        let now = Date()
        let clocks = rows.filter { $0.sessionID == room && $0.isClock }
        if let pending = clocks.first(where: { $0.status == "pending" }) {
            guard pending.recipientID == context.userID, pending.payload.cardioBoundary == boundary,
                  pending.payload.automaticCardioConsent?.permits(userID: context.userID,
                    senderID: pending.senderID, recipientID: pending.recipientID, local: local, peer: peer) == true,
                  !SharedWorkoutClockExit.contains(pending.id, context: context) else { return }
            // Recheck the local opt-in immediately before accepting.
            guard localAutomaticConsentMatches(pending, context: context, workoutID: workoutID) else { return }
            try? await SharedWorkoutActionAPI.respond(context, action: pending, status: "accepted")
            if !localAutomaticConsentMatches(pending, context: context, workoutID: workoutID) {
                SharedWorkoutClockExit.record(pending.id, context: context)
            }
            return
        }
        // Exactly one athlete proposes. The existing DB uniqueness constraint
        // rejects concurrent manual requests. Never retry a declined boundary
        // for the same pair of consent IDs.
        guard context.userID.uuidString < context.partnerID.uuidString else { return }
        let consent = SharedCardioAutomaticConsent(sender: local, recipient: peer)
        guard !clocks.contains(where: { $0.payload.cardioBoundary == boundary &&
            $0.payload.automaticCardioConsent == consent }) else { return }
        if let previous = clocks.first(where: { $0.status == "accepted" }) {
            guard previous.payload.automaticCardioConsent == consent,
                  previous.clockCanBeReplaced(at: now) else { return }
            do { try await SharedWorkoutActionAPI.respond(context, action: previous, status: "cancelled") }
            catch { return }
        }
        guard !Task.isCancelled, scenePhase == .active,
              social.recordingWorkoutSessionID == room, social.currentUserID == context.userID,
              recorder.active?.id == workoutID, recorder.active?.automaticCardioConsentID == local,
              recorder.active?.sharedCardioBoundary() == boundary else { return }
        let title = ATHLTHLocalization.choose(english: "Start together", norwegian: "Start sammen")
        if let proposed = try? await SharedWorkoutActionAPI.propose(context, kind: "clock",
            payload: .init(title: String((title + ": " + boundary.nextTitle).prefix(120)),
                           duration: 5, cardioBoundary: boundary, automaticCardioConsent: consent)),
           !localAutomaticConsentMatches(proposed, context: context, workoutID: workoutID) {
            SharedWorkoutClockExit.record(proposed.id, context: context)
        }
    }

    private func publishLivePointIfNeeded() async {
        guard let workout = recorder.active,
              workout.resumedAt != nil,
              let lastPoint =
                workout.points.last?
                    .location
        else {
            return
        }

        if realtime.currentSession == nil {
            guard social.privacy?
                    .shareLiveWorkoutLocation ==
                    true
            else {
                return
            }

            let visibility =
                ATHLTHLiveWorkoutVisibility(
                    rawValue:
                        social.privacy?
                            .liveLocationVisibility ??
                        "followers"
                ) ?? .followers

            _ = await realtime
                .beginLiveWorkout(
                    title: workout.title,
                    activity:
                        workout.walking
                            ? "walking"
                            : "running",
                    visibility: visibility,
                    routeKey:
                        workout
                            .plannedComparisonRouteID,
                    routeDistanceMeters:
                        workout
                            .plannedRouteDistanceKilometers
                            .map {
                                max(
                                    $0 * 1_000,
                                    0
                                )
                            },
                    routeTitle:
                        workout
                            .plannedRouteTitle
                )
        }

        await realtime.publishLocation(
            lastPoint,
            distanceMeters:
                workout.distanceMeters,
            elapsedSeconds:
                workout.elapsed(at: Date()),
            routeProgressPercent:
                workout.routeProgressPercent,
            routeDeviationMeters:
                workout.routeDeviationMeters,
            routeKey:
                workout
                    .plannedComparisonRouteID,
            routeDistanceMeters:
                workout
                    .plannedRouteDistanceKilometers
                    .map {
                        max(
                            $0 * 1_000,
                            0
                        )
                    },
            routeTitle:
                workout
                    .plannedRouteTitle
        )
    }
}



private struct IPhoneAudioCoachLiveSheet: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var audioOutputName: String?
    @State private var showDetailedOptions = false
    @EnvironmentObject private var recorder: IPhoneWorkoutStore
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss

    private var configuration: WatchAudioCoachConfiguration {
        recorder.active?.audioCoachConfiguration ?? .disabled
    }

    private var selectedExperience: ATHLTHCoachExperiencePreset? {
        ATHLTHCoachExperiencePreset.allCases.first { preset in
            ATHLTHCoachContentLevel.matching(configuration) == preset.contentLevel
                && configuration.timeIntervalSeconds == nil
                && abs((configuration.distanceIntervalMeters ?? -1)
                    - preset.distanceIntervalKilometers * 1_000) < 0.01
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                ATHLTHPlusFeatureGate(
                    feature: .audioCoach,
                    title: "Audio Coach · ATHLTH+",
                    message: ATHLTHLocalization.choose(
                        english: "Live spoken workout updates are part of ATHLTH+.",
                        norwegian: "Talte oppdateringer under trening er en del av ATHLTH+."
                    )
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        coachCard {
                            HStack(spacing: 12) {
                                Image(systemName: "waveform")
                                    .font(.title2)
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Audio Coach").font(.headline)
                                    Text(ATHLTHLocalization.choose(
                                        english: "Only for this workout",
                                        norwegian: "Gjelder bare denne økten"
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("Audio Coach", isOn: enabledBinding)
                                    .labelsHidden()
                                    .tint(ATHLTHTheme.accentDeep)
                            }
                        }

                        if configuration.enabled {
                            coachCard {
                                HStack(spacing: 11) {
                                    Image(systemName: "airpodspro")
                                        .font(.title2)
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(ATHLTHLocalization.choose(
                                            english: "Audio output",
                                            norwegian: "Lydutgang"
                                        ))
                                        .font(.subheadline.weight(.semibold))
                                        Text(audioOutputName ??
                                            ATHLTHLocalization.choose(
                                                english: "System output",
                                                norwegian: "Systemets lydutgang"
                                            )
                                        )
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHTheme.mutedText)
                                        .lineLimit(1)
                                    }
                                    Spacer(minLength: 5)
                                    ATHLTHAudioRouteControl(compact: true)
                                }
                                .accessibilityElement(children: .contain)
                            }

                            coachCard {
                                VStack(alignment: .leading, spacing: 11) {
                                    HStack {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Last coach message",
                                                norwegian: "Siste coachbeskjed"
                                            ),
                                            systemImage: "text.bubble"
                                        )
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHTheme.primaryText)
                                        Spacer()
                                        Text(ATHLTHLocalization.choose(
                                            english: "This workout only",
                                            norwegian: "Kun denne økten"
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(ATHLTHTheme.mutedText)
                                    }

                                    Text(recorder.lastCoachMessage ??
                                        ATHLTHLocalization.choose(
                                            english: "No spoken message yet",
                                            norwegian: "Ingen beskjed ennå"
                                        )
                                    )
                                    .font(.subheadline)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                                    .lineLimit(3)

                                    TimelineView(.periodic(from: .now, by: 5)) { _ in
                                        Button {
                                            recorder.replayLastCoachMessage()
                                        } label: {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "Listen again",
                                                    norwegian: "Hør igjen"
                                                ),
                                                systemImage: "arrow.counterclockwise"
                                            )
                                            .font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity, minHeight: 43)
                                        }
                                        .buttonStyle(.bordered)
                                        .disabled(!recorder.canReplayLastCoachMessage)
                                    }
                                    Text(ATHLTHLocalization.choose(
                                        english: "Recent messages can be replayed for 45 seconds. Never stored.",
                                        norwegian: "Nylige beskjeder kan høres igjen i 45 sekunder. Lagres ikke."
                                    ))
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                                }
                            }

                            coachCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack(spacing: 10) {
                                        Image(systemName:
                                            recorder.coachSpeechPaused
                                                ? "speaker.slash.circle.fill"
                                                : "waveform.circle.fill"
                                        )
                                        .foregroundStyle(
                                            recorder.coachSpeechPaused
                                                ? ATHLTHTheme.mutedText
                                                : ATHLTHTheme.accentDeep
                                        )
                                        .font(.title2)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(ATHLTHLocalization.choose(
                                                english: "Live voice control",
                                                norwegian: "Talekontroll under økten"
                                            ))
                                            .font(.subheadline.weight(.semibold))
                                            Text(ATHLTHLocalization.choose(
                                                english: recorder.coachSpeechPaused
                                                    ? "Voice paused · workout keeps recording"
                                                    : "Voice on · workout keeps recording",
                                                norwegian: recorder.coachSpeechPaused
                                                    ? "Tale pauset · økten registreres videre"
                                                    : "Tale aktiv · økten registreres videre"
                                            ))
                                            .font(.caption)
                                            .foregroundStyle(ATHLTHTheme.mutedText)
                                        }
                                    }
                                    HStack(spacing: 9) {
                                        Button {
                                            recorder.setCoachSpeechPaused(
                                                !recorder.coachSpeechPaused
                                            )
                                        } label: {
                                            Label(
                                                recorder.coachSpeechPaused
                                                    ? ATHLTHLocalization.choose(
                                                        english: "Resume voice",
                                                        norwegian: "Fortsett tale"
                                                    )
                                                    : ATHLTHLocalization.choose(
                                                        english: "Pause voice",
                                                        norwegian: "Pause tale"
                                                    ),
                                                systemImage: recorder.coachSpeechPaused
                                                    ? "play.fill"
                                                    : "pause.fill"
                                            )
                                            .frame(maxWidth: .infinity, minHeight: 45)
                                        }
                                        .buttonStyle(.bordered)
                                        .accessibilityHint(ATHLTHLocalization.choose(
                                            english: "Does not pause workout recording",
                                            norwegian: "Pauser ikke treningsregistreringen"
                                        ))

                                        Button {
                                            recorder.announceCoachStatusNow()
                                        } label: {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "Status now",
                                                    norwegian: "Status nå"
                                                ),
                                                systemImage: "waveform"
                                            )
                                            .frame(maxWidth: .infinity, minHeight: 45)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(ATHLTHTheme.accentDeep)
                                        .disabled(recorder.coachSpeechPaused)
                                    }
                                    .font(.subheadline.weight(.semibold))
                                }
                            }

                            coachCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "waveform.path")
                                            .foregroundStyle(ATHLTHTheme.accentDeep)
                                        Text(ATHLTHLocalization.choose(
                                            english: "How much guidance?",
                                            norwegian: "Hvor mye veiledning?"
                                        ))
                                        .font(.headline)
                                    }
                                    HStack(spacing: 7) {
                                        ForEach(ATHLTHCoachExperiencePreset.allCases) { preset in
                                            Button {
                                                update { value in
                                                    value = preset.contentLevel.applying(to: value)
                                                    value.distanceIntervalMeters =
                                                        preset.distanceIntervalKilometers * 1_000
                                                    value.timeIntervalSeconds = nil
                                                }
                                            } label: {
                                                VStack(spacing: 4) {
                                                    Text(preset.title)
                                                        .font(.subheadline.weight(.semibold))
                                                    Text(preset.subtitle)
                                                        .font(.caption2)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.center)
                                                        .minimumScaleFactor(0.85)
                                                }
                                                .frame(maxWidth: .infinity, minHeight: 66)
                                                .foregroundStyle(selectedExperience == preset
                                                    ? Color.white : ATHLTHTheme.primaryText)
                                                .background(selectedExperience == preset
                                                    ? ATHLTHTheme.accentDeep : ATHLTHTheme.canvasBottom,
                                                    in: RoundedRectangle(cornerRadius: 13))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityAddTraits(
                                                selectedExperience == preset ? .isSelected : []
                                            )
                                        }
                                    }
                                    if selectedExperience == nil {
                                        Text(ATHLTHLocalization.choose(
                                            english: "Your custom settings are preserved until you choose a level.",
                                            norwegian: "Ditt tilpassede oppsett beholdes til du velger et nivå."
                                        ))
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHTheme.mutedText)
                                    }
                                    HStack(spacing: 8) {
                                        ForEach([
                                            ATHLTHCoachSpeechStyle.balanced,
                                            .motivating
                                        ]) { style in
                                            Button {
                                                update { $0.speechStyle = style }
                                            } label: {
                                                Label(style.title, systemImage: style == .motivating
                                                    ? "flame.fill" : "waveform")
                                                    .font(.caption.weight(.semibold))
                                                    .frame(maxWidth: .infinity, minHeight: 42)
                                                    .foregroundStyle((configuration.speechStyle ?? .balanced) == style
                                                        ? Color.white : ATHLTHTheme.primaryText)
                                                    .background((configuration.speechStyle ?? .balanced) == style
                                                        ? ATHLTHTheme.accentDeep : ATHLTHTheme.canvasBottom,
                                                        in: RoundedRectangle(cornerRadius: 13))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }

                                    Button {
                                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                            showDetailedOptions.toggle()
                                        }
                                    } label: {
                                        HStack {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "More settings",
                                                    norwegian: "Flere innstillinger"
                                                ),
                                                systemImage: "slider.horizontal.3"
                                            )
                                            Spacer()
                                            Image(systemName: showDetailedOptions
                                                ? "chevron.up" : "chevron.down")
                                        }
                                        .font(.subheadline.weight(.semibold))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if showDetailedOptions {
                            coachCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "quote.bubble")
                                            .foregroundStyle(ATHLTHTheme.accentDeep)
                                        Text(ATHLTHLocalization.choose(
                                            english: "Speaking style",
                                            norwegian: "Talemåte"
                                        ))
                                        .font(.headline)
                                    }
                                    LazyVGrid(
                                        columns: [
                                            GridItem(.flexible(), spacing: 8),
                                            GridItem(.flexible(), spacing: 8)
                                        ],
                                        spacing: 8
                                    ) {
                                        ForEach(ATHLTHCoachSpeechStyle.allCases) { style in
                                            Button {
                                                update { $0.speechStyle = style }
                                            } label: {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(style.title)
                                                        .font(.subheadline.weight(.semibold))
                                                    Text(style.subtitle)
                                                        .font(.caption2)
                                                        .lineLimit(2)
                                                        .frame(
                                                            maxWidth: .infinity,
                                                            alignment: .leading
                                                        )
                                                }
                                                .foregroundStyle(
                                                    (configuration.speechStyle ?? .balanced) == style
                                                        ? Color.white
                                                        : ATHLTHTheme.primaryText
                                                )
                                                .frame(maxWidth: .infinity, minHeight: 54)
                                                .padding(10)
                                                .background(
                                                    (configuration.speechStyle ?? .balanced) == style
                                                        ? ATHLTHTheme.accentDeep
                                                        : ATHLTHTheme.canvasBottom,
                                                    in: RoundedRectangle(cornerRadius: 13)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    Text(ATHLTHLocalization.choose(
                                        english: "Only for this workout. Does not affect message frequency.",
                                        norwegian: "Kun denne økten. Påvirker ikke talefrekvensen."
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                                }
                            }

                            coachCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Frequency", norwegian: "Hvor ofte?"
                                    ))
                                    .font(.headline)
                                    Toggle(
                                        ATHLTHLocalization.choose(
                                            english: "By distance", norwegian: "Etter distanse"
                                        ),
                                        isOn: distanceTriggerBinding
                                    )
                                    if configuration.distanceIntervalMeters != nil {
                                        Stepper(
                                            distanceIntervalTitle,
                                            value: distanceIntervalBinding,
                                            in: 250...10_000,
                                            step: 250
                                        )
                                    }
                                    Divider()
                                    Toggle(
                                        ATHLTHLocalization.choose(
                                            english: "By time", norwegian: "Etter tid"
                                        ),
                                        isOn: timeTriggerBinding
                                    )
                                    if configuration.timeIntervalSeconds != nil {
                                        Stepper(
                                            timeIntervalTitle,
                                            value: timeIntervalBinding,
                                            in: 60...3_600,
                                            step: 60
                                        )
                                    }
                                }
                                .tint(ATHLTHTheme.accentDeep)
                            }

                            coachCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "What should I hear?",
                                        norwegian: "Hva skal coachen si?"
                                    ))
                                    .font(.headline)
                                    coachToggle(
                                        ATHLTHLocalization.choose(
                                            english: "Distance", norwegian: "Distanse"
                                        ), \.announceDistance
                                    )
                                    coachToggle(
                                        ATHLTHLocalization.choose(
                                            english: "Elapsed time", norwegian: "Tid"
                                        ), \.announceElapsedTime
                                    )
                                    coachToggle(
                                        ATHLTHLocalization.choose(
                                            english: "Average pace",
                                            norwegian: "Gjennomsnittstempo"
                                        ), \.announceAveragePace
                                    )
                                    if recorder.active?.plannedRouteTitle != nil {
                                        coachToggle(
                                            ATHLTHLocalization.choose(
                                                english: "Distance remaining",
                                                norwegian: "Gjenstående rute"
                                            ), \.announceRemainingRouteDistance
                                        )
                                    }
                                    coachToggle(
                                        ATHLTHLocalization.choose(
                                            english: "Clock time", norwegian: "Klokkeslett"
                                        ), \.announceClockTime
                                    )
                                    Toggle(
                                        ATHLTHLocalization.choose(
                                            english: "Lower music while speaking",
                                            norwegian: "Demp musikk når coachen snakker"
                                        ),
                                        isOn: duckBinding
                                    )
                                }
                                .tint(ATHLTHTheme.accentDeep)
                            }
                            }
                        }

                        NavigationLink {
                            ATHLTHAudioCoachSettingsView()
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "slider.horizontal.3")
                                Text(ATHLTHLocalization.choose(
                                    english: "Voice and default settings",
                                    norwegian: "Stemme og standardinnstillinger"
                                ))
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .padding(15)
                            .background(
                                Color.white,
                                in: RoundedRectangle(cornerRadius: 17)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                }
            }
            .background(ATHLTHTheme.canvasBottom.ignoresSafeArea())
            .navigationTitle("Audio Coach")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                audioOutputName = AVAudioSession.sharedInstance()
                    .currentRoute.outputs.first?.portName
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: AVAudioSession.routeChangeNotification
                )
            ) { _ in
                audioOutputName = AVAudioSession.sharedInstance()
                    .currentRoute.outputs.first?.portName
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) { dismiss() }
                }
            }
        }
    }

    private func coachCard<Content: View>(
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        content()
            .padding(16)
            .background(
                Color.white.opacity(0.96),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.black.opacity(0.045), lineWidth: 1)
            }
    }

    private func update(
        _ change: (inout WatchAudioCoachConfiguration) -> Void
    ) {
        guard recorder.active != nil else { return }
        var next = configuration
        change(&next)
        recorder.updateAudioCoachDuringWorkout(next)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { configuration.enabled },
            set: { enabled in
                if enabled {
                    var next = configuration
                    if next.distanceIntervalMeters == nil &&
                        next.timeIntervalSeconds == nil &&
                        !next.announceDistance &&
                        !next.announceElapsedTime &&
                        !next.announceAveragePace {
                        var draft = AudioCoachDraft()
                        draft.load(from: settings)
                        draft.enabled = true
                        next = draft.configuration()
                    }
                    next.enabled = true
                    recorder.updateAudioCoachDuringWorkout(next)
                } else {
                    update { $0.enabled = false }
                }
            }
        )
    }

    private var distanceTriggerBinding: Binding<Bool> {
        Binding(
            get: { configuration.distanceIntervalMeters != nil },
            set: { enabled in
                update { $0.distanceIntervalMeters = enabled ? 1_000 : nil }
            }
        )
    }

    private var distanceIntervalBinding: Binding<Double> {
        Binding(
            get: { configuration.distanceIntervalMeters ?? 1_000 },
            set: { value in
                update { $0.distanceIntervalMeters = value }
            }
        )
    }

    private var distanceIntervalTitle: String {
        ATHLTHLocalization.format(
            english: "Every %.2f km",
            norwegian: "Hver %.2f km",
            (configuration.distanceIntervalMeters ?? 1_000) / 1_000
        )
    }

    private var timeTriggerBinding: Binding<Bool> {
        Binding(
            get: { configuration.timeIntervalSeconds != nil },
            set: { enabled in
                update { $0.timeIntervalSeconds = enabled ? 600 : nil }
            }
        )
    }

    private var timeIntervalBinding: Binding<Double> {
        Binding(
            get: { configuration.timeIntervalSeconds ?? 600 },
            set: { value in
                update { $0.timeIntervalSeconds = value }
            }
        )
    }

    private var timeIntervalTitle: String {
        let minutes = Int((configuration.timeIntervalSeconds ?? 600) / 60)
        return ATHLTHLocalization.choose(
            english: "Every \(minutes) min",
            norwegian: "Hvert \(minutes). minutt"
        )
    }

    private func coachToggle(
        _ title: String,
        _ keyPath: WritableKeyPath<WatchAudioCoachConfiguration, Bool>
    ) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { configuration[keyPath: keyPath] },
                set: { value in
                    update { $0[keyPath: keyPath] = value }
                }
            )
        )
    }

    private var duckBinding: Binding<Bool> {
        Binding(
            get: { configuration.shouldDuckOtherAudio },
            set: { value in
                update { $0.duckOtherAudio = value }
            }
        )
    }
}

struct TreadmillInclineEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let onSave: (Double) -> Void
    @State private var value: Double

    init(
        initialValue: Double,
        onSave: @escaping (Double) -> Void
    ) {
        self.onSave = onSave
        _value = State(
            initialValue:
                min(
                    max(initialValue, 0),
                    20
                )
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    ATHLTHLocalization.choose(
                        english: "Treadmill",
                        norwegian: "Tredemølle"
                    )
                ) {
                    Stepper(
                        value: $value,
                        in: 0...20,
                        step: 0.5
                    ) {
                        HStack {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Incline",
                                    norwegian: "Stigning"
                                )
                            )

                            Spacer()

                            Text(
                                String(
                                    format:
                                        "%.1f%%",
                                    value
                                )
                            )
                            .monospacedDigit()
                            .foregroundStyle(
                                .secondary
                            )
                        }
                    }

                    Slider(
                        value: $value,
                        in: 0...20,
                        step: 0.5
                    )
                }

                Section {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "You can change incline while the workout is running or correct it after the workout. The value is stored with the workout.",
                            norwegian:
                                "Du kan endre stigning mens økten pågår eller korrigere den etter økten. Verdien lagres med økten."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Incline",
                    norwegian: "Stigning"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Save",
                            norwegian: "Lagre"
                        )
                    ) {
                        onSave(value)
                        dismiss()
                    }
                }
            }
        }
    }
}


/// Quickly log the belt speed actually displayed on a treadmill. This
/// sheet intentionally has no nested scroll view: large one-tap presets
/// remain usable while running, with a separate pre-workout setup sheet.
struct TreadmillSpeedEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("athlth.treadmill.presetCount") private var presetCount = 4
    @AppStorage("athlth.treadmill.presetSpeeds") private var presetSpeeds = "6,8,10,12,14,16"
    @State private var customSpeedText: String
    @State private var showingPresetSetup = false
    let onSave: (Double) -> Void
    let onHistorySave: (Double) -> Void
    let allowsHistoryOnly: Bool

    init(initialValue: Double, allowsHistoryOnly: Bool = false,
         onSave: @escaping (Double) -> Void,
         onHistorySave: @escaping (Double) -> Void) {
        _customSpeedText = State(initialValue: initialValue > 0
            ? String(format: "%.1f", initialValue) : "")
        self.allowsHistoryOnly = allowsHistoryOnly
        self.onSave = onSave
        self.onHistorySave = onHistorySave
    }

    private var speeds: [Double] {
        ATHLTHTreadmillQuickSpeedPresets.parse(presetSpeeds)
    }

    private var manualSpeed: Double? {
        guard let speed = Double(customSpeedText.replacingOccurrences(of: ",", with: ".")),
              speed.isFinite, (0.1...30).contains(speed) else { return nil }
        return (speed * 10).rounded() / 10
    }

    private func apply(_ speed: Double, historyOnly: Bool = false) {
        if historyOnly { onHistorySave(speed) } else { onSave(speed) }
        dismiss()
    }

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                let tight = area.size.height < 345
                VStack(alignment: .leading, spacing: tight ? 7 : 12) {
                    Text(ATHLTHLocalization.choose(
                        english: "Tap the treadmill's current speed",
                        norwegian: "Trykk på farten mølla viser"
                    ))
                    .font(.headline)
                    .lineLimit(2)
                    Text(ATHLTHLocalization.choose(
                        english: "Logged from the second you tap, not sent to the machine.",
                        norwegian: "Lagres fra sekundet du trykker – styrer ikke mølla."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    LazyVGrid(columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ], spacing: tight ? 5 : 8) {
                        ForEach(Array(speeds.prefix(
                            ATHLTHTreadmillQuickSpeedPresets.count(presetCount)
                        ).enumerated()), id: \.offset) { item in
                            Button {
                                apply(item.element)
                            } label: {
                                Text(String(format: "%.1f km/t", item.element))
                                    .font(.system(size: tight ? 15 : 19,
                                                  weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .frame(maxWidth: .infinity,
                                           minHeight: tight ? 35 : 43)
                            }
                            .buttonStyle(.bordered)
                            .tint(ATHLTHTheme.accentDeep)
                            .accessibilityIdentifier("athlth-treadmill-preset-\(item.offset)")
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(
                            ATHLTHLocalization.choose(
                                english: "Custom km/h", norwegian: "Egen fart km/t"
                            ),
                            text: $customSpeedText
                        )
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("athlth-treadmill-custom-speed")
                        Button(ATHLTHLocalization.choose(
                            english: "Apply", norwegian: "Bruk"
                        )) {
                            if let manualSpeed { apply(manualSpeed) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(manualSpeed == nil)
                    }

                    if allowsHistoryOnly, let manualSpeed {
                        Button(ATHLTHLocalization.choose(
                            english: "Save as reference (no distance change)",
                            norwegian: "Lagre som referanse (ingen distanseendring)"
                        )) { apply(manualSpeed, historyOnly: true) }
                        .font(.caption2)
                    }
                    Spacer(minLength: 0)
                    Button {
                        showingPresetSetup = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Configure quick speeds before your run",
                            norwegian: "Tilpass hurtigfartene før økten"
                        ), systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(.vertical, 5)
                }
                .padding(.horizontal, 16)
                .padding(.top, tight ? 4 : 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .topLeading)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Treadmill speed", norwegian: "Møllefart"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) { dismiss() }
                }
            }
            .sheet(isPresented: $showingPresetSetup) {
                TreadmillQuickSpeedPresetSetupView()
                    .presentationDetents([.large])
            }
        }
    }
}

enum ATHLTHTreadmillQuickSpeedPresets {
    static func count(_ requested: Int) -> Int { min(max(requested, 2), 6) }

    static func parse(_ saved: String) -> [Double] {
        let values = saved.split(separator: ",").compactMap { Double($0) }
            .filter { $0.isFinite && (0.1...30).contains($0) }
        return values.count == 6 ? values : [6, 8, 10, 12, 14, 16]
    }
}

/// Adjust preset count and values *before* training. Separating settings
/// keeps the live speed picker one screen high, even on smaller iPhones.
struct TreadmillQuickSpeedPresetSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("athlth.treadmill.presetCount") private var presetCount = 4
    @AppStorage("athlth.treadmill.presetSpeeds") private var presetSpeeds = "6,8,10,12,14,16"

    private var speeds: [Double] {
        ATHLTHTreadmillQuickSpeedPresets.parse(presetSpeeds)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(
                        ATHLTHLocalization.format(
                            english: "%d quick speeds", norwegian: "%d hurtigfarter",
                            ATHLTHTreadmillQuickSpeedPresets.count(presetCount)
                        ),
                        value: $presetCount, in: 2...6
                    )
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "Pick the buttons you want available while running.",
                        norwegian: "Velg knappene du vil ha tilgjengelig mens du løper."
                    ))
                }
                Section(ATHLTHLocalization.choose(
                    english: "Preset speeds", norwegian: "Forhåndsvalgte hastigheter"
                )) {
                    ForEach(0..<ATHLTHTreadmillQuickSpeedPresets.count(presetCount),
                            id: \.self) { i in
                        Stepper(
                            String(format: "%.1f km/t", speeds[i]),
                            value: Binding(
                                get: { speeds[i] },
                                set: { newValue in
                                    var updated = speeds
                                    updated[i] = min(max(
                                        (newValue * 10).rounded() / 10, 0.1
                                    ), 30)
                                    presetSpeeds = updated.map {
                                        String(format: "%.1f", $0)
                                    }.joined(separator: ",")
                                }
                            ),
                            in: 0.1...30, step: 0.5
                        )
                    }
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Quick speeds", norwegian: "Hurtigfarter"
            ))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) { dismiss() }
                }
            }
        }
    }
}


/// Historical correction edits user-reported segments, not HealthKit sensor
/// readings. All timestamps are active workout seconds, excluding pauses.
private struct TreadmillSpeedHistoryCorrectionView: View {
    @Environment(\.dismiss) private var dismiss
    let workout: PhoneWorkout
    let onSave: ([PhoneTreadmillSpeedEntry]) -> Void

    @State private var entries: [PhoneTreadmillSpeedEntry]

    init(workout: PhoneWorkout,
         onSave: @escaping ([PhoneTreadmillSpeedEntry]) -> Void) {
        self.workout = workout
        self.onSave = onSave
        let total = max(workout.elapsed(at: workout.end ?? Date()), 1)
        let estimated = min(max(
            workout.treadmillSpeedKilometersPerHour ??
            workout.distanceMeters / total * 3.6, 0), 30)
        _entries = State(initialValue:
            (workout.treadmillSpeedHistory?.isEmpty == false
                ? workout.treadmillSpeedHistory!
                : [PhoneTreadmillSpeedEntry(
                    activeElapsedSeconds: 0,
                    kilometersPerHour: estimated
                  )])
        )
    }

    private var duration: Double {
        max(1, workout.elapsed(at: workout.end ?? Date()))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(entries.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text(ATHLTHLocalization.format(
                                    english: "From %.0f s", norwegian: "Fra %.0f sek",
                                    entries[index].activeElapsedSeconds
                                ))
                                .font(.caption.weight(.semibold))
                                Spacer()
                                if entries.count > 1 {
                                    Button(role: .destructive) {
                                        entries.remove(at: index)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Stepper(
                                ATHLTHLocalization.format(
                                    english: "%.1f km/h", norwegian: "%.1f km/t",
                                    entries[index].kilometersPerHour
                                ),
                                value: Binding(
                                    get: { entries[index].kilometersPerHour },
                                    set: { speed in
                                        entries[index] = PhoneTreadmillSpeedEntry(
                                            activeElapsedSeconds:
                                                entries[index].activeElapsedSeconds,
                                            kilometersPerHour: speed
                                        )
                                    }
                                ), in: 0...30, step: 0.1
                            )
                            Stepper(
                                ATHLTHLocalization.format(
                                    english: "Start %.0f s", norwegian: "Start %.0f sek",
                                    entries[index].activeElapsedSeconds
                                ),
                                value: Binding(
                                    get: { entries[index].activeElapsedSeconds },
                                    set: { seconds in
                                        entries[index] = PhoneTreadmillSpeedEntry(
                                            activeElapsedSeconds: seconds,
                                            kilometersPerHour:
                                                entries[index].kilometersPerHour
                                        )
                                    }
                                ), in: 0...duration, step: 5
                            )
                            .font(.caption)
                        }
                    }
                    Button {
                        entries.append(PhoneTreadmillSpeedEntry(
                            activeElapsedSeconds: duration / 2,
                            kilometersPerHour:
                                entries.last?.kilometersPerHour ?? 0
                        ))
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Add a speed change", norwegian: "Legg til fartsendring"
                        ), systemImage: "plus")
                    }
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "Changes recalculate estimated treadmill distance in ATHLTH. They do not silently rewrite Apple Health.",
                        norwegian: "Endringer beregner anslått mølledistanse på nytt i ATHLTH. Apple Health endres ikke automatisk."
                    ))
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Correct treadmill speed", norwegian: "Korriger møllefart"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Save", norwegian: "Lagre"
                    )) {
                        onSave(entries)
                        dismiss()
                    }
                }
            }
        }
    }
}


/// Rendering only. The recorder retains every original GPS sample for
/// distance, pace, HealthKit export and replay. No metric uses these points.
final class ATHLTHLiveRouteDisplayProjection {
    private let plannedMemo = ATHLTHProjectionMemo<[RouteCoordinate], [CLLocationCoordinate2D]>()
    private let recordedMemo = ATHLTHProjectionMemo<[PhoneRoutePoint], [CLLocationCoordinate2D]>()

    func planned(_ points: [RouteCoordinate]) -> [CLLocationCoordinate2D] {
        plannedMemo.value(for: points) {
            let ordered = points.sorted { $0.sequence < $1.sequence }
            return Self.sample(ordered, limit: 800) { $0.coordinate }
        }
    }

    func recorded(_ points: [PhoneRoutePoint]) -> [CLLocationCoordinate2D] {
        recordedMemo.value(for: points) {
            Self.sample(points, limit: 600) {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
        }
    }

    private static func sample<Point>(_ points: [Point], limit: Int,
                                      coordinate: (Point) -> CLLocationCoordinate2D) -> [CLLocationCoordinate2D] {
        guard points.count > limit else { return points.map(coordinate) }
        // Uniform sample across the full path, retaining both endpoints
        // and enforcing the actual display budget even at 601/801 points.
        return (0..<limit).map { index in
            let offset = Int((Double(index) * Double(points.count - 1) / Double(limit - 1)).rounded())
            return coordinate(points[offset])
        }
    }
}

private func soloGhostOutcome(_ outcome: ATHLTHSoloGhostComparison.Outcome) -> String {
    switch outcome {
    case .ahead: return "Du slo ghosten"
    case .behind: return "Ghosten vant"
    case .tied: return "Uavgjort"
    case .incomplete: return "Målet ble ikke fullført"
    }
}
