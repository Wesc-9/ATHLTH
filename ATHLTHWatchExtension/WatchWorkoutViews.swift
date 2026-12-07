import MapKit
import SwiftUI
import WatchKit

struct WatchWorkoutStartView: View {
    @EnvironmentObject private var workoutManager: WatchWorkoutManager

    let route: WatchRouteTransfer?
    var otherActivitiesOnly = false
    @State private var showingMoreActivities = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let route {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(route.title)
                            .font(.headline)
                        Text(String(format: "%.1f km route", route.distanceKilometers))
                            .font(.caption2)
                            .foregroundStyle(WatchTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .watchSurface()
                }

                if !otherActivitiesOnly {
                    WatchPetSelectionButton()
                    workoutButton(.running)
                    workoutButton(.walking)
                }

                if otherActivitiesOnly {
                    workoutButton(.other, sports: true)
                    workoutButton(.other)
                    workoutButton(.cycling)
                    workoutButton(.hiit)
                    workoutButton(.functional)
                    workoutButton(.rowing)
                    workoutButton(.stairClimbing)
                    workoutButton(.yoga)
                } else if route == nil {
                    workoutButton(.strength)

                    Button {
                        showingMoreActivities.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "More activities",
                                    norwegian: "Flere aktiviteter"
                                ),
                                systemImage: "square.grid.2x2"
                            )
                            .font(.system(size: 12, weight: .bold))
                            Spacer(minLength: 0)
                            Image(systemName:
                                showingMoreActivities
                                    ? "chevron.up" : "chevron.down"
                            )
                            .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(WatchTheme.textPrimary)
                        .padding(10)
                        .watchSurface(radius: 16)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "More activities",
                        norwegian: "Flere aktiviteter"
                    ))
                    .accessibilityValue(showingMoreActivities
                        ? ATHLTHLocalization.choose(
                            english: "Expanded", norwegian: "Utvidet"
                          )
                        : ATHLTHLocalization.choose(
                            english: "Collapsed", norwegian: "Lukket"
                          ))
                    .accessibilityAddTraits(.isButton)

                    if showingMoreActivities {
                        VStack(spacing: 8) {
                            workoutButton(.cycling)
                            workoutButton(.hiit)
                            workoutButton(.functional)
                            workoutButton(.rowing)
                            workoutButton(.stairClimbing)
                            workoutButton(.yoga)
                            workoutButton(.other)
                        }
                    }
                }

                if let errorMessage = workoutManager.errorMessage {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
        .background(WatchTheme.canvas.ignoresSafeArea())
        .navigationTitle(route == nil ? "Workout" : "Start Route")
    }

    @ViewBuilder
    private func workoutButton(_ kind: WatchWorkoutKind, sports: Bool = false) -> some View {
        Button {
            Task {
                await workoutManager.start(
                    kind: kind,
                    route: route,
                    isSports: sports
                )
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(WatchTheme.green.opacity(0.11))
                        .frame(width: 36, height: 36)

                    Image(systemName: sports ? "sportscourt.fill" : kind.systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(WatchTheme.green)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(sports ? ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett") : kind == .other ? ATHLTHLocalization.choose(english: "Free workout", norwegian: "Fri trening") : kind.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(WatchTheme.textPrimary)

                    Text(
                        kind.supportsDistanceMetric
                            ? "Heart rate · GPS · distance"
                            : "Heart rate · calories · duration"
                    )
                    .font(.system(size: 9))
                    .foregroundStyle(WatchTheme.muted)
                }

                Spacer()

                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WatchTheme.green)
            }
            .padding(11)
            .watchSurface()
        }
        .buttonStyle(.plain)
        .disabled(workoutManager.state == .preparing)
        .opacity(workoutManager.state == .preparing ? 0.6 : 1)
    }
}

struct WatchActiveWorkoutView: View {
    @EnvironmentObject private var workoutManager: WatchWorkoutManager
    @ObservedObject private var sharedProgressStore = WatchRouteStore.shared
    private var sharedProgress: WatchSharedWorkoutProgress? {
        guard let snapshot = sharedProgressStore.sharedWorkoutProgress,
              workoutManager.matchesSharedProgress(snapshot) else { return nil }
        return snapshot
    }
    @Environment(\.isLuminanceReduced)
    private var isLuminanceReduced
    @State private var selectedNonRunningPage = 0
    @State private var showingStrengthSetOptions = false
    @State private var showingStrengthSkipConfirmation = false
    @State private var showingStrengthWholeWorkoutPauseConfirmation = false

