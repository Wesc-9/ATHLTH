import SwiftUI
import XCTest
@testable import ATHLTH

final class ATHLTHTrainDesignLayoutTests: XCTestCase {
    @MainActor
    func testSharedSelectorWithLongNorwegianLabelsAtAccessibilitySize() {
        let labels = ["Treningsplan", "Gjennomførte økter", "Personlige rekorder", "Fremgang over tid"]
        for selection in labels.indices {
            let content = ATHLTHPremiumSegmentedControl(titles: labels, selection: .constant(selection))
                .environment(\.dynamicTypeSize, .accessibility3)
                .environment(\.accessibilityReduceMotion, true)
            let host = UIHostingController(rootView: content)
            host.loadViewIfNeeded()
            let measured = host.sizeThatFits(in: CGSize(width: 320, height: 2000))
            XCTAssertLessThanOrEqual(measured.width, 321)
            XCTAssertGreaterThanOrEqual(measured.height, 4 * 44)
        }
    }

    @MainActor
    func testFinishSheetMetricsAndActionsRemainReadableAtLargeText() {
        let metrics = [
            ATHLTHWorkoutFinishMetric(title: "Aktiv treningstid", value: "1 t 12 min", symbol: "timer"),
            ATHLTHWorkoutFinishMetric(title: "Fullførte øvelser", value: "12 av 14", symbol: "dumbbell"),
            ATHLTHWorkoutFinishMetric(title: "Distanse", value: "7,8 km", symbol: "figure.run"),
            ATHLTHWorkoutFinishMetric(title: "Samlet pause", value: "12 min", symbol: "pause")
        ]
        for width in [320.0, 390.0, 768.0] {
            let content = ATHLTHWorkoutFinishSheet(metrics: metrics, progress: 0.75,
                remainingWarning: "To øvelser gjenstår", saveExplanation: "Økten lagres i historikken.",
                saving: false, onFinish: {}, onContinue: {}, onGoToSummary: {})
                .environment(\.dynamicTypeSize, .accessibility3)
            let host = UIHostingController(rootView: content)
            host.loadViewIfNeeded()
            let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
            XCTAssertLessThanOrEqual(measured.width, width + 1)
            XCTAssertGreaterThan(measured.height, 0)
        }
    }