    var body: some View {
        Group {
            if workoutManager.state == .completed {
                ScrollView {
                    VStack(spacing: 10) {
                        completedContent
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
                }
            } else if workoutManager.kind == .running ||
                        workoutManager.kind == .walking {
                WatchRunWorkoutExperienceView()
                    .environmentObject(workoutManager)
            } else if isLuminanceReduced {
                WatchTrainingAlwaysOnDashboard()
                    .environmentObject(workoutManager)
            } else {
                TabView(
                    selection:
                        $selectedNonRunningPage
                ) {
                    if workoutManager.kind == .strength {
                        // Set/rest remains the first page. Additional pages
                        // are read-only and do not mutate the workout.
                        if workoutManager.strengthSession?.hasExercisePrescription != true {
                            WatchFreeStrengthPage().tag(0)
                        } else if workoutManager.strengthSession?.targetKindRaw == "time",
                           workoutManager.strengthSession?.isOpenEndedTimedSet != true,
                           workoutManager.strengthSession?.isResting != true,
                           workoutManager.strengthSession?.currentExerciseComplete != true {
                            WatchStrengthTimedSetPage()
                                .tag(0)
                            // Existing editor remains available for target,
                            // load and Digital Crown changes.
                            strengthOneScreenPage
                                .tag(1)
                        } else {
                            strengthOneScreenPage
                                .tag(0)
                        }

                        if workoutManager.strengthSession?.hasExercisePrescription == true {
                            WatchStrengthSessionStatusPage().tag(2)
                            WatchStrengthExerciseQueuePage().tag(3)
                        }

                        WatchStrengthPulsePage()
                            .tag(4)

                        WatchSpotifyRemotePage()
                            .tag(5)

                        nonRunningControlsPage
                            .tag(6)
                    } else {
                        ScrollView {
                            VStack(spacing: 10) {
                                activeContent
                            }
                            .padding(.horizontal, 8)
                            .padding(.bottom, 10)
                        }
                        .tag(0)

                        WatchSpotifyRemotePage()
                            .tag(1)

                        nonRunningControlsPage
                            .tag(2)
                    }
                }
                .tabViewStyle(.verticalPage)
            }
        }
        .background(
            Group {
                if isLuminanceReduced &&
                    workoutManager.state != .completed {
                    Color.black
                } else {
                    WatchTheme.canvas
                }
            }
            .ignoresSafeArea()
        )
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 2) {
                if !isLuminanceReduced, let sharedProgress {
                    WatchSharedWorkoutTrack(snapshot: sharedProgress)
                }
                if !isLuminanceReduced, let clock = workoutManager.sharedClockNotice,
                   clock.workoutID == workoutManager.activeWorkoutIdentity,
                   workoutManager.state == .running || workoutManager.state == .paused {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        if clock.visible(at: tick.date), let start = clock.startAt, let end = clock.endAt {
                            HStack(spacing: 4) {
                                Image(systemName: "timer")
                                Text(clock.title ?? "").lineLimit(1)
                                Spacer(minLength: 2)
                                Text(Duration.seconds(max(0, Int(ceil((tick.date < start ? start : end).timeIntervalSince(tick.date))))).formatted(.time(pattern: .minuteSecond)))
                                    .monospacedDigit().fontWeight(.semibold)
                                if clock.roomID != nil {
                                    Button {
                                        workoutManager.leaveSharedClock(clock)
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                            .frame(minWidth: 28, minHeight: 28)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Leave shared clock", norwegian: "Forlat felles klokke"))
                                }
                            }.font(.caption2).foregroundStyle(WatchTheme.accentDeep)
                                .padding(.horizontal, 6)
                        }
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if !isLuminanceReduced, let notice = workoutManager.sharedReactionNotice,
               notice.workoutID == workoutManager.activeWorkoutIdentity,
               Date().timeIntervalSince(notice.sentAt) <= 10,
               workoutManager.state == .running || workoutManager.state == .paused {
                Text(notice.emoji)
                    .font(.title2)
                    .padding(7)
                    .background(.ultraThinMaterial, in: Circle())
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Partner reaction", norwegian: "Reaksjon fra partner"))
                    .allowsHitTesting(false)
                    .task(id: notice.id) {
                        do { try await Task.sleep(for: .seconds(3)) } catch { return }
                        workoutManager.dismissSharedReactionNotice(notice.id)
                    }
            }
        }
        // Never expose the system's ambiguous X/back affordance while
        // HealthKit is recording. Finish is an explicit, confirmed action
        // on the metrics and controls pages instead.
        .navigationBarBackButtonHidden(workoutManager.state != .completed)
        .toolbar(workoutManager.state == .completed ? .visible : .hidden,
                 for: .navigationBar)
        .interactiveDismissDisabled(workoutManager.state != .completed)
        .onAppear {
            // A resumed Watch screen may have an older cached queue after
            // the iPhone adds exercises. Ask for the authoritative state.
            if workoutManager.kind == .strength {
                workoutManager.requestStrengthSnapshot()
            }
        }
        .onChange(of: workoutManager.strengthSession?.exerciseCount) { previous, current in
            if workoutManager.kind == .strength, let current,
               current != previous {
                // Return to the active set / rest card for newly added work.
                selectedNonRunningPage = 0
            }
        }
        .onChange(of: workoutManager.strengthSession?.isResting) { previous, current in
            // A new rest period is a meaningful phase change: show the
            // countdown, but never advance the set automatically.
            if workoutManager.kind == .strength && previous != true && current == true {
                selectedNonRunningPage = 0
            }
        }
        .onChange(of: workoutManager.strengthSession?.targetKindRaw) { previous, current in
            if workoutManager.kind == .strength && previous != current {
                selectedNonRunningPage = 0
            }
        }
        .sheet(
            isPresented:
                $showingStrengthSetOptions
        ) {
            strengthSetOptionsSheet
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Pause the entire workout?",
                norwegian: "Pause hele treningsøkten?"
            ),
            isPresented: $showingStrengthWholeWorkoutPauseConfirmation,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Pause whole workout",
                norwegian: "Pause hele økten"
            )) {
                workoutManager.pause()
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Apple Health recording will pause. Rest between sets does not require pausing the workout.",
                norwegian: "Registreringen i Apple Health pauses. Hvile mellom sett krever ikke at økten pauses."
            ))
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Skip this set?",
                norwegian: "Hoppe over dette settet?"
            ),
            isPresented: $showingStrengthSkipConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                ATHLTHLocalization.choose(
                    english: "Skip set",
                    norwegian: "Hopp over sett"
                ),
                role: .destructive
            ) {
                workoutManager.skipStrengthSet()
                showingStrengthSetOptions = false
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "The set will not count as completed or contribute to training volume.",
                norwegian: "Sett blir ikke registrert som fullført og teller ikke med i treningsvolumet."
            ))
        }
    }



    private var activeContent: some View {
        Group {
            if workoutManager.kind == .strength {
                strengthWorkoutHeader
            } else {
                VStack(spacing: 8) {
                    HStack {
                        Label(
                            workoutManager.kind.title,
                            systemImage: workoutManager.kind.systemImage
                        )
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(WatchTheme.green)

                        Spacer()

                        HStack(spacing: 4) {
                            Circle()
                                .fill(
                                    workoutManager.state == .paused
                                        ? Color.orange
                                        : WatchTheme.green
                                )
                                .frame(width: 6, height: 6)

                            Text(stateTitle)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(WatchTheme.muted)
                        }
                    }

                    Text(durationText(workoutManager.elapsedTime))
                        .font(
                            .system(
                                size: 34,
                                weight: .semibold,
                                design: .rounded
                            )
                        )
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                }
                .padding(11)
                .watchSurface(radius: 18)
            }

            if workoutManager.kind == .strength {
                strengthTrackingContent
            } else if let structured =
                        workoutManager.structuredRunningWorkout,
                      let step =
                        workoutManager.currentStructuredRunningStep {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(structured.title)
                            .font(
                                .system(
                                    size: 10,
                                    weight: .semibold
                                )
                            )
                            .foregroundStyle(WatchTheme.muted)
                            .lineLimit(1)

                        Spacer()

                        Text(
                            "\(workoutManager.structuredStepIndex + 1)/\(structured.steps.count)"
                        )
                        .font(
                            .system(
                                size: 9,
                                weight: .bold
                            )
                        )
                        .foregroundStyle(WatchTheme.green)
                    }

                    Text(step.title)
                        .font(
                            .system(
                                size: 14,
                                weight: .bold
                            )
                        )
                        .lineLimit(2)

                    if let target =
                            structuredStepTargetText(step) {
                        Text(target)
                            .font(.system(size: 10))
                            .foregroundStyle(WatchTheme.muted)
                    }
                }
                .padding(10)
                .watchSurface()
            }

            HStack(spacing: 0) {
                metric(
                    icon: "heart.fill",
                    value: workoutManager.hasFreshHeartRate
                        ? "\(Int(workoutManager.heartRate.rounded()))"
                        : "—",
                    label: "BPM"
                )

                Divider()

                metric(
                    icon: "flame.fill",
                    value: "\(Int(workoutManager.activeCalories.rounded()))",
                    label: "KCAL"
                )

                if workoutManager.kind.supportsDistanceMetric {
                    Divider()

                    metric(
                        icon: "location.fill",
                        value: String(
                            format: "%.2f",
                            workoutManager.distanceMeters / 1000
                        ),
                        label: "KM"
                    )
                }
            }
            .padding(.vertical, 9)
            .watchSurface()

            workoutMap

            if let errorMessage = workoutManager.errorMessage {
                Text(errorMessage)
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }


        }
    }

    @ViewBuilder
    private var strengthOneScreenPage:
        some View {
        if let snapshot =
                workoutManager
                    .strengthSession {
            if !snapshot.hasExercisePrescription {
                WatchFreeStrengthPage()
            } else if snapshot.isResting,
               let restEndsAt =
                    snapshot.restEndsAt {
                VStack(spacing: 6) {
                    compactStrengthTopBar(
                        snapshot
                    )

                    WatchStrengthRestView(
                        restEndsAt: restEndsAt,
                        onAdd: {
                            workoutManager.addStrengthRest(seconds: 30)
                        },
                        onSkip: {
                            workoutManager.startNextStrengthSetAfterRest()
                        },
                        onNextExercise: snapshot.currentExerciseComplete && snapshot.hasNextExercise
                            ? { workoutManager.moveToNextStrengthExercise() }
                            : nil,
                        allowsControls: true,
                        allowsExtendRest: snapshot.inputMode != .iPhone,
                        nextSetNumber: snapshot.setIndex + 1,
                        totalSetCount: snapshot.setCount
                    )
                }
                .padding(
                    .horizontal,
                    7
                )
                .padding(
                    .vertical,
                    4
                )
            } else if snapshot
                .currentExerciseComplete {
                VStack(spacing: 7) {
                    compactStrengthTopBar(
                        snapshot
                    )

                    Image(
                        systemName:
                            snapshot
                                .allExercisesComplete
                                ? "checkmark.circle.fill"
                                : "checkmark.seal.fill"
                    )
                    .font(
                        .system(size: 30)
                    )
                    .foregroundStyle(
                        WatchTheme.green
                    )

                    Text(
                        snapshot
                            .allExercisesComplete
                            ? ATHLTHLocalization
                                .choose(
                                    english:
                                        "Workout exercises complete",
                                    norwegian:
                                        "Alle øvelser er fullført"
                                )
                            : ATHLTHLocalization
                                .choose(
                                    english:
                                        "Exercise complete",
                                    norwegian:
                                        "Øvelse fullført"
                                )
                    )
                    .font(
                        .system(
                            size: 12,
                            weight: .bold
                        )
                    )
                    .multilineTextAlignment(
                        .center
                    )

                    if snapshot.hasNextExercise {
                        Button {
                            workoutManager
                                .moveToNextStrengthExercise()
                        } label: {
                            Label(
                                ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Next Exercise",
                                        norwegian:
                                            "Neste øvelse"
                                    ),
                                systemImage:
                                    "arrow.right"
                            )
                            .font(
                                .system(
                                    size: 12,
                                    weight: .bold
                                )
                            )
                            .frame(
                                maxWidth:
                                    .infinity,
                                minHeight: 36
                            )
                        }
                        .buttonStyle(
                            .borderedProminent
                        )
                        .tint(
                            WatchTheme.liveAction
                        )
                        .disabled(
                            workoutManager
                                .strengthActionPending
                        )
                    }
                }
                .padding(
                    .horizontal,
                    8
                )
                .padding(
                    .vertical,
                    4
                )
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .top
                )
            } else if snapshot.inputMode == .iPhone {
                WatchStrengthReadOnlySetPage()
            } else if snapshot.exerciseName != nil {
                VStack(spacing: 6) {
                    compactStrengthTopBar(
                        snapshot
                    )

                    if let setNumber =
                            snapshot.setNumber,
                       snapshot.setCount > 0 {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Set \(setNumber) of \(snapshot.setCount) · \(snapshot.completedSets)/\(snapshot.totalSets) total",
                                norwegian:
                                    "Sett \(setNumber) av \(snapshot.setCount) · \(snapshot.completedSets)/\(snapshot.totalSets) totalt"
                            )
                        )
                        .font(
                            .system(
                                size: 8,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(
                            WatchTheme.muted
                        )
                        .frame(
                            maxWidth:
                                .infinity,
                            alignment:
                                .leading
                        )
                    }

                    HStack(spacing: 5) {
                        Text(
                            snapshot.isWarmUp == true
                                ? ATHLTHLocalization.choose(
                                    english: "WARM-UP",
                                    norwegian: "OPPVARMING"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "WORK SET",
                                    norwegian: "ARBEIDSSETT"
                                )
                        )
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(WatchTheme.accentDeep)

                        Spacer(minLength: 0)

                        if workoutManager.heartRate > 0 {
                            Label(
                                "\(Int(workoutManager.heartRate.rounded()))",
                                systemImage: "heart.fill"
                            )
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(WatchTheme.liveHeart)
                        }
                    }

                    HStack(spacing: 6) {
                        if let targetMeters = snapshot.embeddedRunningTargetDistanceMeters {

                            VStack(alignment: .leading, spacing: 3) {
                                Text(ATHLTHLocalization.choose(
                                    english: "GPS DISTANCE", norwegian: "GPS-DISTANSE"
                                ))
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(WatchTheme.muted)
                                Text(String(format: "%.2f km", targetMeters / 1_000))
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                if let progress = workoutManager.hybridDistanceProgressMeters {
                                    Text(String(format: "%.0f / %.0f m",
                                        min(progress, targetMeters), targetMeters))
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(WatchTheme.muted)
                                }
                            }
                        } else if snapshot
                            .targetKindRaw ==
                            "time" {
                            WatchStrengthPrimaryCrownMetric(
                                title:
                                    ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Time target",
                                            norwegian:
                                                "Tidsmål"
                                        ),
                                valueText:
                                    durationText(
                                        TimeInterval(
                                            snapshot
                                                .draftDurationSeconds ??
                                            60
                                        )
                                    ),
                                value:
                                    strengthDurationBinding,
                                range:
                                    15...7_200,
                                step: 15,
                                icon: "timer",
                                tint:
                                    WatchTheme.liveStrengthReps,
                                compact: true
                            )
                        } else {
                            WatchStrengthPrimaryCrownMetric(
                                title: "Reps",
                                valueText:
                                    "\(snapshot.draftReps)",
                                value:
                                    strengthRepsBinding,
                                range: 0...100,
                                step: 1,
                                icon: "repeat",
                                tint:
                                    WatchTheme.liveStrengthReps,
                                compact: true
                            )
                        }

                        if snapshot
                            .loadKindRaw ==
                            "resistanceLevel" {
                            WatchStrengthPrimaryCrownMetric(
                                title:
                                    ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Resistance",
                                            norwegian:
                                                "Motstand"
                                        ),
                                valueText:
                                    ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Level \(snapshot.draftResistanceLevel ?? 5)",
                                            norwegian:
                                                "Steg \(snapshot.draftResistanceLevel ?? 5)"
                                        ),
                                value:
                                    strengthResistanceBinding,
                                range: 1...10,
                                step: 1,
                                icon:
                                    "dial.medium",
                                tint:
                                    WatchTheme.liveStrengthLoad,
                                compact: true
                            )
                        } else {
                            WatchStrengthPrimaryCrownMetric(
                                title:
                                    ATHLTHLocalization
                                        .choose(
                                            english:
                                                snapshot.barWeightKilograms == nil
                                                    ? "Weight" : "Plates",
                                            norwegian:
                                                snapshot.barWeightKilograms == nil
                                                    ? "Vekt" : "Skiver"
                                        ),
                                valueText:
                                    String(
                                        format:
                                            "%.1f kg",
                                        strengthWeightBinding.wrappedValue
                                    ),
                                value:
                                    strengthWeightBinding,
                                range: 0...500,
                                step: 0.5,
                                icon:
                                    "scalemass.fill",
                                tint:
                                    WatchTheme.liveStrengthLoad,
                                compact: true
                            )
                        }
                    }

                    if snapshot.barWeightKilograms == nil,
                       snapshot.loadKindRaw != "resistanceLevel",
                       let basisLabel = ATHLTHWatchStrengthLoadBasisLabel.localized(
                           raw: snapshot.currentCoachLoadBasisRaw
                       ) {
                        Text(basisLabel)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(WatchTheme.muted)
                            .accessibilityIdentifier("watch-strength-load-basis")
                    }

                    if let bar = snapshot.barWeightKilograms {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Bar \(bar.formatted()) kg · Total \(snapshot.draftWeightKilograms.formatted()) kg",
                                norwegian: "Stang \(bar.formatted()) kg · Totalt \(snapshot.draftWeightKilograms.formatted()) kg"
                            )
                        )
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(WatchTheme.muted)
                        .monospacedDigit()
                    }

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Tap a value · turn Digital Crown",
                            norwegian:
                                "Trykk verdi · drei på kronen"
                        )
                    )
                    .font(
                        .system(size: 8, weight: .semibold)
                    )
                    .foregroundStyle(
                        WatchTheme.textSecondary
                    )
                    .lineLimit(1)

                    if (snapshot.targetKindRaw != "time" ||
                        snapshot.isOpenEndedTimedSet == true) &&
                        snapshot.setEffortStartedAt == nil &&
                        !snapshot.isResting &&
                        !snapshot.currentExerciseComplete {
                        Button {
                            workoutManager.startStrengthSet()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Start set",
                                    norwegian: "Start sett"
                                ),
                                systemImage: "play.fill"
                            )
                            .font(.system(size: 10, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 35)
                        }
                        .buttonStyle(.bordered)
                        .tint(WatchTheme.liveStrengthReps)
                        .handGestureShortcut(.primaryAction, isEnabled: !workoutManager.strengthActionPending)
                        .disabled(workoutManager.strengthActionPending)
                    } else if let started = snapshot.setEffortStartedAt,
                              !snapshot.isResting {
                        Text(started, style: .timer)
                            .font(.system(size: 14, weight: .semibold,
                                          design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(WatchTheme.liveStrengthReps)
                        if snapshot.targetKindRaw == "reps", snapshot.inputMode != .iPhone,
                           snapshot.isEmbeddedRunningInterval != true, !snapshot.currentExerciseComplete {
                            WatchRepCounterButton(snapshot: snapshot).environmentObject(workoutManager)
                        }
                    }

                    Button {
                        workoutManager
                            .completeStrengthSet()
                    } label: {
                        Label(
                            workoutManager
                                .strengthActionPending
                                ? ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Syncing…",
                                        norwegian:
                                            "Synkroniserer…"
                                    )
                                : (
                                    snapshot.isEmbeddedRunningInterval == true
                                        ? ATHLTHLocalization.choose(
                                            english: "Finish running phase",
                                            norwegian: "Avslutt løpedel"
                                          )
                                        : snapshot.setCount > 0 &&
                                    snapshot.setIndex + 1 >=
                                        snapshot.setCount
                                        ? ATHLTHLocalization
                                            .choose(
                                                english:
                                                    "Complete Exercise",
                                                norwegian:
                                                    "Fullfør øvelse"
                                            )
                                        : ATHLTHLocalization
                                            .choose(
                                                english:
                                                    "Complete Set",
                                                norwegian:
                                                    "Fullfør sett"
                                            )
                                ),
                            systemImage:
                                workoutManager
                                    .strengthActionPending
                                    ? "arrow.triangle.2.circlepath"
                                    : "checkmark.circle.fill"
                        )
                        .font(
                            .system(
                                size: 11,
                                weight: .bold
                            )
                        )
                        .frame(
                            maxWidth:
                                .infinity,
                            minHeight: 34
                        )
                    }
                    .buttonStyle(
                        .borderedProminent
                    )
                    .tint(
                        WatchTheme.liveAction
                    )
                    .handGestureShortcut(.primaryAction, isEnabled:
                        snapshot.setEffortStartedAt != nil &&
                        !snapshot.isResting && !snapshot.currentExerciseComplete &&
                        !workoutManager.strengthActionPending)
                    .disabled(
                        workoutManager
                            .strengthActionPending
                    )
                }
                .padding(
                    .horizontal,
                    7
                )
                .padding(
                    .vertical,
                    3
                )
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: .top
                )
            } else {
                VStack(spacing: 8) {
                    Image(
                        systemName: "iphone"
                    )
                    .font(.title3)
                    .foregroundStyle(
                        WatchTheme.green
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Add an exercise on iPhone",
                            norwegian:
                                "Legg til en øvelse på iPhone"
                        )
                    )
                    .font(
                        .system(
                            size: 11,
                            weight: .bold
                        )
                    )
                    .multilineTextAlignment(
                        .center
                    )
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
            }
        } else {
            VStack(spacing: 8) {
                ProgressView()
                    .tint(
                        WatchTheme.liveAction
                    )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Preparing strength workout…",
                        norwegian:
                            "Klargjør styrkeøkt…"
                    )
                )
                .font(
                    .system(
                        size: 10,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    WatchTheme.muted
                )
            }
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity
            )
        }
    }

    private func compactStrengthTopBar(
        _ snapshot:
            WatchStrengthSessionSnapshot
    ) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
            WatchExerciseArtworkButton(snapshot: snapshot)
            Text(
                snapshot.exerciseName ??
                ATHLTHLocalization.choose(
                    english: "Strength",
                    norwegian: "Styrke"
                )
            )
            .font(
                .system(
                    size: 14,
                    weight: .bold,
                    design: .rounded
                )
            )
            .lineLimit(1)
            .minimumScaleFactor(0.68)

            Spacer(minLength: 3)

            if snapshot.exerciseCount > 0 {
                Text(
                    "\(snapshot.exerciseIndex + 1)/\(snapshot.exerciseCount)"
                )
                .font(
                    .system(
                        size: 8,
                        weight: .bold
                    )
                )
                .foregroundStyle(
                    WatchTheme.green
                )
            }

            Text(
                durationText(
                    workoutManager
                        .elapsedTime
                )
            )
            .font(
                .system(
                    size: 9,
                    weight: .semibold,
                    design: .rounded
                )
            )
            .monospacedDigit()
            .foregroundStyle(
                WatchTheme.muted
            )

            Button {
                showingStrengthSetOptions =
                    true
            } label: {
                Image(
                    systemName:
                        "ellipsis.circle"
                )
                .font(
                    .system(
                        size: 15,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    WatchTheme.accentDeep
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                ATHLTHLocalization.choose(
                    english:
                        "Set options",
                    norwegian:
                        "Settvalg"
                )
            )
            }
            WatchStrengthModeStrip(snapshot: snapshot)
        }
        .padding(
            .horizontal,
            8
        )
        .padding(
            .vertical,
            6
        )
        .watchSurface(radius: 16)
    }

    @ViewBuilder
    private var strengthSetOptionsSheet:
        some View {
        if let snapshot =
                workoutManager
                    .strengthSession {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 8) {
                        WatchStrengthCrownControl(
                            title:
                                ATHLTHLocalization
                                    .choose(
                                        english:
                                            "Rest after set",
                                        norwegian:
                                            "Pause etter sett"
                                    ),
                            valueText:
                                strengthRestText(
                                    snapshot
                                        .draftRestSeconds
                                ),
                            value:
                                strengthRestBinding,
                            range:
                                0...600,
                            step: 15,
                            icon: "timer",
                            tint:
                                WatchTheme
                                    .accentDeep
                        )

                        if snapshot
                            .effortMetricRaw ==
                            "rpe" {
                            WatchStrengthCrownControl(
                                title: "RPE",
                                valueText:
                                    String(
                                        format:
                                            "%.1f",
                                        snapshot
                                            .draftRPE ??
                                        8
                                    ),
                                value:
                                    strengthRPEBinding,
                                range: 1...10,
                                step: 0.5,
                                icon:
                                    "gauge.with.dots.needle.50percent",
                                tint:
                                    WatchTheme.accent
                            )
                        } else if snapshot
                            .effortMetricRaw ==
                            "rir" {
                            WatchStrengthCrownControl(
                                title: "RIR",
                                valueText:
                                    String(
                                        format:
                                            "%.1f",
                                        snapshot
                                            .draftRIR ??
                                        2
                                    ),
                                value:
                                    strengthRIRBinding,
                                range: 0...10,
                                step: 0.5,
                                icon:
                                    "repeat.circle",
                                tint:
                                    WatchTheme.accent
                            )
                        }

                        Button {
                            workoutManager
                                .updateStrengthDraft(
                                    isWarmUp:
                                        !(snapshot
                                            .isWarmUp ??
                                          false)
                                )
                        } label: {
                            Label(
                                snapshot
                                    .isWarmUp ==
                                    true
                                    ? ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Warm-up set",
                                            norwegian:
                                                "Oppvarmingssett"
                                        )
                                    : ATHLTHLocalization
                                        .choose(
                                            english:
                                                "Working set",
                                            norwegian:
                                                "Arbeidssett"
                                        ),
                                systemImage:
                                    snapshot
                                        .isWarmUp ==
                                        true
                                        ? "flame.fill"
                                        : "dumbbell.fill"
                            )
                            .font(
                                .system(
                                    size: 10,
                                    weight: .semibold
                                )
                            )
                            .frame(
                                maxWidth:
                                    .infinity
                            )
                        }
                        .buttonStyle(
                            .bordered
                        )

                        if !snapshot.isResting &&
                            !snapshot.currentExerciseComplete &&
                            snapshot.setCount > 0 {
                            Button(role: .destructive) {
                                showingStrengthSkipConfirmation = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Skip this set",
                                        norwegian: "Hopp over sett"
                                    ),
                                    systemImage: "forward.end"
                                )
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                            }
                            .buttonStyle(.bordered)
                            .disabled(workoutManager.strengthActionPending)
                        }
                    }
                    .padding(8)
                }
                .background(
                    WatchTheme.canvas
                        .ignoresSafeArea()
                )
                .navigationTitle(
                    ATHLTHLocalization.choose(
                        english:
                            "Set Options",
                        norwegian:
                            "Settvalg"
                    )
                )
                .navigationBarTitleDisplayMode(
                    .inline
                )
            }
        }
    }

    private var strengthWorkoutHeader: some View {
        HStack(spacing: 7) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Strength",
                    norwegian: "Styrke"
                ),
                systemImage: "dumbbell.fill"
            )
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(WatchTheme.green)

            Spacer()

            Circle()
                .fill(
                    workoutManager.state == .paused
                        ? Color.orange
                        : WatchTheme.green
                )
                .frame(width: 5, height: 5)

            Text(
                workoutManager.state == .paused
                    ? ATHLTHLocalization.choose(
                        english: "Paused",
                        norwegian: "Pause"
                    )
                    : "Live"
            )
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(WatchTheme.muted)

            Text(durationText(workoutManager.elapsedTime))
                .font(
                    .system(
                        size: 11,
                        weight: .semibold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .watchSurface(radius: 18)
    }

    private var nonRunningControlsPage: some View {
        ScrollView {
            VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(
                    systemName:
                        "slider.horizontal.3"
                )
                .foregroundStyle(
                    WatchTheme.accent
                )

                Text("CONTROLS")
                    .font(
                        .system(
                            size: 9,
                            weight: .bold
                        )
                    )
                    .tracking(1)

                Spacer()
            }
            WatchPetSelectionButton()

            Button {
                if workoutManager.state == .paused {
                    workoutManager.resume()
                } else {
                    // The entire HealthKit workout is different from
                    // interval recovery and strength-set rest timers.
                    showingStrengthWholeWorkoutPauseConfirmation = true
                }
            } label: {
                Label(
                    workoutManager.state == .paused
                        ? "Resume"
                        : "Pause",
                    systemImage:
                        workoutManager.state == .paused
                            ? "play.fill"
                            : "pause.fill"
                )
                .font(
                    .system(
                        size: 13,
                        weight: .bold
                    )
                )
                .foregroundStyle(.white)
                .frame(
                    maxWidth: .infinity,
                    minHeight: 48
                )
                .background(
                    WatchTheme.accent,
                    in: RoundedRectangle(
                        cornerRadius: 17,
                        style: .continuous
                    )
                )
            }
            .buttonStyle(.plain)
            .disabled(
                workoutManager.state ==
                    .ending
            )
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Pauses the entire Apple Health workout, not rest between sets",
                norwegian: "Pauser hele Apple Health-økten, ikke hvile mellom sett"
            ))

            if workoutManager.audioCoachConfigured,
               workoutManager.audioCoachConfiguration.enabled {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .foregroundStyle(WatchTheme.accent)
                        Text("Audio Coach")
                            .font(.system(size: 11, weight: .semibold))
                        Spacer()
                        Text(workoutManager.coachSpeechPaused
                            ? ATHLTHLocalization.choose(
                                english: "VOICE PAUSED",
                                norwegian: "TALE PAUSET"
                            )
                            : ATHLTHLocalization.choose(
                                english: "VOICE ON",
                                norwegian: "TALE PÅ"
                            )
                        )
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(WatchTheme.muted)
                    }

                    HStack(spacing: 6) {
                        Button {
                            workoutManager.setCoachSpeechPaused(
                                !workoutManager.coachSpeechPaused
                            )
                        } label: {
                            Label(
                                workoutManager.coachSpeechPaused
                                    ? ATHLTHLocalization.choose(
                                        english: "Resume voice",
                                        norwegian: "Tale på"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Pause voice",
                                        norwegian: "Pause tale"
                                    ),
                                systemImage: workoutManager.coachSpeechPaused
                                    ? "play.fill"
                                    : "speaker.slash.fill"
                            )
                        }
                        .buttonStyle(.bordered)

                        Button {
                            workoutManager.announceCoachStatusNow()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Status now",
                                    norwegian: "Status nå"
                                ),
                                systemImage: "waveform"
                            )
                        }
                        .buttonStyle(.bordered)
                        .disabled(workoutManager.coachSpeechPaused)
                    }
                    .font(.system(size: 10, weight: .semibold))

                    if let message = workoutManager.lastCoachMessage {
                        Text(message)
                            .font(.system(size: 10))
                            .foregroundStyle(WatchTheme.muted)
                            .lineLimit(2)
                    }

                    TimelineView(.periodic(from: .now, by: 5)) { _ in
                        Button {
                            workoutManager.replayLastCoachMessage()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Listen again",
                                    norwegian: "Hør igjen"
                                ),
                                systemImage: "arrow.counterclockwise"
                            )
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!workoutManager.canReplayLastCoachMessage)
                    }

                    Text(ATHLTHLocalization.choose(
                        english: "Audio only · training and rest timers continue",
                        norwegian: "Kun tale · trening og hviletid fortsetter"
                    ))
                    .font(.system(size: 9))
                    .foregroundStyle(WatchTheme.muted)
                }
                .padding(9)
                .watchSurface(radius: 16)
            }

            if workoutManager.isActive {
                WatchCoachReflectionView(snapshot: { workoutManager.coachReflectionSnapshot() })
                Button {
                    workoutManager.requestAIConversationOnIPhone()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "AI Coach on iPhone",
                            norwegian: "AI Coach på iPhone"
                        ),
                        systemImage: "mic.circle"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.bordered)
            }

            if workoutManager.audioCoachConfigured {
                NavigationLink {
                    WatchAudioCoachLiveSettingsView(
                        workoutManager: workoutManager
                    )
                } label: {
                    HStack {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Audio Coach settings",
                                norwegian: "Audio Coach-innstillinger"
                            ),
                            systemImage: "slider.horizontal.3"
                        )
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(10)
                    .watchSurface(radius: 14)
                }
                .buttonStyle(.plain)
            }

            Button {
                workoutManager.end()
            } label: {
                Label(
                    "End Workout",
                    systemImage: "stop.fill"
                )
                .font(
                    .system(
                        size: 12,
                        weight: .bold
                    )
                )
                .foregroundStyle(.white)
                .frame(
                    maxWidth: .infinity,
                    minHeight: 44
                )
                .background(
                    WatchTheme.danger,
                    in: RoundedRectangle(
                        cornerRadius: 17,
                        style: .continuous
                    )
                )
            }
            .buttonStyle(.plain)
            .disabled(
                workoutManager.state ==
                    .ending
            )

            Text(
                "Swipe up for workout · Spotify · controls"
            )
            .font(.system(size: 8))
            .foregroundStyle(
                WatchTheme.muted
            )
            .multilineTextAlignment(
                .center
            )
        }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var strengthTrackingContent: some View {
        if let snapshot = workoutManager.strengthSession {
            if snapshot.inputMode == .iPhone {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(
                            snapshot.exerciseName ??
                            ATHLTHLocalization.choose(
                                english: "Strength",
                                norwegian: "Styrke"
                            )
                        )
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .lineLimit(2)

                        Spacer()

                        if snapshot.exerciseCount > 0 {
                            Text(
                                "\(snapshot.exerciseIndex + 1)/\(snapshot.exerciseCount)"
                            )
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(WatchTheme.green)
                        }
                    }

                    if snapshot.exerciseName != nil {
                        HStack(spacing: 8) {
                            WatchStrengthStaticPrimaryMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Reps",
                                    norwegian: "Reps"
                                ),
                                valueText: "\(snapshot.draftReps)",
                                icon: "repeat",
                                tint: WatchTheme.accent
                            )

                            WatchStrengthStaticPrimaryMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Weight",
                                    norwegian: "Vekt"
                                ),
                                valueText: String(
                                    format: "%.1f kg",
                                    snapshot.draftWeightKilograms
                                ),
                                icon: "scalemass.fill",
                                tint: WatchTheme.slate
                            )
                        }
                    }

                    Text(
                        snapshot.isResting
                            ? ATHLTHLocalization.choose(
                                english: "Rest timer stays synchronized with iPhone.",
                                norwegian: "Pausetid synkroniseres med iPhone."
                            )
                            : ATHLTHLocalization.choose(
                                english: "Logging is controlled on iPhone.",
                                norwegian: "Registreringen styres på iPhone."
                            )
                    )
                    .font(.system(size: 8))
                    .foregroundStyle(WatchTheme.muted)
                }
                .padding(10)
                .watchSurface(radius: 18)

                if snapshot.isResting,
                   let restEndsAt = snapshot.restEndsAt {
                    WatchStrengthRestView(
                        restEndsAt: restEndsAt,
                        onAdd: {
                            workoutManager.addStrengthRest(seconds: 30)
                        },
                        onSkip: {
                            workoutManager.startNextStrengthSetAfterRest()
                        },
                        onNextExercise: snapshot.currentExerciseComplete && snapshot.hasNextExercise
                            ? { workoutManager.moveToNextStrengthExercise() }
                            : nil
                    )
                }
            } else if snapshot.isResting,
                      let restEndsAt = snapshot.restEndsAt {
                VStack(alignment: .leading, spacing: 5) {
                    Text(
                        snapshot.exerciseName ??
                        ATHLTHLocalization.choose(
                            english: "Strength",
                            norwegian: "Styrke"
                        )
                    )
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .lineLimit(1)

                    if snapshot.currentExerciseComplete,
                       snapshot.hasNextExercise,
                       let nextName = strengthNextExerciseName(snapshot) {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Next: \(nextName)",
                                norwegian: "Neste: \(nextName)"
                            )
                        )
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(WatchTheme.muted)
                        .lineLimit(1)
                    } else if let setNumber = snapshot.setNumber,
                              snapshot.setCount > 0 {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Next set: \(setNumber)/\(snapshot.setCount)",
                                norwegian: "Neste sett: \(setNumber)/\(snapshot.setCount)"
                            )
                        )
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(WatchTheme.muted)
                    }
                }
                .padding(.horizontal, 2)

                WatchStrengthRestView(
                    restEndsAt: restEndsAt,
                    onAdd: {
                        workoutManager.addStrengthRest(seconds: 30)
                    },
                    onSkip: {
                        workoutManager.startNextStrengthSetAfterRest()
                    },
                    onNextExercise: snapshot.currentExerciseComplete && snapshot.hasNextExercise
                        ? { workoutManager.moveToNextStrengthExercise() }
                        : nil
                )
            } else if snapshot.currentExerciseComplete {
                VStack(spacing: 8) {
                    Image(
                        systemName:
                            snapshot.allExercisesComplete
                                ? "checkmark.circle.fill"
                                : "checkmark.seal.fill"
                    )
                    .font(.system(size: 24))
                    .foregroundStyle(WatchTheme.green)

                    Text(
                        snapshot.allExercisesComplete
                            ? ATHLTHLocalization.choose(
                                english: "Workout exercises complete",
                                norwegian: "Alle øvelser er fullført"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Exercise complete",
                                norwegian: "Øvelse fullført"
                            )
                    )
                    .font(.system(size: 12, weight: .bold))
                    .multilineTextAlignment(.center)

                    if snapshot.hasNextExercise {
                        Button {
                            workoutManager.moveToNextStrengthExercise()
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Next Exercise",
                                    norwegian: "Neste øvelse"
                                ),
                                systemImage: "arrow.right"
                            )
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WatchTheme.green)
                        .disabled(workoutManager.strengthActionPending)
                    } else {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "End the workout when you are finished.",
                                norwegian: "Avslutt økten når du er ferdig."
                            )
                        )
                        .font(.system(size: 8))
                        .foregroundStyle(WatchTheme.muted)
                        .multilineTextAlignment(.center)
                    }
                }
                .padding(10)
                .watchSurface()
            } else if snapshot.exerciseName != nil {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 5) {
                        WatchExerciseArtworkButton(snapshot: snapshot)
                        Text(snapshot.exerciseName ?? "")
                            .font(
                                .system(
                                    size: 18,
                                    weight: .bold,
                                    design: .rounded
                                )
                            )
                            .lineLimit(2)
                            .minimumScaleFactor(0.76)

                        Spacer(minLength: 4)

                        if snapshot.exerciseCount > 0 {
                            Text(
                                "\(snapshot.exerciseIndex + 1)/\(snapshot.exerciseCount)"
                            )
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(WatchTheme.green)
                        }
                    }

                    if let setNumber = snapshot.setNumber,
                       snapshot.setCount > 0 {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Set \(setNumber) of \(snapshot.setCount) · \(snapshot.completedSets)/\(snapshot.totalSets) total",
                                norwegian:
                                    "Sett \(setNumber) av \(snapshot.setCount) · \(snapshot.completedSets)/\(snapshot.totalSets) totalt"
                            )
                        )
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(WatchTheme.muted)
                    }

                    HStack(spacing: 7) {
                        if let targetMeters = snapshot.embeddedRunningTargetDistanceMeters {

                            VStack(alignment: .leading, spacing: 3) {
                                Text(ATHLTHLocalization.choose(
                                    english: "GPS DISTANCE", norwegian: "GPS-DISTANSE"
                                ))
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(WatchTheme.muted)
                                Text(String(format: "%.2f km", targetMeters / 1_000))
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                if let progress = workoutManager.hybridDistanceProgressMeters {
                                    Text(String(format: "%.0f / %.0f m",
                                        min(progress, targetMeters), targetMeters))
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(WatchTheme.muted)
                                }
                            }
                        } else if snapshot.targetKindRaw == "time" {
                            WatchStrengthPrimaryCrownMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Duration",
                                    norwegian: "Varighet"
                                ),
                                valueText: durationText(
                                    TimeInterval(
                                        snapshot.draftDurationSeconds ?? 60
                                    )
                                ),
                                value: strengthDurationBinding,
                                range: 15...7_200,
                                step: 15,
                                icon: "timer",
                                tint: WatchTheme.accent
                            )
                        } else {
                            WatchStrengthPrimaryCrownMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Reps",
                                    norwegian: "Reps"
                                ),
                                valueText: "\(snapshot.draftReps)",
                                value: strengthRepsBinding,
                                range: 0...100,
                                step: 1,
                                icon: "repeat",
                                tint: WatchTheme.accent
                            )
                        }

                        if snapshot.loadKindRaw == "resistanceLevel" {
                            WatchStrengthPrimaryCrownMetric(
                                title: ATHLTHLocalization.choose(
                                    english: "Resistance",
                                    norwegian: "Motstand"
                                ),
                                valueText: ATHLTHLocalization.choose(
                                    english:
                                        "Level \(snapshot.draftResistanceLevel ?? 5)",
                                    norwegian:
                                        "Steg \(snapshot.draftResistanceLevel ?? 5)"
                                ),
                                value: strengthResistanceBinding,
                                range: 1...10,
                                step: 1,
                                icon: "dial.medium",
                                tint: WatchTheme.slate
                            )
                        } else {
                            WatchStrengthPrimaryCrownMetric(
                                title: ATHLTHLocalization.choose(
                                    english: snapshot.barWeightKilograms == nil
                                        ? "Weight" : "Plates",
                                    norwegian: snapshot.barWeightKilograms == nil
                                        ? "Vekt" : "Skiver"
                                ),
                                valueText: String(
                                    format: "%.1f kg",
                                    strengthWeightBinding.wrappedValue
                                ),
                                value: strengthWeightBinding,
                                range: 0...500,
                                step: 0.5,
                                icon: "scalemass.fill",
                                tint: WatchTheme.slate
                            )
                        }
                    }

                    if snapshot.barWeightKilograms == nil,
                       snapshot.loadKindRaw != "resistanceLevel",
                       let basisLabel = ATHLTHWatchStrengthLoadBasisLabel.localized(
                           raw: snapshot.currentCoachLoadBasisRaw
                       ) {
                        Text(basisLabel)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(WatchTheme.muted)
                            .accessibilityIdentifier("watch-strength-load-basis")
                    }

                    if let bar = snapshot.barWeightKilograms {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Bar \(bar.formatted()) kg · Total \(snapshot.draftWeightKilograms.formatted()) kg",
                                norwegian: "Stang \(bar.formatted()) kg · Totalt \(snapshot.draftWeightKilograms.formatted()) kg"
                            )
                        )
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(WatchTheme.muted)
                        .monospacedDigit()
                    }

                    Text(
                        ATHLTHLocalization.choose(
                            english: "Tap reps or load, then turn the Digital Crown.",
                            norwegian: "Trykk på verdien og drei på kronen."
                        )
                    )
                    .font(.system(size: 9))
                    .foregroundStyle(WatchTheme.textSecondary)
                    .lineLimit(2)
                }
                .padding(10)
                .watchSurface(radius: 18)

                if (snapshot.targetKindRaw != "time" ||
                        snapshot.isOpenEndedTimedSet == true) &&
                    snapshot.setEffortStartedAt == nil &&
                    !snapshot.isResting &&
                    !snapshot.currentExerciseComplete {
                    Button {
                        workoutManager.startStrengthSet()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Start set",
                                norwegian: "Start sett"
                            ),
                            systemImage: "play.fill"
                        )
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.bordered)
                    .handGestureShortcut(.primaryAction, isEnabled: !workoutManager.strengthActionPending)
                    .disabled(workoutManager.strengthActionPending)
                } else if let started = snapshot.setEffortStartedAt,
                          !snapshot.isResting {
                    Text(started, style: .timer)
                        .font(.system(size: 16, weight: .semibold,
                                      design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(WatchTheme.accent)
                    if snapshot.targetKindRaw == "reps", snapshot.inputMode != .iPhone,
                       snapshot.isEmbeddedRunningInterval != true, !snapshot.currentExerciseComplete {
                        WatchRepCounterButton(snapshot: snapshot).environmentObject(workoutManager)
                    }
                }

                Button {
                    workoutManager.completeStrengthSet()
                } label: {
                    Label(
                        workoutManager.strengthActionPending
                            ? ATHLTHLocalization.choose(
                                english: "Syncing…",
                                norwegian: "Synkroniserer…"
                            )
                            : (
                                snapshot.isEmbeddedRunningInterval == true
                                    ? ATHLTHLocalization.choose(
                                        english: "Finish running phase",
                                        norwegian: "Avslutt løpedel"
                                      )
                                    : snapshot.setCount > 0 &&
                                snapshot.setIndex + 1 >= snapshot.setCount
                                    ? ATHLTHLocalization.choose(
                                        english: "Complete Exercise",
                                        norwegian: "Fullfør øvelse"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Complete Set",
                                        norwegian: "Fullfør sett"
                                    )
                            ),
                        systemImage:
                            workoutManager.strengthActionPending
                                ? "arrow.triangle.2.circlepath"
                                : "checkmark.circle.fill"
                    )
                    .font(.system(size: 13, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchTheme.green)
                .handGestureShortcut(.primaryAction, isEnabled:
                    snapshot.setEffortStartedAt != nil &&
                    !snapshot.isResting && !snapshot.currentExerciseComplete &&
                    !workoutManager.strengthActionPending)
                .disabled(workoutManager.strengthActionPending)

                WatchStrengthCrownControl(
                    title: ATHLTHLocalization.choose(
                        english: "Rest after set",
                        norwegian: "Pause etter sett"
                    ),
                    valueText: strengthRestText(
                        snapshot.draftRestSeconds
                    ),
                    value: strengthRestBinding,
                    range: 0...600,
                    step: 15,
                    icon: "timer",
                    tint: WatchTheme.accentDeep
                )

                if snapshot.effortMetricRaw == "rpe" {
                    WatchStrengthCrownControl(
                        title: "RPE",
                        valueText: String(
                            format: "%.1f",
                            snapshot.draftRPE ?? 8
                        ),
                        value: strengthRPEBinding,
                        range: 1...10,
                        step: 0.5,
                        icon: "gauge.with.dots.needle.50percent",
                        tint: WatchTheme.accent
                    )
                } else if snapshot.effortMetricRaw == "rir" {
                    WatchStrengthCrownControl(
                        title: "RIR",
                        valueText: String(
                            format: "%.1f",
                            snapshot.draftRIR ?? 2
                        ),
                        value: strengthRIRBinding,
                        range: 0...10,
                        step: 0.5,
                        icon: "repeat.circle",
                        tint: WatchTheme.accent
                    )
                }

                Button {
                    workoutManager.updateStrengthDraft(
                        isWarmUp: !(snapshot.isWarmUp ?? false)
                    )
                } label: {
                    Label(
                        snapshot.isWarmUp == true
                            ? ATHLTHLocalization.choose(
                                english: "Warm-up set",
                                norwegian: "Oppvarmingssett"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Working set",
                                norwegian: "Arbeidssett"
                            ),
                        systemImage:
                            snapshot.isWarmUp == true
                                ? "flame.fill"
                                : "dumbbell.fill"
                    )
                    .font(.system(size: 10, weight: .semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else {
                VStack(spacing: 7) {
                    Image(systemName: "iphone")
                        .font(.title3)
                        .foregroundStyle(WatchTheme.green)

                    Text(
                        ATHLTHLocalization.choose(
                            english: "Add an exercise on iPhone",
                            norwegian: "Legg til en øvelse på iPhone"
                        )
                    )
                    .font(.system(size: 11, weight: .bold))
                    .multilineTextAlignment(.center)

                    Text(
                        ATHLTHLocalization.choose(
                            english: "The Watch will update automatically.",
                            norwegian: "Klokken oppdateres automatisk."
                        )
                    )
                    .font(.system(size: 8))
                    .foregroundStyle(WatchTheme.muted)
                    .multilineTextAlignment(.center)
                }
                .padding(10)
                .frame(maxWidth: .infinity)
                .watchSurface()
            }
        } else {
            VStack(spacing: 8) {
                ProgressView()
                    .tint(WatchTheme.green)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Preparing strength workout…",
                        norwegian: "Klargjør styrkeøkt…"
                    )
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WatchTheme.muted)
                .multilineTextAlignment(.center)

                Button(
                    ATHLTHLocalization.choose(
                        english: "Sync",
                        norwegian: "Synkroniser"
                    )
                ) {
                    workoutManager.requestStrengthSnapshot()
                }
                .buttonStyle(.bordered)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .watchSurface()
        }
    }

    private func strengthNextExerciseName(
        _ snapshot: WatchStrengthSessionSnapshot
    ) -> String? {
        snapshot.exerciseQueue?
            .first(
                where: {
                    $0.index > snapshot.exerciseIndex
                }
            )?
            .name
    }

    /// Crown edits plates where a bar is known; commands remain total kg.
    /// Without bar metadata, keep older Watch sessions on total input.
    private var strengthWeightBinding: Binding<Double> {
        Binding(
            get: {
                guard let snapshot = workoutManager.strengthSession else {
                    return 0
                }
                guard let bar = snapshot.barWeightKilograms else {
                    return snapshot.draftWeightKilograms
                }
                return max(0, snapshot.draftWeightKilograms - max(0, bar))
            },
            set: { plates in
                guard plates.isFinite else { return }
                let bar = workoutManager.strengthSession?.barWeightKilograms ?? 0
                workoutManager.updateStrengthDraft(
                    weightKilograms: max(0, plates) + max(0, bar)
                )
            }
        )
    }

    private var strengthResistanceBinding:
        Binding<Double> {
        Binding(
            get: {
                Double(
                    workoutManager
                        .strengthSession?
                        .draftResistanceLevel ??
                    5
                )
            },
            set: {
                workoutManager
                    .updateStrengthDraft(
                        resistanceLevel:
                            min(
                                max(
                                    Int(
                                        $0.rounded()
                                    ),
                                    1
                                ),
                                10
                            )
                    )
            }
        )
    }

    private var strengthDurationBinding:
        Binding<Double> {
        Binding(
            get: {
                Double(
                    workoutManager
                        .strengthSession?
                        .draftDurationSeconds ??
                    60
                )
            },
            set: {
                let rounded =
                    Int(
                        ($0 / 15)
                            .rounded()
                    ) * 15

                workoutManager
                    .updateStrengthDraft(
                        durationSeconds:
                            min(
                                max(
                                    rounded,
                                    15
                                ),
                                7_200
                            )
                    )
            }
        )
    }

    private var strengthRepsBinding: Binding<Double> {
        Binding(
            get: {
                Double(
                    workoutManager
                        .strengthSession?
                        .draftReps ?? 0
                )
            },
            set: {
                workoutManager.updateStrengthDraft(
                    reps: max(Int($0.rounded()), 0)
                )
            }
        )
    }

    private var strengthRestBinding: Binding<Double> {
        Binding(
            get: {
                Double(
                    workoutManager
                        .strengthSession?
                        .draftRestSeconds ?? 0
                )
            },
            set: {
                let rounded = Int(
                    ($0 / 15).rounded()
                ) * 15

                workoutManager.updateStrengthDraft(
                    restSeconds:
                        min(max(rounded, 0), 600)
                )
            }
        )
    }

    private var strengthRPEBinding: Binding<Double> {
        Binding(
            get: {
                workoutManager
                    .strengthSession?
                    .draftRPE ?? 8
            },
            set: {
                workoutManager.updateStrengthDraft(
                    rpe: $0
                )
            }
        )
    }

    private var strengthRIRBinding: Binding<Double> {
        Binding(
            get: {
                workoutManager
                    .strengthSession?
                    .draftRIR ?? 2
            },
            set: {
                workoutManager.updateStrengthDraft(
                    rir: $0
                )
            }
        )
    }

    private func strengthRestText(
        _ seconds: Int
    ) -> String {
        if seconds == 0 {
            return "None"
        }

        if seconds >= 60,
           seconds % 60 == 0 {
            return "\(seconds / 60) min"
        }

        return "\(seconds) sec"
    }

    private func structuredStepTargetText(
        _ step: WatchRunningWorkoutStep
    ) -> String? {
        var parts: [String] = []

        switch step.measure {
        case .distance:
            if let meters = step.distanceMeters {
                parts.append(
                    meters >= 1_000
                        ? String(
                            format: "%.1f km",
                            meters / 1_000
                        )
                        : "\(Int(meters.rounded())) m"
                )
            }

        case .time:
            if let seconds = step.durationSeconds {
                parts.append(durationText(seconds))
            }

        case .open:
            parts.append("Open")
        }

        if let intensity = step.intensityText,
           !intensity.isEmpty {
            parts.append(intensity)
        }

        return parts.isEmpty
            ? nil
            : parts.joined(separator: " · ")
    }

    private var completedContent: some View {
        VStack(spacing: 8) {
            VStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(WatchTheme.green)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Workout Saved",
                        norwegian: "Økt lagret"
                    )
                )
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(
                    WatchTheme.textPrimary
                )
            }
            .padding(.top, 0)

            if workoutManager.liveSurfaceContext.liveGhost != nil {
                VStack(alignment: .leading, spacing: 5) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Live Ghost workout saved",
                            norwegian: "Live Ghost-økt lagret"
                        ),
                        systemImage: "checkmark.shield"
                    )
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WatchTheme.green)

                    Text(ATHLTHLocalization.choose(
                        english: "Your recorded workout is safe. The shared race result is confirmed separately on iPhone after both athletes finish. Arena points still require approval.",
                        norwegian: "Økten din er lagret. Fellesresultatet bekreftes separat på iPhone når begge er ferdige. Arena-poeng krever fortsatt godkjenning."
                    ))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WatchTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(9)
                .watchSurface(radius: 14)
            }

            if let result = workoutManager.completedResult {
                if let ghost = result.soloGhostResult {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Ghost Race", systemImage: "flag.checkered")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WatchTheme.accentDeep)
                        Text(soloGhostResultTitle(ghost.outcome))
                            .font(.system(size: 15, weight: .semibold))
                        Text("\(Int(abs(ghost.timeGapSeconds).rounded())) " +
                             ATHLTHLocalization.choose(
                                english: ghost.timeGapSeconds >= 0 ? "sec ahead" : "sec behind",
                                norwegian: ghost.timeGapSeconds >= 0 ? "sek foran" : "sek bak"))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .watchSurface(radius: 14)
                }
                let summary = ATHLTHWorkoutSummaryEngine(
                    duration: result.duration, distanceMeters: result.distanceMeters,
                    activeCalories: result.activeCalories,
                    averageHeartRate: result.averageHeartRate,
                    maximumHeartRate: result.maxHeartRate,
                    activity: result.isSports == true ? "sports" : result.kind.rawValue,
                    completedSets: result.strengthSnapshot?.completedSets,
                    nativeRunningMetrics: result.nativeRunningMetrics
                )
                Text(result.isSports == true
                    ? ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
                    : result.kind.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WatchTheme.planSecondary)
                Text(summary.durationText)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WatchTheme.textPrimary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    metric(icon: "heart.fill", value: summary.averagePulseText,
                           label: ATHLTHLocalization.choose(english: "Avg HR", norwegian: "Snittpuls"))
                    if summary.maximumHeartRate != nil {
                        metric(icon: "heart.text.square.fill", value: summary.maximumPulseText,
                               label: ATHLTHLocalization.choose(english: "Max HR", norwegian: "Makspuls"))
                    }
                    metric(icon: "flame.fill", value: summary.calorieText,
                           label: ATHLTHLocalization.choose(english: "Energy", norwegian: "Energi"))
                    if summary.distanceMeters != nil {
                        metric(icon: "location.fill", value: summary.distanceText,
                               label: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"))
                    }
                    if summary.paceSecondsPerKilometer != nil {
                        metric(icon: "speedometer", value: summary.paceText,
                               label: ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo"))
                    } else if summary.speedKilometersPerHour != nil {
                        metric(icon: "speedometer", value: summary.speedText,
                               label: ATHLTHLocalization.choose(english: "Avg speed", norwegian: "Snittfart"))
                    } else if let split = summary.rowingSplitSeconds {
                        metric(icon: "speedometer", value: ATHLTHWorkoutSummaryEngine.durationText(split),
                               label: "/500 m")
                    }
                    if let native = summary.nativeRunningMetrics {
                        if let watts = ATHLTHWorkoutSummaryEngine.roundedInteger(native.powerWatts), watts > 0 {
                            metric(icon: "bolt.fill", value: "\(watts) W",
                                   label: ATHLTHLocalization.choose(english: "Avg power", norwegian: "Snittwatt"))
                        }
                        if let stride = ATHLTHWorkoutSummaryEngine.positive(native.strideMeters) {
                            metric(icon: "figure.run", value: String(format: "%.2f m", stride),
                                   label: ATHLTHLocalization.choose(english: "Stride", norwegian: "Steglengde"))
                        }
                        if let vertical = ATHLTHWorkoutSummaryEngine.positive(native.verticalCentimeters) {
                            metric(icon: "arrow.up.and.down", value: String(format: "%.1f cm", vertical),
                                   label: ATHLTHLocalization.choose(english: "Oscillation", norwegian: "Vertikal"))
                        }
                        if let contact = ATHLTHWorkoutSummaryEngine.roundedInteger(native.groundContactMilliseconds), contact > 0 {
                            metric(icon: "timer", value: "\(contact) ms",
                                   label: ATHLTHLocalization.choose(english: "Ground contact", norwegian: "Bakkekontakt"))
                        }
                    }
                    if let sets = summary.completedSets {
                        metric(icon: "checkmark.circle", value: String(sets),
                               label: ATHLTHLocalization.choose(english: "Sets", norwegian: "Sett"))
                    }
                }
                .padding(9)
                .watchSurface(radius: 14)

                if let zones = result.nativeHeartRateZones,
                   let valid = ATHLTHRecordedHeartRateZones.validated(zones),
                   valid.contains(where: { $0.durationSeconds > 0 }) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(result.nativeHeartRateZonesUseATHLTHScale == true
                            ? ATHLTHLocalization.choose(english: "ATHLTH zones · Apple Health", norwegian: "ATHLTH-soner · Apple Helse")
                            : ATHLTHLocalization.choose(english: "Apple Health heart rate zones", norwegian: "Pulssoner fra Apple Helse"))
                            .font(.caption.weight(.semibold))
                        ForEach(valid) { zone in
                            HStack {
                                Text(ATHLTHLiveZonePolicy.recordedLabel(index: zone.index,
                                    authored: result.nativeHeartRateZonesUseATHLTHScale == true))
                                    .font(.caption2.weight(.semibold))
                                Spacer()
                                Text(ATHLTHWorkoutSummaryEngine.durationText(zone.durationSeconds))
                                    .font(.caption2.monospacedDigit())
                            }
                            ProgressView(value: zone.durationSeconds, total: max(1, valid.reduce(0) { $0 + $1.durationSeconds }))
                                .tint(WatchTheme.premiumGold)
                        }
                    }
                    .padding(9)
                    .watchSurface(radius: 14)
                }

                WatchCoachReflectionView(snapshot: { workoutManager.coachReflectionSnapshot() })
                    .id(result.id)

                if result.healthKitWorkoutUUID != nil {
                    WatchCompletedEffortRatingView(resultID: result.id)
                        .environmentObject(workoutManager)
                        .id(result.id)
                }

                if let laps =
                        result.lapSummaries,
                   !laps.isEmpty {
                    VStack(
                        alignment: .leading,
                        spacing: 7
                    ) {
                        HStack {
                            Label(
                                "Laps",
                                systemImage:
                                    "flag.fill"
                            )
                            .font(
                                .system(
                                    size: 10,
                                    weight: .bold
                                )
                            )
                            .foregroundStyle(
                                WatchTheme.accent
                            )

                            Spacer()

                            Text(
                                "\(laps.count)"
                            )
                            .font(
                                .system(
                                    size: 9,
                                    weight: .bold
                                )
                            )
                            .foregroundStyle(
                                WatchTheme.muted
                            )
                        }

                        ForEach(
                            Array(
                                laps
                                    .suffix(6)
                                    .enumerated()
                            ),
                            id: \.offset
                        ) { _, lap in
                            HStack {
                                Text(
                                    ATHLTHLocalization.format(
                                    "Lap %d",
                                    lap.number
                                )
                                )
                                .font(
                                    .system(
                                        size: 9,
                                        weight: .semibold
                                    )
                                )

                                Spacer()

                                Text(
                                    durationText(
                                        lap.elapsedTime
                                    )
                                )
                                .font(
                                    .system(
                                        size: 9,
                                        weight: .semibold,
                                        design: .rounded
                                    )
                                )
                                .monospacedDigit()

                                if let pace =
                                        lap.averagePaceSecondsPerKilometer {
                                    Text(
                                        lapPaceText(
                                            pace
                                        )
                                    )
                                    .font(
                                        .system(
                                            size: 8,
                                            weight: .semibold,
                                            design: .rounded
                                        )
                                    )
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        WatchTheme.muted
                                    )
                                }
                            }
                        }

                        if let count =
                                result.automaticPauseCount,
                           count > 0 {
                            Label(
                                ATHLTHLocalization.format(
                                    "Auto-Pause %dx",
                                    count
                                ),
                                systemImage:
                                    "pause.circle.fill"
                            )
                            .font(
                                .system(
                                    size: 8,
                                    weight: .semibold
                                )
                            )
                            .foregroundStyle(
                                WatchTheme.muted
                            )
                        }
                    }
                    .padding(10)
                    .watchSurface()
                }

                if let match =
                        result.routeMatchPercent {
                    VStack(
                        alignment: .leading,
                        spacing: 7
                    ) {
                        HStack {
                            Label(
                                "Route match",
                                systemImage:
                                    "checkmark.seal.fill"
                            )
                            .font(
                                .system(
                                    size: 10,
                                    weight: .bold
                                )
                            )
                            .foregroundStyle(
                                WatchTheme.green
                            )

                            Spacer()

                            Text(
                                "\(Int(match.rounded()))%"
                            )
                            .font(
                                .system(
                                    size: 13,
                                    weight: .bold
                                )
                            )
                            .monospacedDigit()
                        }

                        if let average =
                                result
                                    .routeAverageDeviationMeters,
                           let maximum =
                                result
                                    .routeMaxDeviationMeters {
                            Text(
                                ATHLTHLocalization.format(
                                    "Avg %d m · Max %d m deviation",
                                    Int(average.rounded()),
                                    Int(maximum.rounded())
                                )
                            )
                            .font(
                                .system(size: 8)
                            )
                            .foregroundStyle(
                                WatchTheme.muted
                            )
                        }

                        Label(
                            result
                                .routeLeaderboardEligible ==
                                true
                                ? "Leaderboard eligible"
                                : "Route match below leaderboard requirements",
                            systemImage:
                                result
                                    .routeLeaderboardEligible ==
                                    true
                                    ? "trophy.fill"
                                    : "info.circle"
                        )
                        .font(
                            .system(
                                size: 8,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(
                            result
                                .routeLeaderboardEligible ==
                                true
                                ? WatchTheme.green
                                : WatchTheme.muted
                        )
                    }
                    .padding(10)
                    .watchSurface()
                }
            }

            Button {
                workoutManager.reset()
            } label: {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Done",
                        norwegian: "Ferdig"
                    )
                )
                .font(
                    .system(
                        size: 14,
                        weight: .bold
                    )
                )
                .foregroundStyle(
                    Color.white
                )
                .frame(
                    maxWidth: .infinity
                )
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchTheme.green)
        }
        .foregroundStyle(
            WatchTheme.textPrimary
        )
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var workoutMap: some View {
        let liveCoordinates = workoutManager.routePoints
            .sorted { $0.sequence < $1.sequence }
            .map {
                CLLocationCoordinate2D(
                    latitude: $0.latitude,
                    longitude: $0.longitude
                )
            }

        let plannedCoordinates = workoutManager.plannedRoute?.points
            .sorted { $0.sequence < $1.sequence }
            .map {
                CLLocationCoordinate2D(
                    latitude: $0.latitude,
                    longitude: $0.longitude
                )
            } ?? []

        let coordinates = liveCoordinates.count >= 2
            ? liveCoordinates
            : plannedCoordinates

        if workoutManager.kind != .strength, coordinates.count >= 2 {
            Map {
                MapPolyline(coordinates: coordinates)
                    .stroke(WatchTheme.green, lineWidth: 4)
            }
            .frame(height: 104)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
                .stroke(WatchTheme.border, lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private func metric(
        icon: String,
        value: String,
        label: String
    ) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WatchTheme.green)

            Text(value)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Text(label)
                .font(.system(size: 7))
                .foregroundStyle(WatchTheme.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private var stateTitle: String {
        switch workoutManager.state {
        case .preparing: return "Starting"
        case .running: return "Live"
        case .paused: return "Paused"
        case .ending: return "Saving"
        case .completed: return "Saved"
        case .idle: return "Ready"
        case .failed: return "Error"
        }
    }

    private func lapPaceText(
        _ secondsPerKilometer:
            TimeInterval
    ) -> String {
        guard secondsPerKilometer.isFinite,
              secondsPerKilometer > 0
        else {
            return "—"
        }

        let total =
            max(
                Int(
                    secondsPerKilometer
                        .rounded()
                ),
                0
            )

        return String(
            format:
                "%d:%02d/km",
            total / 60,
            total % 60
        )
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct WatchSpotifyRemotePage: View {
    var body: some View {
        // Native watchOS Now Playing controls the audio source that is
        // actually active on the Watch (including third-party apps such as
        // Spotify). Keeping this page system-owned also means downloaded
        // Spotify playback can be controlled while the iPhone is left behind.
        NowPlayingView()
            .ignoresSafeArea()
    }
}


/// Crown edits are valid only for the workout/exercise/set that owns the
/// focused field. A remote set transition must release focus before a new edit.
private struct WatchStrengthCrownScope: Equatable {
    let workoutID: UUID
    let exerciseIndex: Int
    let setIndex: Int

    init(_ snapshot: WatchStrengthSessionSnapshot) {
        workoutID = snapshot.workoutID
        exerciseIndex = snapshot.exerciseIndex
        setIndex = snapshot.setIndex
    }
}

private struct WatchStrengthPrimaryCrownMetric: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let icon: String
    let tint: Color
    var compact: Bool = false

    @EnvironmentObject private var workoutManager: WatchWorkoutManager
    @FocusState private var crownFocused: Bool
    @State private var editingScope: WatchStrengthCrownScope?

    private var scope: WatchStrengthCrownScope? {
        workoutManager.strengthSession.map(WatchStrengthCrownScope.init)
    }

    private var canEdit: Bool {
        editingScope != nil && editingScope == scope &&
            workoutManager.strengthSession?.inputMode != .iPhone &&
            !workoutManager.strengthActionPending
    }

    private func selectField() {
        guard canEdit else { return }
        if !crownFocused {
            crownPosition = snapped(value)
        }
        crownFocused = true
    }
    // Keep the Crown's transient rotation separate from the live Watch/iPhone
    // snapshot. Remote updates during rotation must not reset its position.
    @State private var crownPosition: Double = 0

    private var discreteCrownValue: Binding<Double> {
        Binding(
            get: { crownPosition },
            set: { proposed in
                guard crownFocused, canEdit, proposed.isFinite else { return }
                let next = snapped(proposed)
                guard abs(next - crownPosition) > 0.0001 else { return }
                crownPosition = next
                if abs(next - value) > 0.0001 {
                    value = next
                }
            }
        )
    }

    private func snapped(_ proposed: Double) -> Double {
        guard proposed.isFinite, step.isFinite, step > 0 else { return range.lowerBound }
        let clamped = min(max(proposed, range.lowerBound), range.upperBound)
        let ticks = ((clamped - range.lowerBound) / step).rounded()
        return min(max(range.lowerBound + ticks * step, range.lowerBound),
                   range.upperBound)
    }

    private func adjustOneClick(_ direction: Double) {
        guard canEdit, direction.isFinite else { return }
        let next = snapped((crownFocused ? crownPosition : snapped(value)) + step * direction)
        guard abs(next - value) > 0.0001 else { return }
        selectField()
        crownPosition = next
        value = next
        // One tactile click per deliberate screen tap; rotational detents
        // retain watchOS's built-in Crown haptic feedback.
        WKInterfaceDevice.current().play(.click)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WatchTheme.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }

            Text(valueText)
                .font(
                    .system(
                        size:
                            compact
                                ? 24
                                : 26,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
                .foregroundStyle(WatchTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.68)

            HStack(spacing: 3) {
                Button {
                    adjustOneClick(-1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 27, height: 27)
                        .background(
                            tint.opacity(0.13),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    ATHLTHLocalization.choose(english: "Decrease", norwegian: "Reduser") +
                    " " + title
                )
                .accessibilityValue(valueText)
                .disabled(!canEdit || value <= range.lowerBound)

                Spacer(minLength: 0)

                Image(systemName: "digitalcrown.horizontal.arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(crownFocused ? WatchTheme.metricAccent : WatchTheme.textSecondary)
                    .accessibilityHidden(true)

                Spacer(minLength: 0)

                Button {
                    adjustOneClick(1)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 27, height: 27)
                        .background(
                            tint.opacity(0.13),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    ATHLTHLocalization.choose(english: "Increase", norwegian: "Øk") +
                    " " + title
                )
                .accessibilityValue(valueText)
                .disabled(!canEdit || value >= range.upperBound)
            }
            .foregroundStyle(tint)
        }
        .padding(
            compact
                ? 6
                : 8
        )
        .frame(
            maxWidth: .infinity,
            minHeight:
                compact
                    ? 64
                    : 76,
            alignment: .leading
        )
        .background(
            tint.opacity(
                crownFocused ? 0.23 : 0.08
            ),
            in: RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
            .stroke(
                crownFocused ? WatchTheme.metricAccent : WatchTheme.border,
                lineWidth:
                    crownFocused ? 2 : 0.75
            )
        }
        .contentShape(Rectangle())
        .focusable()
        .focused($crownFocused)
        .digitalCrownRotation(
            discreteCrownValue,
            from: range.lowerBound,
            through: range.upperBound,
            by: step,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onAppear {
            editingScope = scope
            crownPosition = snapped(value)
        }
        .onChange(of: scope) { _, next in
            crownFocused = false
            editingScope = next
            crownPosition = snapped(value)
        }
        .onChange(of: canEdit) { _, allowed in
            if !allowed { crownFocused = false }
        }
        .onDisappear {
            crownFocused = false
            editingScope = nil
        }
        .onChange(of: value) { _, updated in
            if !crownFocused {
                crownPosition = snapped(updated)
            }
        }
        .onChange(of: crownFocused) { _, focused in
            if focused && !canEdit {
                crownFocused = false
            } else {
                crownPosition = snapped(value)
            }
        }
        .onTapGesture { selectField() }
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Select this value and turn the Digital Crown",
            norwegian: "Velg verdien og drei på kronen"
        ))
    }
}

private struct WatchStrengthStaticPrimaryMetric: View {
    let title: String
    let valueText: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(WatchTheme.muted)

                Spacer(minLength: 0)
            }

            Text(valueText)
                .font(
                    .system(
                        size: 21,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .padding(8)
        .frame(
            maxWidth: .infinity,
            minHeight: 64,
            alignment: .leading
        )
        .background(
            tint.opacity(0.07),
            in: RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
        )
    }
}


private struct WatchStrengthCrownControl: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let icon: String
    let tint: Color

    @EnvironmentObject private var workoutManager: WatchWorkoutManager
    @FocusState private var crownFocused: Bool
    @State private var editingScope: WatchStrengthCrownScope?

    private var scope: WatchStrengthCrownScope? {
        workoutManager.strengthSession.map(WatchStrengthCrownScope.init)
    }

    private var canEdit: Bool {
        editingScope != nil && editingScope == scope &&
            workoutManager.strengthSession?.inputMode != .iPhone &&
            !workoutManager.strengthActionPending
    }

    private func selectField() {
        guard canEdit else { return }
        if !crownFocused {
            crownPosition = snapped(value)
        }
        crownFocused = true
    }
    @State private var crownPosition: Double = 0

    private var discreteCrownValue: Binding<Double> {
        Binding(
            get: { crownPosition },
            set: { proposed in
                guard crownFocused, canEdit, proposed.isFinite else { return }
                let next = snapped(proposed)
                guard abs(next - crownPosition) > 0.0001 else { return }
                crownPosition = next
                if abs(next - value) > 0.0001 {
                    value = next
                }
            }
        )
    }

    private func snapped(_ proposed: Double) -> Double {
        guard proposed.isFinite, step.isFinite, step > 0 else { return range.lowerBound }
        let clamped = min(max(proposed, range.lowerBound), range.upperBound)
        return min(max(
            range.lowerBound +
                ((clamped - range.lowerBound) / step).rounded() * step,
            range.lowerBound
        ), range.upperBound)
    }

    private func adjustOneClick(_ direction: Double) {
        guard canEdit, direction.isFinite else { return }
        let next = snapped((crownFocused ? crownPosition : snapped(value)) + step * direction)
        guard abs(next - value) > 0.0001 else { return }
        selectField()
        crownPosition = next
        value = next
        WKInterfaceDevice.current().play(.click)
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(WatchTheme.muted)

                Text(valueText)
                    .font(
                        .system(
                            size: 17,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
            }

            Spacer()

            Button {
                adjustOneClick(-1)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                ATHLTHLocalization.choose(english: "Decrease", norwegian: "Reduser") +
                " " + title
            )
            .accessibilityValue(valueText)
            .disabled(!canEdit || value <= range.lowerBound)

            Image(systemName: "digitalcrown.horizontal.arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(crownFocused ? WatchTheme.metricAccent : WatchTheme.textSecondary)
                    .accessibilityHidden(true)

            Button {
                adjustOneClick(1)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                ATHLTHLocalization.choose(english: "Increase", norwegian: "Øk") +
                " " + title
            )
            .accessibilityValue(valueText)
            .disabled(!canEdit || value >= range.upperBound)
        }
        .padding(9)
        .watchSurface()
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(crownFocused ? WatchTheme.metricAccent : .clear, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .focusable()
        .focused($crownFocused)
        .digitalCrownRotation(
            discreteCrownValue,
            from: range.lowerBound,
            through: range.upperBound,
            by: step,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onAppear {
            editingScope = scope
            crownPosition = snapped(value)
        }
        .onChange(of: scope) { _, next in
            crownFocused = false
            editingScope = next
            crownPosition = snapped(value)
        }
        .onChange(of: canEdit) { _, allowed in
            if !allowed { crownFocused = false }
        }
        .onDisappear {
            crownFocused = false
            editingScope = nil
        }
        .onChange(of: value) { _, updated in
            if !crownFocused {
                crownPosition = snapped(updated)
            }
        }
        .onChange(of: crownFocused) { _, focused in
            if focused && !canEdit {
                crownFocused = false
            } else {
                crownPosition = snapped(value)
            }
        }
        .onTapGesture { selectField() }
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Select this value and turn the Digital Crown",
            norwegian: "Velg verdien og drei på kronen"
        ))
    }
}


private struct WatchStrengthRestView: View {
    let restEndsAt: Date
    let onAdd: () -> Void
    let onSkip: () -> Void
    let onNextExercise: (() -> Void)?
    var allowsControls = true
    var allowsExtendRest = true
    var nextSetNumber: Int? = nil
    var totalSetCount: Int? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(
                restEndsAt.timeIntervalSince(context.date), 0
            )

            VStack(spacing: 7) {
                Text(ATHLTHLocalization.choose(
                    english: "REST", norwegian: "PAUSE"
                ))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(WatchTheme.liveStrengthLoad)

                if remaining > 0 {
                    Text(durationText(remaining))
                        .font(.system(
                            size: 38, weight: .bold, design: .rounded
                        ))
                        .monospacedDigit()
                        .foregroundStyle(WatchTheme.textPrimary)
                        .accessibilityLabel(
                            ATHLTHLocalization.choose(
                                english: "Rest remaining",
                                norwegian: "Gjenstående pause"
                            )
                        )
                        .accessibilityValue(durationText(remaining))
                } else {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "READY", norwegian: "KLAR"
                        ),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchTheme.liveStrengthLoad)
                }

                if let nextSetNumber, let totalSetCount,
                   onNextExercise == nil, totalSetCount > 0 {
                    Text(ATHLTHLocalization.choose(
                        english: "NEXT SET \(nextSetNumber) OF \(totalSetCount)",
                        norwegian: "NESTE SETT \(nextSetNumber) AV \(totalSetCount)"
                    ))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(WatchTheme.textSecondary)
                }

                if allowsControls {
                    HStack(spacing: 7) {
                        if allowsExtendRest {
                            Button {
                                onAdd()
                            } label: {
                                Text("+30 s")
                                    .font(.system(size: 11, weight: .bold))
                                    .frame(maxWidth: .infinity, minHeight: 32)
                            }
                            .buttonStyle(WatchStrengthRestButtonStyle(primary: false))
                        }

                        Button {
                            if let onNextExercise {
                                onNextExercise()
                            } else {
                                onSkip()
                            }
                        } label: {
                            Text(
                                onNextExercise != nil
                                    ? ATHLTHLocalization.choose(
                                        english: "Next exercise",
                                        norwegian: "Neste øvelse"
                                    )
                                    : (
                                        remaining > 0
                                            ? ATHLTHLocalization.choose(
                                                english: "Skip rest",
                                                norwegian: "Hopp over"
                                            )
                                            : ATHLTHLocalization.choose(
                                                english: "Start next set",
                                                norwegian: "Start neste sett"
                                            )
                                    )
                            )
                            .font(.system(size: 11, weight: .semibold))
                            .minimumScaleFactor(0.77)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(WatchStrengthRestButtonStyle(primary: true))
                        // Never shorten a prescribed rest via an accidental gesture.
                        .handGestureShortcut(.primaryAction, isEnabled: remaining <= 0)
                    }
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "Continue on iPhone",
                        norwegian: "Fortsett på iPhone"
                    ))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WatchTheme.muted)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(
                WatchTheme.planCanvas,
                in: RoundedRectangle(cornerRadius: 17, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(WatchTheme.planBorder, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
        }
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let total = max(Int(duration.rounded(.up)), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Explicit brand colours prevent watchOS's default tinted button surfaces
/// from introducing blue into the warm strength-rest card.
private struct WatchStrengthRestButtonStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // Dark brand ink on gold is more legible than white on gold.
            .foregroundStyle(Color(red: 0.07, green: 0.08, blue: 0.10))
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(
                primary ? WatchTheme.premiumGold : WatchTheme.accentSoft,
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}


private struct WatchRunWalkWorkoutPager: View {
    @EnvironmentObject private var workoutManager: WatchWorkoutManager

    @State private var selectedPage = 0

    var body: some View {
        TabView(selection: $selectedPage) {
            ScrollView {
                livePage
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
            }
            .tag(0)

            ScrollView {
                workoutRoutePage
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
            }
            .tag(1)

            ScrollView {
                controlsPage
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
            }
            .tag(2)
        }
        .tabViewStyle(.verticalPage)
        .background(
            WatchTheme.canvas
                .ignoresSafeArea()
        )
    }

    private var livePage: some View {
        VStack(spacing: 10) {
            pageHeader(
                title: workoutManager.kind.title,
                subtitle:
                    workoutManager.state == .paused
                        ? "Paused"
                        : "Live",
                icon: workoutManager.kind.systemImage
            )

            WatchLiveWorkoutFocusCard()

            VStack(spacing: 2) {
                Text(
                    workoutManager.currentPaceSecondsPerKilometer == nil
                        ? "AVG PACE"
                        : "CURRENT PACE"
                )
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(WatchTheme.muted)

                Text(
                    paceText(
                        workoutManager.currentPaceSecondsPerKilometer ??
                        workoutManager.averagePaceSecondsPerKilometer
                    )
                )
                .font(
                    .system(
                        size: 34,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
                .minimumScaleFactor(0.72)

                Text("/km")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(WatchTheme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .watchSurface(radius: 18)

            if workoutManager.ghostRaceTitle != nil {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(
                            "GHOST RACE",
                            systemImage: "figure.run"
                        )
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(WatchTheme.green)

                        Spacer()

                        if let timeDelta =
                                workoutManager
                                    .ghostTimeDeltaSeconds {
                            Text(
                                ghostTimeText(timeDelta)
                            )
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                        }
                    }

                    if let distanceDelta =
                            workoutManager
                                .ghostDistanceDeltaMeters {
                        Text(
                            ghostDistanceText(distanceDelta)
                        )
                        .font(
                            .system(
                                size: 17,
                                weight: .bold,
                                design: .rounded
                            )
                        )
                        .minimumScaleFactor(0.72)

                        HStack {
                            Text("YOU")
                            Spacer()
                            Text("GHOST")
                        }
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(WatchTheme.muted)

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(
                                        WatchTheme.muted
                                            .opacity(0.20)
                                    )
                                Capsule()
                                    .fill(WatchTheme.green)
                                    .frame(
                                        width:
                                            proxy.size.width *
                                            ghostProgressWidth(
                                                distanceDelta
                                            )
                                    )
                            }
                        }
                        .frame(height: 5)
                    } else {
                        Text("Finding both runners on the route…")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(WatchTheme.muted)
                    }

                    // Keep an immediately visible moving map on the workout
                    // page. The separate route page shows the larger version.
                    routeMap
                }
                .padding(10)
                .watchSurface()
            }

            HStack(spacing: 7) {
                runMetric(
                    title: "DISTANCE",
                    value: String(
                        format: "%.2f",
                        workoutManager.distanceMeters / 1_000
                    ),
                    suffix: "km"
                )

                runMetric(
                    title: "AVG PACE",
                    value: paceText(
                        workoutManager
                            .averagePaceSecondsPerKilometer
                    ),
                    suffix: "/km"
                )
            }

            HStack(spacing: 7) {
                runMetric(
                    title: "HEART RATE",
                    value:
                        workoutManager.heartRate > 0
                            ? "\(Int(workoutManager.heartRate.rounded()))"
                            : "—",
                    suffix: "bpm"
                )

                runMetric(
                    title: "TIME",
                    value: durationText(
                        workoutManager.elapsedTime
                    ),
                    suffix: ""
                )
            }

            if workoutManager.lapCount > 0 {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(
                            "Lap \(workoutManager.lapCount + 1)",
                            systemImage: "flag.fill"
                        )
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(WatchTheme.green)

                        Spacer()

                        Text(
                            durationText(
                                workoutManager
                                    .currentLapElapsedTime
                            )
                        )
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                    }

                    HStack {
                        Text(
                            String(
                                format: "%.2f km",
                                workoutManager
                                    .currentLapDistanceMeters /
                                    1_000
                            )
                        )
                        .font(.system(size: 10, weight: .semibold))

                        Spacer()

                        Text(
                            paceText(
                                workoutManager
                                    .currentLapPaceSecondsPerKilometer
                            ) + " /km"
                        )
                        .font(.system(size: 10, weight: .semibold))
                    }
                }
                .padding(10)
                .watchSurface()
            }

            pageHint(
                "Swipe or use the Digital Crown for Workout & Route"
            )
        }
    }

    private var workoutRoutePage: some View {
        VStack(spacing: 10) {
            pageHeader(
                title: "Workout & Route",
                subtitle: routePageSubtitle,
                icon: "map.fill"
            )

            if let workout =
                    workoutManager.structuredRunningWorkout,
               let step =
                    workoutManager.currentStructuredRunningStep {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workout.title)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(WatchTheme.muted)
                                .lineLimit(1)

                            Text(step.title)
                                .font(.system(size: 15, weight: .bold))
                                .lineLimit(2)
                        }

                        Spacer()

                        Text(
                            "\(workoutManager.structuredStepIndex + 1)/\(workout.steps.count)"
                        )
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(WatchTheme.green)
                    }

                    ProgressView(
                        value: structuredStepProgress(
                            step
                        )
                    )
                    .tint(WatchTheme.green)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TARGET")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(WatchTheme.muted)

                            Text(
                                structuredStepTargetText(
                                    step
                                ) ?? "Open"
                            )
                            .font(.system(size: 10, weight: .semibold))
                        }

                        Spacer()

                        if step.targetPaceMinSecondsPerKilometer != nil ||
                            step.targetPaceMaxSecondsPerKilometer != nil {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("ACTUAL")
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(WatchTheme.muted)

                                Text(
                                    paceText(
                                        workoutManager
                                            .currentPaceSecondsPerKilometer
                                    ) + " /km"
                                )
                                .font(.system(size: 10, weight: .semibold))
                            }
                        }
                    }

                    if let status = paceTargetStatus(
                        step
                    ) {
                        Label(
                            status.text,
                            systemImage: status.icon
                        )
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(status.color)
                    }

                    if let next =
                            workoutManager
                                .nextStructuredRunningStep {
                        Divider()

                        HStack {
                            Text("NEXT")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(WatchTheme.muted)

                            Spacer()

                            Text(next.title)
                                .font(.system(size: 9, weight: .semibold))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(10)
                .watchSurface()
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Label(
                        "Free \(workoutManager.kind.title)",
                        systemImage:
                            workoutManager.kind.systemImage
                    )
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(WatchTheme.green)

                    Text(
                        "No structured steps. Pace, distance and route tracking continue normally."
                    )
                    .font(.system(size: 9))
                    .foregroundStyle(WatchTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .watchSurface()
            }

            if let target =
                    workoutManager.targetAlertConfiguration {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(
                            "Live targets",
                            systemImage: "scope"
                        )
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(WatchTheme.green)

                        Spacer()

                        if let status =
                                workoutManager.liveTargetStatus {
                            Text(status)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(
                                    status == "On target"
                                        ? WatchTheme.green
                                        : .orange
                                )
                                .lineLimit(1)
                        }
                    }

                    if target.heartRateEnabled,
                       let minimum =
                            target.heartRateMinimumBPM,
                       let maximum =
                            target.heartRateMaximumBPM {
                        HStack {
                            Text(
                                target.heartRateZone.map {
                                    "Heart rate · Zone \($0)"
                                } ??
                                "Heart rate"
                            )
                            .font(.system(size: 9, weight: .semibold))

                            Spacer()

                            Text(
                                "\(Int(minimum.rounded()))–\(Int(maximum.rounded())) bpm"
                            )
                            .font(.system(size: 9, weight: .bold))
                            .monospacedDigit()
                        }
                    }

                    if target.paceAlertsEnabled {
                        HStack {
                            Text("Pace alerts")
                                .font(.system(size: 9, weight: .semibold))

                            Spacer()

                            Text(
                                "±\(Int(target.paceToleranceSecondsPerKilometer.rounded())) sec/km"
                            )
                            .font(.system(size: 9, weight: .bold))
                        }
                    }

                    HStack {
                        Text(
                            target.delivery.title
                        )
                        .font(.system(size: 8))
                        .foregroundStyle(WatchTheme.muted)

                        Spacer()

                        Text(
                            target.graceSeconds > 0
                                ? "after \(Int(target.graceSeconds)) sec"
                                : "immediately"
                        )
                        .font(.system(size: 8))
                        .foregroundStyle(WatchTheme.muted)
                    }
                }
                .padding(10)
                .watchSurface()
            }

            if let route =
                    workoutManager.plannedRoute {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(route.title)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)

                        Spacer()

                        if let progress =
                                workoutManager
                                    .routeProgressPercent {
                            Text(
                                "\(Int(progress.rounded()))%"
                            )
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(WatchTheme.green)
                        }
                    }

                    if let progress =
                            workoutManager
                                .routeProgressPercent {
                        ProgressView(
                            value: progress,
                            total: 100
                        )
                        .tint(WatchTheme.green)
                    }

                    if let toStart =
                            workoutManager
                                .routeDistanceToStartMeters,
                       toStart > 250,
                       (
                            workoutManager
                                .routeProgressPercent ??
                            0
                       ) < 3 {
                        Label(
                            routeDistanceText(toStart) +
                                " to start",
                            systemImage:
                                "location.circle.fill"
                        )
                        .font(
                            .system(
                                size: 9,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(.orange)
                    }

                    HStack(spacing: 7) {
                        runMetric(
                            title: "REMAINING",
                            value:
                                routeRemainingText,
                            suffix: ""
                        )

                        runMetric(
                            title: "ROUTE",
                            value:
                                routeDeviationText,
                            suffix: ""
                        )
                    }

                    routeMap
                }
                .padding(10)
                .watchSurface()
            } else {
                routeMap
            }

            pageHint(
                "Swipe for controls"
            )
        }
    }

    private var controlsPage: some View {
        VStack(spacing: 10) {
            pageHeader(
                title: "Controls",
                subtitle:
                    workoutManager.state == .paused
                        ? "Workout paused"
                        : "Workout running",
                icon: "slider.horizontal.3"
            )

            Button {
                if workoutManager.state == .paused {
                    workoutManager.resume()
                } else {
                    workoutManager.pause()
                }
            } label: {
                Label(
                    workoutManager.state == .paused
                        ? "Resume"
                        : "Pause",
                    systemImage:
                        workoutManager.state == .paused
                            ? "play.fill"
                            : "pause.fill"
                )
                .font(.system(size: 13, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 38)
            }
            .buttonStyle(.borderedProminent)
            .tint(
                workoutManager.state == .paused
                    ? WatchTheme.green
                    : .orange
            )
            .disabled(
                workoutManager.state == .ending
            )

            Button {
                workoutManager.markLap()
            } label: {
                HStack {
                    Label(
                        "Lap",
                        systemImage: "flag.fill"
                    )

                    Spacer()

                    Text(
                        "#\(workoutManager.lapCount + 1)"
                    )
                    .font(.caption2.monospacedDigit())
                }
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
            }
            .buttonStyle(.bordered)
            .disabled(
                workoutManager.state != .running
            )

            if workoutManager.audioCoachConfigured {
                Button {
                    workoutManager.setAudioCoachEnabled(
                        !workoutManager
                            .audioCoachConfiguration
                            .enabled
                    )
                } label: {
                    HStack {
                        Label(
                            "Audio Coach",
                            systemImage:
                                workoutManager
                                    .audioCoachConfiguration
                                    .enabled
                                    ? "speaker.wave.2.fill"
                                    : "speaker.slash.fill"
                        )

                        Spacer()

                        Text(
                            workoutManager
                                .audioCoachConfiguration
                                .enabled
                                ? "On"
                                : "Muted"
                        )
                        .font(.caption2.weight(.bold))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                }
                .buttonStyle(.bordered)
            }

            if workoutManager.isActive {
                WatchCoachReflectionView(snapshot: { workoutManager.coachReflectionSnapshot() })
                Button {
                    workoutManager.requestAIConversationOnIPhone()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "AI Coach on iPhone",
                            norwegian: "AI Coach på iPhone"
                        ),
                        systemImage: "mic.circle"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.bordered)
            }

            if workoutManager.audioCoachConfigured {
                NavigationLink {
                    WatchAudioCoachLiveSettingsView(
                        workoutManager: workoutManager
                    )
                } label: {
                    HStack {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Audio Coach settings",
                                norwegian: "Audio Coach-innstillinger"
                            ),
                            systemImage: "slider.horizontal.3"
                        )

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption2)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                }
                .buttonStyle(.bordered)
            }

            if let error =
                    workoutManager.errorMessage {
                Text(error)
                    .font(.system(size: 8))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
            }

            Button(role: .destructive) {
                workoutManager.end()
            } label: {
                Label(
                    "Finish Workout",
                    systemImage: "stop.fill"
                )
                .font(.system(size: 13, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 38)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(
                workoutManager.state == .ending
            )

            pageHint(
                "Audio Coach runs on Apple Watch during the workout."
            )
        }
    }

    private var routePageSubtitle: String {
        if workoutManager.plannedRoute != nil,
           workoutManager.structuredRunningWorkout != nil {
            return "Plan · Route"
        }

        if workoutManager.plannedRoute != nil {
            return "Route"
        }

        if workoutManager.structuredRunningWorkout != nil {
            return "Workout"
        }

        return "Free session"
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

    private var routeRemainingText: String {
        guard let meters =
                workoutManager.routeRemainingMeters
        else {
            return "—"
        }

        if meters >= 1_000 {
            return String(
                format: "%.1f km",
                meters / 1_000
            )
        }

        return "\(Int(meters.rounded())) m"
    }

    private var routeDeviationText: String {
        guard let meters =
                workoutManager.routeDeviationMeters
        else {
            return "Locating"
        }

        if meters <=
            workoutManager
                .routeAlertConfiguration
                .deviationMeters {
            return "On route"
        }

        return "\(Int(meters.rounded())) m off"
    }

    @ViewBuilder
    private var routeMap: some View {
        if workoutManager.hasFixedGhostRace {
            // Both the main running screen and the route page show the
            // same real-time race camera. The finish/pause controls remain
            // on their existing, separate controls page.
            WatchGhostRaceMiniMap(
                workoutManager: workoutManager,
                height: 150
            )
        } else {
            // Do not affect ordinary outdoor running and walking maps.
            let planned = workoutManager.plannedRoute?.points
                .sorted { $0.sequence < $1.sequence }
                .map {
                    CLLocationCoordinate2D(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                } ?? []

            let live = workoutManager.routePoints
                .sorted { $0.sequence < $1.sequence }
                .map {
                    CLLocationCoordinate2D(
                        latitude: $0.latitude,
                        longitude: $0.longitude
                    )
                }

            if planned.count >= 2 || live.count >= 2 {
                Map {
                    if planned.count >= 2 {
                        MapPolyline(coordinates: planned)
                            .stroke(WatchTheme.muted.opacity(0.55), lineWidth: 3)
                    }
                    if live.count >= 2 {
                        MapPolyline(coordinates: live)
                            .stroke(WatchTheme.green, lineWidth: 4)
                    }
                }
                .frame(height: 116)
                .clipShape(RoundedRectangle(cornerRadius: 15))
            }
        }
    }

    private func pageHeader(
        title: String,
        subtitle: String,
        icon: String
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(WatchTheme.green)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .bold))

                Text(subtitle)
                    .font(.system(size: 8))
                    .foregroundStyle(WatchTheme.muted)
            }

            Spacer()
        }
        .padding(.horizontal, 2)
    }

    private func runMetric(
        title: String,
        value: String,
        suffix: String
    ) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(WatchTheme.muted)
                .lineLimit(1)

            Text(value)
                .font(
                    .system(
                        size: 16,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            if !suffix.isEmpty {
                Text(suffix)
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(WatchTheme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 54)
        .padding(.vertical, 6)
        .watchSurface()
    }

    private func pageHint(
        _ text: String
    ) -> some View {
        Text(text)
            .font(.system(size: 7))
            .foregroundStyle(WatchTheme.muted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
    }

    private func ghostDistanceText(
        _ delta: Double
    ) -> String {
        let meters =
            Int(abs(delta).rounded())

        if meters < 8 {
            return "Neck and neck"
        }

        return delta >= 0
            ? "You +\(meters) m"
            : "Ghost +\(meters) m"
    }

    private func ghostTimeText(
        _ delta: TimeInterval
    ) -> String {
        let seconds =
            Int(abs(delta).rounded())
        let prefix =
            delta >= 0 ? "−" : "+"

        return prefix +
            String(
                format: "%d:%02d",
                seconds / 60,
                seconds % 60
            )
    }

    private func ghostProgressWidth(
        _ delta: Double
    ) -> Double {
        let normalized =
            min(
                abs(delta) / 150,
                1
            )

        if abs(delta) < 8 {
            return 0.5
        }

        return delta >= 0
            ? 0.5 + normalized * 0.5
            : 0.5 - normalized * 0.5
    }

    private func paceText(
        _ pace: TimeInterval?
    ) -> String {
        guard let pace,
              pace.isFinite,
              pace > 0
        else {
            return "—"
        }

        let total =
            max(
                Int(pace.rounded()),
                0
            )

        return String(
            format: "%d:%02d",
            total / 60,
            total % 60
        )
    }

    private func durationText(
        _ duration: TimeInterval
    ) -> String {
        let total =
            max(
                Int(duration.rounded(.down)),
                0
            )
        let hours = total / 3_600
        let minutes =
            (total % 3_600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours,
                minutes,
                seconds
            )
        }

        return String(
            format: "%02d:%02d",
            minutes,
            seconds
        )
    }

    private func structuredStepProgress(
        _ step: WatchRunningWorkoutStep
    ) -> Double {
        switch step.measure {
        case .time:
            guard let target =
                    step.durationSeconds,
                  target > 0
            else {
                return 0
            }

            return min(
                workoutManager
                    .currentStructuredStepElapsedTime /
                    target,
                1
            )

        case .distance:
            guard let target =
                    step.distanceMeters,
                  target > 0
            else {
                return 0
            }

            return min(
                workoutManager
                    .currentStructuredStepDistanceMeters /
                    target,
                1
            )

        case .open:
            return 0
        }
    }

    private func structuredStepTargetText(
        _ step: WatchRunningWorkoutStep
    ) -> String? {
        var parts: [String] = []

        switch step.measure {
        case .distance:
            if let meters = step.distanceMeters {
                parts.append(
                    meters >= 1_000
                        ? String(
                            format: "%.1f km",
                            meters / 1_000
                        )
                        : "\(Int(meters.rounded())) m"
                )
            }

        case .time:
            if let seconds =
                    step.durationSeconds {
                parts.append(
                    durationText(seconds)
                )
            }

        case .open:
            parts.append("Open")
        }

        if let intensity = step.intensityText,
           !intensity.isEmpty {
            parts.append(intensity)
        }

        return parts.isEmpty
            ? nil
            : parts.joined(
                separator: " · "
            )
    }

    private func paceTargetStatus(
        _ step: WatchRunningWorkoutStep
    ) -> (
        text: String,
        icon: String,
        color: Color
    )? {
        guard let actual =
                workoutManager
                    .currentPaceSecondsPerKilometer
        else {
            return nil
        }

        let first =
            step.targetPaceMinSecondsPerKilometer
        let second =
            step.targetPaceMaxSecondsPerKilometer

        guard first != nil || second != nil else {
            return nil
        }

        let low = min(
            first ?? second ?? actual,
            second ?? first ?? actual
        )
        let high = max(
            first ?? second ?? actual,
            second ?? first ?? actual
        )

        if actual < low {
            return (
                "Faster than target",
                "arrow.up.circle.fill",
                .orange
            )
        }

        if actual > high {
            return (
                "Slower than target",
                "arrow.down.circle.fill",
                .orange
            )
        }

        return (
            "On target",
            "checkmark.circle.fill",
            WatchTheme.green
        )
    }
}


struct WatchAudioCoachLiveSettingsView: View {
    @ObservedObject var workoutManager: WatchWorkoutManager
    @State private var showAdvancedSettings = false

    private var selectedExperience: ATHLTHCoachExperiencePreset? {
        ATHLTHCoachExperiencePreset.allCases.first {
            $0.matches(configuration, kind: workoutManager.kind)
        }
    }

    var body: some View {
        Form {
            Section("Audio Coach") {
                Toggle(
                    ATHLTHLocalization.choose(
                        english: "Voice guidance",
                        norwegian: "Taleveiledning"
                    ),
                    isOn: boolBinding(\.enabled)
                )
                Text(ATHLTHLocalization.choose(
                    english: "Only this workout. Training and safety alerts keep working.",
                    norwegian: "Kun denne økten. Trening og sikkerhetsvarsler fortsetter."
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            if configuration.enabled {
                Section {
                    ForEach(ATHLTHCoachExperiencePreset.allCases) { preset in
                        Button {
                            update { value in
                                value = preset.applying(
                                    to: value,
                                    kind: workoutManager.kind
                                )
                            }
                        } label: {
                            HStack(spacing: 7) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(preset.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 2)
                                if selectedExperience == preset {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(WatchTheme.accent)
                                }
                            }
                        }
                        .accessibilityAddTraits(
                            selectedExperience == preset ? .isSelected : []
                        )
                    }
                    if selectedExperience == nil {
                        Text(ATHLTHLocalization.choose(
                            english: "Custom settings active",
                            norwegian: "Tilpassede innstillinger er aktive"
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(ATHLTHLocalization.choose(
                        english: "How much guidance?",
                        norwegian: "Hvor mye veiledning?"
                    ))
                }

                Section {
                    ForEach([
                        ATHLTHCoachSpeechStyle.balanced,
                        .motivating
                    ]) { style in
                        Button {
                            update { $0.speechStyle = style }
                        } label: {
                            HStack {
                                Text(style.title)
                                Spacer()
                                if (configuration.speechStyle ?? .balanced) == style {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(WatchTheme.accent)
                                }
                            }
                        }
                        .accessibilityAddTraits(
                            (configuration.speechStyle ?? .balanced) == style
                                ? .isSelected : []
                        )
                    }
                } header: {
                    Text(ATHLTHLocalization.choose(
                        english: "Coach personality",
                        norwegian: "Coachen sin talemåte"
                    ))
                }

                Section {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAdvancedSettings.toggle()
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
                            Image(systemName: showAdvancedSettings
                                ? "chevron.up" : "chevron.down")
                        }
                    }
                }

                if showAdvancedSettings {
                Section {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Speaking style", norwegian: "Talemåte"
                        ),
                        selection: Binding(
                            get: { configuration.speechStyle ?? .balanced },
                            set: { selected in
                                update { $0.speechStyle = selected }
                            }
                        )
                    ) {
                        ForEach(ATHLTHCoachSpeechStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "Only this workout. Timing and safety alerts are unchanged.",
                        norwegian: "Kun denne økten. Hyppighet og sikkerhetsvarsler er uendret."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } header: {
                    Text(ATHLTHLocalization.choose(
                        english: "Speaking style", norwegian: "Talemåte"
                    ))
                }

                if workoutManager.kind != .strength {
                Section(ATHLTHLocalization.choose(
                    english: "When to speak", norwegian: "Når skal den snakke"
                )) {
                    Toggle(
                        "Distance",
                        isOn: distanceTriggerBinding
                    )

                    if configuration.distanceIntervalMeters != nil {
                        Stepper(
                            distanceIntervalLabel,
                            value: distanceIntervalBinding,
                            in: 250...10_000,
                            step: 250
                        )
                    }

                    Toggle(
                        "Time",
                        isOn: timeTriggerBinding
                    )

                    if configuration.timeIntervalSeconds != nil {
                        Stepper(
                            timeIntervalLabel,
                            value: timeIntervalBinding,
                            in: 60...3_600,
                            step: 60
                        )
                    }
                }

                Section("Workout updates") {
                    Toggle(
                        "Distance",
                        isOn: boolBinding(\.announceDistance)
                    )
                    Toggle(
                        "Elapsed time",
                        isOn: boolBinding(\.announceElapsedTime)
                    )
                    Toggle(
                        "Average pace",
                        isOn: boolBinding(\.announceAveragePace)
                    )
                    Toggle(
                        "Current time",
                        isOn: boolBinding(\.announceClockTime)
                    )
                    Toggle(
                        "Heart rate",
                        isOn: boolBinding(\.announceHeartRate)
                    )
                }

                Section("Route") {
                    Toggle(
                        "Remaining distance",
                        isOn:
                            boolBinding(
                                \.announceRemainingRouteDistance
                            )
                    )
                    Toggle(
                        "Estimated time left",
                        isOn:
                            boolBinding(
                                \.announceEstimatedRemainingRouteTime
                            )
                    )
                }

                Section("Structured workout") {
                    Toggle(
                        "Current / next step",
                        isOn:
                            boolBinding(
                                \.announceCurrentWorkoutStep
                            )
                    )
                    Toggle(
                        "Remaining step time",
                        isOn:
                            boolBinding(
                                \.announceRemainingStepTime
                            )
                    )
                    Toggle(
                        "Remaining step distance",
                        isOn:
                            boolBinding(
                                \.announceRemainingStepDistance
                            )
                    )
                }

                }

                if workoutManager.kind == .strength {
                    Section(ATHLTHLocalization.choose(
                        english: "Strength updates", norwegian: "Styrkemeldinger"
                    )) {
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Set completed", norwegian: "Sett fullført"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthSetComplete,
                                defaultValue: false
                            )
                        )
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Rest started", norwegian: "Hvile startet"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthRestStarted,
                                defaultValue: false
                            )
                        )
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Rest countdown", norwegian: "Nedtelling av hvile"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthRestCountdown,
                                defaultValue: false
                            )
                        )
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Rest complete", norwegian: "Hvile ferdig"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthRestComplete,
                                defaultValue: false
                            )
                        )
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Next exercise", norwegian: "Neste øvelse"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthNextExercise,
                                defaultValue: false
                            )
                        )
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Next set", norwegian: "Neste sett"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthNextSetDetails,
                                defaultValue: true
                            )
                        )
                        Toggle(
                            ATHLTHLocalization.choose(
                                english: "Progress", norwegian: "Fremdrift"
                            ),
                            isOn: optionalBoolBinding(
                                \.announceStrengthExerciseProgress,
                                defaultValue: false
                            )
                        )
                    }
                }

                Section(ATHLTHLocalization.choose(
                    english: "Music", norwegian: "Musikk"
                )) {
                    Toggle(
                        "Lower music for coach",
                        isOn: duckOtherAudioBinding
                    )

                    Text(
                        configuration.shouldDuckOtherAudio
                            ? "Spotify returns to normal volume after each cue."
                            : "Coach mixes with music at full music volume."
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                }

                Section(ATHLTHLocalization.choose(
                    english: "Voice", norwegian: "Stemme"
                )) {
                    Picker(
                        "Language",
                        selection: languageBinding
                    ) {
                        ForEach(
                            WatchAudioCoachLanguage.allCases,
                            id: \.self
                        ) { language in
                            Text(language.title)
                                .tag(language)
                        }
                    }
                }
            }
        }
        .navigationTitle("Audio Coach")
    }

    private func optionalBoolBinding(
        _ keyPath: WritableKeyPath<WatchAudioCoachConfiguration, Bool?>,
        defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { configuration[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                update { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private var configuration:
        WatchAudioCoachConfiguration {
        workoutManager.audioCoachConfiguration
    }

    private func update(
        _ mutate:
            (inout WatchAudioCoachConfiguration) -> Void
    ) {
        var updated = configuration
        mutate(&updated)
        workoutManager.updateAudioCoachDuringWorkout(updated)
    }

    private func boolBinding(
        _ keyPath:
            WritableKeyPath<
                WatchAudioCoachConfiguration,
                Bool
            >
    ) -> Binding<Bool> {
        Binding(
            get: {
                configuration[keyPath: keyPath]
            },
            set: { value in
                update {
                    $0[keyPath: keyPath] = value
                }
            }
        )
    }

    private var languageBinding:
        Binding<WatchAudioCoachLanguage> {
        Binding(
            get: {
                configuration.language
            },
            set: { value in
                update {
                    $0.language = value
                    $0.voiceIdentifier = nil
                }
            }
        )
    }

    private var duckOtherAudioBinding:
        Binding<Bool> {
        Binding(
            get: {
                configuration.shouldDuckOtherAudio
            },
            set: { value in
                update {
                    $0.duckOtherAudio = value
                }
            }
        )
    }

    private var distanceTriggerBinding:
        Binding<Bool> {
        Binding(
            get: {
                configuration.distanceIntervalMeters != nil
            },
            set: { enabled in
                update {
                    $0.distanceIntervalMeters =
                        enabled
                            ? (
                                $0.distanceIntervalMeters ??
                                1_000
                            )
                            : nil
                }
            }
        )
    }

    private var timeTriggerBinding:
        Binding<Bool> {
        Binding(
            get: {
                configuration.timeIntervalSeconds != nil
            },
            set: { enabled in
                update {
                    $0.timeIntervalSeconds =
                        enabled
                            ? (
                                $0.timeIntervalSeconds ??
                                600
                            )
                            : nil
                }
            }
        )
    }

    private var distanceIntervalBinding:
        Binding<Double> {
        Binding(
            get: {
                configuration.distanceIntervalMeters ??
                1_000
            },
            set: { value in
                update {
                    $0.distanceIntervalMeters = value
                }
            }
        )
    }

    private var timeIntervalBinding:
        Binding<Double> {
        Binding(
            get: {
                configuration.timeIntervalSeconds ??
                600
            },
            set: { value in
                update {
                    $0.timeIntervalSeconds = value
                }
            }
        )
    }

    private var distanceIntervalLabel: String {
        let meters =
            configuration.distanceIntervalMeters ??
            1_000

        if meters >= 1_000 {
            return String(
                format: "%.2g km",
                meters / 1_000
            )
        }

        return "\(Int(meters.rounded())) m"
    }

    private var timeIntervalLabel: String {
        let minutes =
            max(
                Int(
                    (
                        (
                            configuration
                                .timeIntervalSeconds ??
                            600
                        ) / 60
                    ).rounded()
                ),
                1
            )

        return "\(minutes) min"
    }
}

private func soloGhostResultTitle(_ outcome: ATHLTHSoloGhostComparison.Outcome) -> String {
    switch outcome {
    case .ahead: return ATHLTHLocalization.choose(english: "You beat the ghost", norwegian: "Du slo ghosten")
    case .behind: return ATHLTHLocalization.choose(english: "The ghost won", norwegian: "Ghosten vant")
    case .tied: return ATHLTHLocalization.choose(english: "Tie", norwegian: "Uavgjort")
    case .incomplete: return ATHLTHLocalization.choose(english: "Goal not completed", norwegian: "Målet ble ikke fullført")
    }
}


/// Optional post-workout rating. It never blocks Done or workout saving.
private struct WatchCompletedEffortRatingView: View {
    @EnvironmentObject private var workoutManager: WatchWorkoutManager
    let resultID: UUID
    @State private var savedScore: Int?
    @State private var selectedScore = 5
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(ATHLTHLocalization.choose(
                english: "Workout effort", norwegian: "Anstrengelse"
            ), systemImage: "gauge.with.dots.needle.50percent")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(WatchTheme.planSecondary)

            if let savedScore {
                Text("\(savedScore)/10 · " + ATHLTHLocalization.choose(
                    english: "Saved in Apple Health", norwegian: "Lagret i Apple Helse"
                ))
                .font(.caption)
            } else if saving {
                ProgressView()
            } else {
                Picker(ATHLTHLocalization.choose(
                    english: "Workout effort", norwegian: "Anstrengelse"
                ), selection: $selectedScore) {
                    ForEach(1...10, id: \.self) { score in
                        Text("\(score)/10").tag(score)
                    }
                }
                Button(ATHLTHLocalization.choose(
                    english: "Save rating", norwegian: "Lagre vurdering"
                )) {
                    let score = selectedScore
                    saving = true
                    failed = false
                    Task { @MainActor in
                        do {
                            savedScore = try await workoutManager.saveCompletedWorkoutEffort(score, resultID: resultID)
                        } catch {
                            failed = true
                        }
                        saving = false
                    }
                }
                .font(.caption.weight(.semibold))
                Text(ATHLTHLocalization.choose(
                    english: "Optional · 1 easy, 10 maximum",
                    norwegian: "Valgfritt · 1 lett, 10 maksimalt"
                ))
                .font(.caption2)
                .foregroundStyle(WatchTheme.planSecondary)
                if failed {
                    Text(ATHLTHLocalization.choose(
                        english: "Not saved. Check Health permissions.",
                        norwegian: "Ikke lagret. Sjekk helsetilgang."
                    ))
                    .font(.caption2)
                    .foregroundStyle(WatchTheme.danger)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .watchSurface(radius: 14)
    }
}


/// The only extra Watch surface for a shared recording. The existing pages,
/// controls, metric ordering and display preferences remain unchanged.
struct WatchSharedWorkoutTrack: View {
    let snapshot: WatchSharedWorkoutProgress

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { timeline in
            if timeline.date.timeIntervalSince(snapshot.updatedAt) <= 120,
               snapshot.people.contains(where: { $0.fraction?.isFinite == true }) {
                GeometryReader { geometry in
                    let width = max(0, geometry.size.width - 14)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(WatchTheme.textSecondary.opacity(0.3))
                            .frame(height: 2)
                            .padding(.horizontal, 7)
                        ForEach(Array(snapshot.people.prefix(4).enumerated()), id: \.element.id) { index, person in
                            if let fraction = person.fraction, fraction.isFinite {
                                Text(person.name.prefix(1).uppercased())
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(index == 0 ? Color.black : WatchTheme.textPrimary)
                                    .frame(width: 10, height: 10)
                                    .background(index == 0 ? WatchTheme.premiumGold : WatchTheme.canvas, in: Circle())
                                    .overlay { Circle().strokeBorder(WatchTheme.premiumGold, lineWidth: 0.8) }
                                    .offset(x: 2 + width * CGFloat(min(1, max(0, fraction))),
                                            y: index.isMultiple(of: 2) ? -2.5 : 2.5)
                                    .opacity(person.finished || !person.started || person.updatedAt.map { timeline.date.timeIntervalSince($0) <= 20 } == true ? 1 : 0.5)
                                    .accessibilityLabel(person.name)
                            }
                        }
                    }
                }
                .frame(height: 16)
                .padding(.horizontal, 6)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Shared workout progress", norwegian: "Felles fremdrift"))
                .allowsHitTesting(false)
            }
        }
    }
}