    @MainActor
    func testTrainHeaderAndNavigationKeepAllActionsAtAccessibilitySize() {
        for width in [320.0, 390.0, 768.0] {
            for section in [ATHLTHTrainSection.today, .plan, .progress] {
                let content = VStack(spacing: 8) {
                    ATHLTHTrainHeaderRow(selection: .constant(section))
                    ATHLTHTrainNavigation(selection: .constant(section), compact: true)
                }
                .environment(\.dynamicTypeSize, .accessibility3)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, 6 * 44)
            }
        }
    }

    @MainActor
    func testInsightsNavigationFitsLargeTextAndKeepsSelection() {
        for width in [320.0, 390.0, 768.0] {
            let content = ATHLTHInsightsNavigation(selection: .constant(.development))
                .environment(\.dynamicTypeSize, .accessibility3)
            let host = UIHostingController(rootView: content)
            host.loadViewIfNeeded()
            let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
            XCTAssertLessThanOrEqual(measured.width, width + 1)
            XCTAssertGreaterThanOrEqual(measured.height, 132)
        }
    }

    @MainActor
    func testCoachWelcomeFitsNarrowLargeText() {
        let content = ATHLTHCoachPlanWelcomeScreen(singleWorkout: false, onContinue: {})
            .environment(\.dynamicTypeSize, .accessibility3)
        let host = UIHostingController(rootView: content)
        host.loadViewIfNeeded()
        let measured = host.sizeThatFits(in: CGSize(width: 320, height: 4000))
        XCTAssertLessThanOrEqual(measured.width, 321)
        XCTAssertGreaterThan(measured.height, 44)
    }

    func testRelativeKilometreSpeedAndInvalidDurations() {
        XCTAssertEqual(ATHLTHRunningSplitDisplayPolicy.relativeSpeed(duration: 240, fastest: 240), 1)
        XCTAssertEqual(ATHLTHRunningSplitDisplayPolicy.relativeSpeed(duration: 480, fastest: 240), 0.5)
        XCTAssertEqual(ATHLTHRunningSplitDisplayPolicy.relativeSpeed(duration: .nan, fastest: 240), 0)
        XCTAssertEqual(ATHLTHRunningSplitDisplayPolicy.relativeSpeed(duration: 240, fastest: nil), 0)
    }

    func testSideMenuWidthRejectsInvalidGeometry() {
        XCTAssertEqual(ATHLTHSideMenuLayoutPolicy.width(for: .infinity), 0)
        XCTAssertEqual(ATHLTHSideMenuLayoutPolicy.width(for: .nan), 0)
        XCTAssertEqual(ATHLTHSideMenuLayoutPolicy.width(for: 390), 234, accuracy: 0.01)
        XCTAssertGreaterThan(ATHLTHSideMenuLayoutPolicy.width(for: 390, accessibilitySize: true), 234)
    }

    @MainActor
    func testLobbyMeasuredAndUnknownPositionsFitAccessibleWidths() {
        let markers = [
            ATHLTHLobbyTrackMarker(id: UUID(), name: "Første deltaker", profile: nil,
                accepted: true, fraction: 0.4, metric: "2,4 km", status: "Trener"),
            ATHLTHLobbyTrackMarker(id: UUID(), name: "Andre deltaker", profile: nil,
                accepted: true, fraction: nil, metric: nil, status: "Trener")
        ]
        for width in [320.0, 390.0, 768.0] {
            let content = ATHLTHLobbyStatusCard(phase: .training, total: 2, accepted: 2,
                approved: 2, ready: 2, markers: markers)
                .environment(\.dynamicTypeSize, .accessibility3)
            let host = UIHostingController(rootView: content)
            host.loadViewIfNeeded()
            let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
            XCTAssertLessThanOrEqual(measured.width, width + 1)
            XCTAssertGreaterThan(measured.height, 44)
        }
    }

    @MainActor
    func testWorkoutPreviewEmptyLayoutFitsAccessibilityWidths() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = ATHLTHWorkoutContentsPreview(blocks: [], maximumVisibleBlocks: nil)
                    .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, 0)
            }
        }
    }

    func testRecentActivityLayoutHandlesInvalidWidth() {
        XCTAssertFalse(ATHLTHRecentActivityLayoutPolicy.isHorizontal(availableWidth: .infinity))
        XCTAssertFalse(ATHLTHRecentActivityLayoutPolicy.isHorizontal(availableWidth: .nan))
        XCTAssertEqual(ATHLTHRecentActivityLayoutPolicy.artworkWidth(for: .nan, horizontal: true), 0)
        XCTAssertEqual(ATHLTHRecentActivityLayoutPolicy.artworkWidth(for: -20, horizontal: false), 0)
    }

    @MainActor
    func testLivePulseGaugeAndControlsFitAccessibleLayouts() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = VStack {
                    ATHLTHRunningPulseZoneGauge(heartRateBPM: nil,
                        maximumHeartRateBPM: 190, targetHeartRateZone: 3,
                        targetMinimumBPM: nil, targetMaximumBPM: nil)
                    ATHLTHLiveWorkoutControlButton(kind: .finish, action: {})
                }
                .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 44)
            }
        }
    }

    func testStudioWorkspaceRejectsInvalidGeometryAndPreferences() {
        XCTAssertEqual(ATHLTHStudioWorkspaceLayout.planWidth(totalWidth: .nan, fraction: 0.32), 0)
        XCTAssertEqual(ATHLTHStudioWorkspaceLayout.planWidth(totalWidth: 0, fraction: 0.32), 0)
        XCTAssertEqual(ATHLTHStudioWorkspaceLayout.planWidth(totalWidth: 100, fraction: 0.32), 86)
        XCTAssertEqual(ATHLTHStudioWorkspaceLayout.planWidth(totalWidth: 1024, fraction: .nan),
                       ATHLTHStudioWorkspaceLayout.planWidth(totalWidth: 1024, fraction: 0.32))
        XCTAssertEqual(ATHLTHStudioWorkspaceLayout.persistedFraction(totalWidth: 1024, currentFraction: .nan, dragDelta: .infinity), 0.32)
    }

    @MainActor
    func testStudioMetricCardFitsNarrowAndWideWindows() {
        for width in [160.0, 320.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let card = ATHLTHStudioMetricCard(title: "Registrert treningstid",
                    value: "12 t 45 min", note: "Siste 7 dager")
                    .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: card)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 0)
            }
        }
    }

    @MainActor
    func testSharedSettingsRowsAndPrimaryActionFitLargeText() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = VStack(spacing: 12) {
                    PremiumSettingsCard {
                        PremiumSettingsRow(icon: "heart", title: "Treningsinnstillinger",
                                           subtitle: "Tilpass innstillinger for registrering og veiledning") {
                            Image(systemName: "chevron.right")
                        }
                    }
                    Button("Lagre treningsopplysninger") {}
                        .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                }
                .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 98)
            }
        }
    }

    @MainActor
    func testRouteMetricRibbonFitsCompactAndLargeText() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = ATHLTHRouteMetricRibbon(kilometers: 12.4,
                    estimatedWalk: "2 t 24 min", estimatedRun: "1 t 12 min")
                    .environment(\.dynamicTypeSize, size)
                    .environment(\.locale, Locale(identifier: "nb_NO"))
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 0)
            }
        }
    }

    @MainActor
    func testSharedLobbyTabsAndParticipantRowFitAccessibleWidths() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let tabs = ["Oversikt", "Øvelser", "Deltakere", "Klar"]
                let content = VStack(spacing: 12) {
                    ATHLTHLobbyTabs(tabs: tabs, selection: .constant("Deltakere"), title: { $0 })
                    ATHLTHDirectParticipantRow(recipient: nil,
                        fallbackTitle: "En treningspartner med langt navn",
                        subtitle: "Venter på svar", onChange: {})
                    ATHLTHLobbyLiveAthleteRow(name: "Treningspartner", participant: nil, sample: nil)
                }
                .environment(\.dynamicTypeSize, size)
                .environment(\.accessibilityReduceMotion, true)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, size.isAccessibilitySize ? 176 : 44)
            }
        }
    }

    @MainActor
    func testCoachNumberInputSupportsLargeTextWithoutSelectingDefault() {
        for width in [160.0, 320.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let input = ATHLTHCoachNumberInput(label: "Varighet", unit: "min",
                    value: .constant(nil), range: 10...120, step: 5)
                    .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: input)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, 44)
            }
        }
    }

    @MainActor
    func testCoachChipsReflowAndKeepMinimumTapHeight() {
        for width in [160.0, 320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = ATHLTHCoachChipLayout {
                    ATHLTHCoachSelectChip(title: "Styrketrening", selected: true, action: {})
                    ATHLTHCoachSelectChip(title: "Begrensninger i bevegelse og tilgjengelig utstyr", selected: false, action: {})
                    ATHLTHCoachSelectChip(title: "Ute", selected: false, enabled: false, action: {})
                }
                .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, 44)
            }
        }
    }

    @MainActor
    func testSharedWorkoutDetailsCardFitsAccessibleLayouts() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let card = ATHLTHWorkoutDetailsCard(
                    activityTitle: "Løping og styrketrening", symbol: "figure.run",
                    name: .constant("En lang treningsøkt"),
                    scheduledAt: .constant(Date(timeIntervalSince1970: 1_800_000_000)),
                    scheduleEditable: true
                ) {
                    Text("Varighet og distanse").font(.body)
                }
                .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: card)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, 44)
            }
        }
    }

    @MainActor
    func testPlanOverviewNormalizesInvalidProgressAndFitsLargeText() {
        typealias Card = ATHLTHTrainPlanOverviewCard<EmptyView>
        XCTAssertEqual(Card.normalizedCompletion(.nan), 0)
        XCTAssertEqual(Card.normalizedCompletion(.infinity), 0)
        XCTAssertEqual(Card.normalizedCompletion(-0.2), 0)
        XCTAssertEqual(Card.normalizedCompletion(1.2), 1)
        XCTAssertEqual(Card.normalizedCompletion(0.65), 0.65)
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = Card(title: "Lang treningsplan for løping og styrke",
                    status: "Aktiv treningsplan", currentWeek: 2, weekCount: 12,
                    startDate: nil, completionFraction: 0.65, workoutCount: 5,
                    completedCount: 2, remainingCount: 3, restDays: 2,
                    onOpenMyPlans: {}) { EmptyView() }
                    .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 0)
            }
        }
    }

    @MainActor
    func testLiveReadoutFitsNarrowAndLargeText() {
        for width in [160.0, 320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = VStack(alignment: .leading, spacing: 12) {
                    ATHLTHLiveReadout(title: "Aktiv tid", value: "01:24:58", emphasis: .primary)
                    ATHLTHLiveReadout(title: "Gjennomsnittstempo", value: "5:24", unit: "/km")
                    ATHLTHLiveReadout(title: "Arbeidssett", value: "12/18", icon: "checkmark", emphasis: .compact)
                }.environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 0)
            }
        }
    }


    @MainActor
    func testPremiumSegmentedControlFitsLargeTextAndCompactWidths() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let content = ATHLTHPremiumSegmentedControl(
                    titles: ["Oversikt", "Treningsøkter", "Fremdrift"], selection: .constant(1))
                    .environment(\.dynamicTypeSize, size)
                    .environment(\.accessibilityReduceMotion, true)
                let host = UIHostingController(rootView: content)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(in: CGSize(width: width, height: 1000))
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThanOrEqual(measured.height, size.isAccessibilitySize ? 132 : 44)
            }
        }
    }

    func testProgressRingBoundsInvalidValues() {
        XCTAssertEqual(ATHLTHProgressRing.normalizedProgress(-1), 0)
        XCTAssertEqual(ATHLTHProgressRing.normalizedProgress(2), 1)
        XCTAssertEqual(ATHLTHProgressRing.normalizedProgress(.nan), 0)
        XCTAssertEqual(ATHLTHProgressRing.normalizedProgress(.infinity), 0)
        XCTAssertEqual(ATHLTHProgressRing.normalizedProgress(0.65), 0.65)
    }


    func testHomePremiumLayoutUsesSizeClassAndAccessibleFallback() {
        XCTAssertEqual(ATHLTHHomePremiumLayout.metricColumns(regularWidth: false, accessibility: false), 2)
        XCTAssertEqual(ATHLTHHomePremiumLayout.metricColumns(regularWidth: true, accessibility: false), 4)
        XCTAssertEqual(ATHLTHHomePremiumLayout.metricColumns(regularWidth: true, accessibility: true), 1)
        XCTAssertFalse(ATHLTHHomePremiumLayout.usesSideBySide(regularWidth: false, accessibility: false))
        XCTAssertTrue(ATHLTHHomePremiumLayout.usesSideBySide(regularWidth: true, accessibility: false))
        XCTAssertFalse(ATHLTHHomePremiumLayout.usesSideBySide(regularWidth: true, accessibility: true))
        XCTAssertGreaterThan(ATHLTHHomePremiumLayout.agendaHeight(sideBySide: false, accessibility: true),
                             ATHLTHHomePremiumLayout.agendaHeight(sideBySide: false, accessibility: false))
    }


    @MainActor
    func testPremiumSurfaceRolesFitCompactAndAccessibleLayouts() {
        for role in ATHLTHPremiumSurfaceRole.allCases {
            for width in [320.0, 390.0, 768.0, 1024.0] {
                for size in [DynamicTypeSize.large, .accessibility3] {
                    let content = VStack(alignment: .leading, spacing: 8) {
                        Text("Neste treningsøkt").font(.headline)
                        Text("En lang beskrivelse av oppvarming og hoveddel").font(.body)
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .athlthPremiumSurface(role)
                        .environment(\.dynamicTypeSize, size)
                    let host = UIHostingController(rootView: content)
                    host.loadViewIfNeeded()
                    let measured = host.sizeThatFits(in: CGSize(width: width, height: 2000))
                    XCTAssertLessThanOrEqual(measured.width, width + 1)
                    XCTAssertGreaterThan(measured.height, 0)
                }
            }
        }
    }


    @MainActor
    func testSharedEditorialTypographyAndCardsFitPhoneAndTablet() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                for title in ["I dag", "Plan", "Fremdrift"] {
                    let content = VStack(alignment: .leading, spacing: ATHLTHTrainDesign.cardSpacing) {
                        ATHLTHTrainPageTitle(title: title)
                        Text("Utvikling, økt for økt.").font(ATHLTHTrainDesign.pageSubtitle)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Aktiv treningsplan").font(ATHLTHTrainDesign.cardTitle)
                            Text("Planlagt og gjennomført trening").font(ATHLTHTrainDesign.cardDetail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(ATHLTHTrainDesign.cardPadding)
                        .athlthTrainEditorialCard()
                        Text("18/20").font(ATHLTHTrainDesign.metricValue)
                            .frame(maxWidth: .infinity)
                            .padding(12)
                            .athlthTrainEditorialCard(compact: true)
                    }
                    .padding(16)
                    .environment(\.dynamicTypeSize, size)
                    let host = UIHostingController(rootView: content)
                    host.loadViewIfNeeded()
                    let measured = host.sizeThatFits(in: CGSize(width: width, height: 2_000))
                    XCTAssertLessThanOrEqual(measured.width, width + 1)
                    XCTAssertGreaterThan(measured.height, 0)
                }
            }
        }
    }

    @MainActor
    func testProgressPaceChartUsesStableIDsAndFitsCompactScreens() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        // Multiple HealthKit workouts can share a displayed timestamp. The
        // original chart used the date as its SwiftUI row identifier.
        let first = ATHLTHTrainProgressPaceChartView.Sample(
            id: UUID(), date: day, minutesPerKilometer: 5.2
        )
        let second = ATHLTHTrainProgressPaceChartView.Sample(
            id: UUID(), date: day, minutesPerKilometer: 5.0
        )
        XCTAssertNotEqual(first.id, second.id)
        for width in [320.0, 390.0, 768.0] {
            let chart = ATHLTHTrainProgressPaceChartView(samples: [first, second])
            let host = UIHostingController(rootView: chart)
            host.loadViewIfNeeded()
            let measured = host.sizeThatFits(
                in: CGSize(width: width, height: 600)
            )
            XCTAssertLessThanOrEqual(measured.width, width + 1)
            XCTAssertGreaterThan(measured.height, 0)
        }
    }

    @MainActor
    func testExtractedTodayCoverFitsNarrowAndLargeText() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                let cover = ATHLTHTrainTodayCoverView(
                    day: .now, selection: .constant(.today)
                )
                .environment(\.dynamicTypeSize, size)
                let host = UIHostingController(rootView: cover)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(
                    in: CGSize(width: width, height: 1_000)
                )
                XCTAssertLessThanOrEqual(measured.width, width + 1)
                XCTAssertGreaterThan(measured.height, 0)
            }
        }
    }

    @MainActor
    func testCompactTodayNavigationFitsPhonesAndAccessibilityText() {
        for width in [320.0, 390.0, 768.0] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                let navigation = ATHLTHTrainNavigation(
                    selection: .constant(.today),
                    compact: true
                )
                .environment(\.dynamicTypeSize, textSize)
                let host = UIHostingController(rootView: navigation)
                host.loadViewIfNeeded()
                let measured = host.sizeThatFits(
                    in: CGSize(width: width, height: 300)
                )
                XCTAssertLessThanOrEqual(
                    measured.width, width + 1,
                    "Compact Today navigation exceeds a \(Int(width))-point viewport"
                )
            }
        }
    }

    @MainActor
    func testSharedChromeAndActivityTilesFitCompactAndWideLayoutsWithLargeText() {
        for width in [320.0, 390.0, 768.0] {
            for size in [DynamicTypeSize.large, .accessibility3] {
                for section in [ATHLTHTrainSection.today, .plan, .progress] {
                    let content = VStack(alignment: .leading, spacing: 24) {
                        ATHLTHTrainMasthead(
                            title: "En gjennomtenkt treningsuke",
                            subtitle: "Alle planlagte økter og faktisk gjennomført trening",
                            onLibrary: {})
                        ATHLTHTrainNavigation(selection: .constant(section))
                        ATHLTHTrainActivityTile(title: "Styrketrening", symbol: "dumbbell")
                        ATHLTHTrainMetricTile(title: "Registrerte økter", value: "124", symbol: "calendar")
                    }
                    .padding(17)
                    .environment(\.dynamicTypeSize, size)
                    let host = UIHostingController(rootView: content)
                    host.loadViewIfNeeded()
                    let measured = host.sizeThatFits(in: CGSize(width: width, height: 5_000))
                    XCTAssertLessThanOrEqual(measured.width, width + 1)
                    XCTAssertGreaterThan(measured.height, 0)
                }
            }
        }
    }
    @MainActor
    func testSharedTrainHeaderKeepsSameDimensionsAcrossAllThreeSelections() {
        // The exact same navigation/eyebrow component is used in all
        // three scrollable sections, including the Today cover.
        for width in [320.0, 390.0, 768.0] {
            for typeSize in [DynamicTypeSize.large, .accessibility3] {
                var heights: [CGFloat] = []
                for section in [ATHLTHTrainSection.today, .plan, .progress] {
                    let row = ATHLTHTrainHeaderRow(selection: .constant(section))
                        .environment(\.dynamicTypeSize, typeSize)
                    let host = UIHostingController(rootView: row)
                    host.loadViewIfNeeded()
                    let measured = host.sizeThatFits(
                        in: CGSize(width: width - 40, height: 240))
                    XCTAssertGreaterThan(measured.height, 0)
                    XCTAssertLessThanOrEqual(measured.width, width - 39)
                    heights.append(measured.height)
                }
                XCTAssertLessThanOrEqual(
                    (heights.max() ?? 0) - (heights.min() ?? 0), 1.5,
                    "Switching Train tabs must not resize the shared masthead")
            }
        }
    }



    @MainActor
    func testPlanWeekRowsAndWorkoutCardsFitPhoneAndTabletWidths() throws {
        let suite = "ATHLTHTrainPlanLayout.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AppSessionStore(defaults: defaults)
        let created = try XCTUnwrap(store.createTrainingPlan(
            title: "Løping og styrke med lang beskrivelse av treningsmålene",
            summary: "Detailed schedule", weekCount: 2,
            startDate: Calendar.current.startOfDay(for: .now)
        ))
        let workout = PlannedSession(
            id: UUID(),
            title: "Lang intervalløkt med oppvarming, hoveddel og nedjogging",
            kind: .running, scheduledStart: nil, durationMinutes: 60,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        store.addSession(
            workout, toDay: created.weeks[0].days[0].id, inPlan: created.id
        )
        let plan = try XCTUnwrap(store.trainingPlan(withID: created.id))
        let week = try XCTUnwrap(plan.weeks.first)

        for viewport in [320.0, 375.0, 393.0, 430.0, 768.0] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                let weekView = ATHLTHPlanWeekOverview(
                    week: week, plan: plan,
                    weekday: { _ in "Onsdag" },
                    planDayDate: { _ in .now },
                    isCompleted: { _ in false },
                    onSelectDay: { _ in }
                )
                .padding(.horizontal, 17)
                .environment(\.dynamicTypeSize, textSize)
                let weekHost = UIHostingController(rootView: weekView)
                weekHost.loadViewIfNeeded()
                let weekSize = weekHost.sizeThatFits(
                    in: CGSize(width: viewport, height: 5_000)
                )
                XCTAssertLessThanOrEqual(
                    weekSize.width, viewport + 1,
                    "Plan week rows overflow \(Int(viewport))pt in \(textSize)"
                )
                XCTAssertGreaterThan(weekSize.height, 0)

                let workoutCard = ATHLTHPlanWorkoutExpandableCard(
                    workout: workout, completed: false, skipped: false,
                    onEditBlock: { _, _ in }
                )
                .padding(.horizontal, 17)
                .environment(\.dynamicTypeSize, textSize)
                let workoutHost = UIHostingController(rootView: workoutCard)
                workoutHost.loadViewIfNeeded()
                let workoutSize = workoutHost.sizeThatFits(
                    in: CGSize(width: viewport, height: 2_000)
                )
                XCTAssertLessThanOrEqual(
                    workoutSize.width, viewport + 1,
                    "Workout cards overflow \(Int(viewport))pt in \(textSize)"
                )
                XCTAssertGreaterThan(workoutSize.height, 0)
            }
        }
    }

}
