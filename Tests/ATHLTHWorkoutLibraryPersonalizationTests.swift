import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHWorkoutLibraryPersonalizationTests: XCTestCase {
    func testFirstAddOffersPersonalTargetsInSimpleAndAdvanced() {
        XCTAssertTrue(ATHLTHWorkoutFirstUsePolicy.asksForTargets(
            advanced: false, hasPersonalCopy: false))
        XCTAssertFalse(ATHLTHWorkoutFirstUsePolicy.asksForTargets(
            advanced: false, hasPersonalCopy: true))
        XCTAssertTrue(ATHLTHWorkoutFirstUsePolicy.asksForTargets(
            advanced: true, hasPersonalCopy: false))
        XCTAssertFalse(ATHLTHWorkoutFirstUsePolicy.asksForTargets(
            advanced: true, hasPersonalCopy: true))
    }

    func testCatalogCopyStartsWithBlankTargetsAndPreservesStructure() {
        let original = WorkoutTemplateBlock(
            sequence: 1,
            kind: .run,
            title: "Intervall",
            exerciseSlug: nil,
            distanceMeters: nil,
            repetitions: nil,
            durationSeconds: 240,
            targetWeightKilograms: 50,
            loadNote: "Personal load",
            notes: "Four minutes of work",
            phase: .main,
            targetPaceSecondsPerKilometer: 285,
            targetHeartRateZone: 4
        )
        var withIncline = original
        withIncline.treadmillInclinePercent = 3
        withIncline.targetPaceMaxSecondsPerKilometer = 310
        withIncline.targetEffortRPE = 8
        let result = ATHLTHWorkoutLibraryPersonalization.blankTargets([withIncline])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].durationSeconds, 240)
        XCTAssertEqual(result[0].title, original.title)
        XCTAssertEqual(result[0].phase, .main)
        XCTAssertEqual(result[0].notes, original.notes)
        XCTAssertNil(result[0].targetPaceSecondsPerKilometer)
        XCTAssertNil(result[0].targetPaceMaxSecondsPerKilometer)
        // Reset the personal grade but retain the distinct incline
        // treadmill identity when migrating a legacy recipe.
        XCTAssertEqual(result[0].treadmillInclinePercent, 0)
        XCTAssertEqual(result[0].isIndoor, true)
        XCTAssertEqual(result[0].exerciseSlug, ATHLTHIntervalCardioExercise.inclineRun.slug)
        XCTAssertTrue(ATHLTHRunningLibraryExerciseAdapter.supportsIncline(result[0]))
        // An authored HR zone is part of the prescription, not a
        // personal pace estimate to discard when the workout is copied.
        XCTAssertEqual(result[0].targetHeartRateZone, 4)
        XCTAssertNil(result[0].targetWeightKilograms)
        XCTAssertEqual(result[0].targetEffortRPE, 8)
        XCTAssertEqual(result[0].loadNote, "Personal load")
        XCTAssertEqual(withIncline.targetPaceSecondsPerKilometer, 285)
    }

    func testStrengthPrescriptionSurvivesPersonalTargetReset() {
        var source = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Biceps curl",
            exerciseSlug: "biceps-curl", distanceMeters: nil, repetitions: 10,
            durationSeconds: nil, targetWeightKilograms: 25,
            loadNote: "Personal load", notes: "Keep 2 reps in reserve",
            phase: .main
        )
        source.setCount = 3
        source.restBetweenSetsSeconds = 75

        let result = ATHLTHWorkoutLibraryPersonalization.blankTargets([source])

        XCTAssertNil(result[0].targetWeightKilograms)
        XCTAssertEqual(result[0].loadNote, "Personal load")
        XCTAssertEqual(result[0].setCount, 3)
        XCTAssertEqual(result[0].repetitions, 10)
        XCTAssertEqual(result[0].restBetweenSetsSeconds, 75)
        XCTAssertEqual(result[0].notes, source.notes)
        XCTAssertEqual(source.targetWeightKilograms, 25)
    }

    func testRunningStockTargetsAreClearedWithoutMutatingSource() throws {
        var original = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4x4 intervaller", "4x4 intervals"].contains(ATHLTHWorkoutSearch.normalized($0.title))
            })
        original.blocks[0].work.intensity = RunningIntensityTarget(
            kind: .pace,
            paceMinSecondsPerKilometer: 330,
            paceMaxSecondsPerKilometer: 345,
            heartRateZone: nil,
            rpe: nil
        )
        original.blocks[0].work.treadmillInclinePercent = 4
        let result = ATHLTHRunningLibraryDefaults.unpersonalized(original)
        XCTAssertEqual(result.blocks.count, original.blocks.count)
        XCTAssertEqual(result.blocks[0].work.durationSeconds,
                       original.blocks[0].work.durationSeconds)
        XCTAssertNil(result.blocks[0].work.intensity.paceMinSecondsPerKilometer)
        XCTAssertNil(result.blocks[0].work.intensity.paceMaxSecondsPerKilometer)
        XCTAssertNil(result.blocks[0].work.treadmillInclinePercent)
        XCTAssertEqual(result.blocks[0].work.intensity.kind, .none)
        XCTAssertEqual(original.blocks[0].work.intensity.kind, .pace)
        XCTAssertEqual(original.blocks[0].work.treadmillInclinePercent, 4)
    }

    func testBuiltInRunningCopyRetainsExplicitZoneButClearsPersonalPace() throws {
        var original = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4x4 intervaller", "4x4 intervals"].contains(ATHLTHWorkoutSearch.normalized($0.title))
            }
        )
        original.blocks[0].work.intensity = RunningIntensityTarget(
            kind: .heartRateZone,
            paceMinSecondsPerKilometer: 285,
            paceMaxSecondsPerKilometer: 310,
            heartRateZone: 5,
            rpe: nil
        )
        let result = ATHLTHRunningLibraryDefaults.unpersonalized(original)
        XCTAssertEqual(result.blocks[0].work.intensity.kind, .heartRateZone)
        XCTAssertEqual(result.blocks[0].work.intensity.heartRateZone, 5)
        XCTAssertNil(result.blocks[0].work.intensity.paceMinSecondsPerKilometer)
        XCTAssertNil(result.blocks[0].work.intensity.paceMaxSecondsPerKilometer)
    }

    func testFourByFourPrivatePaceIsFourteenKilometersPerHourWithoutChangingRecovery() throws {
        let source = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4x4 intervaller", "4x4 intervals"].contains(ATHLTHWorkoutSearch.normalized($0.title))
            }
        )
        let original = ATHLTHRunningLibraryDefaults.unpersonalized(source)
        XCTAssertEqual(ATHLTHRunningPrivateSpeedPolicy.workCount(in: original), 4)
        let edited = ATHLTHRunningPrivateSpeedPolicy.applying(
            kilometersPerHour: 14, to: original
        )
        for block in edited.blocks where block.kind == .work {
            XCTAssertEqual(block.work.intensity.paceMinSecondsPerKilometer ?? 0,
                           3600 / 14, accuracy: 0.001)
            XCTAssertEqual(block.work.intensity.paceMaxSecondsPerKilometer ?? 0,
                           3600 / 14, accuracy: 0.001)
            XCTAssertNil(block.recovery?.intensity.paceMinSecondsPerKilometer)
        }
        XCTAssertEqual(original, ATHLTHRunningLibraryDefaults.unpersonalized(source))
        XCTAssertTrue(original.blocks.allSatisfy {
            $0.kind != .work ||
            $0.work.intensity.paceMinSecondsPerKilometer == nil
        })
    }

    func testPrivateRunningWorkoutSavedByAccountAndNeverChangesLibrarySource() throws {
        let suite = "athlth.private-running-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let source = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4x4 intervaller", "4x4 intervals"].contains(ATHLTHWorkoutSearch.normalized($0.title))
            }
        )
        let user = UUID()
        let edited = ATHLTHRunningPrivateSpeedPolicy.applying(
            kilometersPerHour: 14, to: ATHLTHRunningLibraryDefaults.unpersonalized(source)
        )
        XCTAssertTrue(ATHLTHRunningPrivateWorkoutStore.save(
            userID: user, source: source, customized: edited, defaults: defaults
        ))
        let restored = try XCTUnwrap(ATHLTHRunningPrivateWorkoutStore.load(
            userID: user, source: source, defaults: defaults
        ))
        XCTAssertEqual(restored.sharedSourceWorkoutID, source.id)
        XCTAssertEqual(restored.title, source.title)
        XCTAssertFalse(restored.isBuiltIn)
        XCTAssertEqual(ATHLTHRunningPrivateSpeedPolicy.workCount(in: restored), 4)
        XCTAssertNil(ATHLTHRunningPrivateWorkoutStore.load(
            userID: UUID(), source: source, defaults: defaults
        ))
        ATHLTHRunningPrivateWorkoutStore.reset(
            userID: user, sourceID: source.id, defaults: defaults
        )
        XCTAssertNil(ATHLTHRunningPrivateWorkoutStore.load(
            userID: user, source: source, defaults: defaults
        ))
        XCTAssertTrue(source.isBuiltIn)
    }

    func testPrivateRunningLaunchSettingsNeverEnterEncodedSharedWorkout() throws {
        let source = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4x4 intervaller", "4x4 intervals"].contains(ATHLTHWorkoutSearch.normalized($0.title))
            }
        )
        var payload = ATHLTHRunningLibraryDefaults.unpersonalized(source)
        var coach = WatchAudioCoachConfiguration.disabled
        coach.enabled = true
        payload.launchAudioCoachConfiguration = coach
        payload.launchSpotifyAutoplayOnStart = true
        payload.launchStepSongs = [
            1: ATHLTHSpotifyIntervalTrack(
                id: String(repeating: "a", count: 22),
                title: "My song", artist: "Private",
                durationMilliseconds: 180_000
            )
        ]
        let encoded = try JSONEncoder().encode(payload)
        let json = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertFalse(json.contains("launchAudioCoachConfiguration"))
        XCTAssertFalse(json.contains("launchStepSongs"))
        XCTAssertFalse(json.contains("My song"))
        let decoded = try JSONDecoder().decode(RunningWorkoutTemplate.self, from: encoded)
        XCTAssertNil(decoded.launchAudioCoachConfiguration)
        XCTAssertNil(decoded.launchStepSongs)
        XCTAssertTrue(source.isBuiltIn)
    }

    func testSavedPersonalRunningCopyUsesOriginalLibraryIdentity() throws {
        let source = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4x4 intervaller", "4x4 intervals"].contains(ATHLTHWorkoutSearch.normalized($0.title))
            })
        let store = RunningWorkoutLibraryStore()
        let draft = store.duplicate(source)
        XCTAssertFalse(draft.isBuiltIn)
        XCTAssertEqual(draft.sharedSourceWorkoutID, source.id)
        // Duplicating opens an editable draft; an unchanged copy must not
        // silently appear in Mine or hide the immutable library original.
        XCTAssertNil(store.savedCopy(for: source))
        XCTAssertFalse(store.allTemplates.contains(where: { $0.id == draft.id }))
        XCTAssertEqual(store.allTemplates.first(where: { $0.id == source.id })?.id,
                       source.id)
    }

    func testPrivatePaceSurvivesAChangeOfAppLanguage() throws {
        let suite = "athlth.private-language-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func fourByFour(norwegian: Bool) throws -> RunningWorkoutTemplate {
            try XCTUnwrap(RunningWorkoutLibraryStore.library(norwegian: norwegian).first {
                ATHLTHWorkoutSearch.normalized($0.title).hasPrefix("4x4")
            })
        }
        let norwegian = try fourByFour(norwegian: true)
        let english = try fourByFour(norwegian: false)
        XCTAssertEqual(norwegian.id, english.id)
        XCTAssertNotEqual(norwegian.title, english.title)
        let user = UUID()
        XCTAssertTrue(ATHLTHRunningPrivateWorkoutStore.save(
            userID: user, source: norwegian,
            customized: ATHLTHRunningPrivateSpeedPolicy.applying(kilometersPerHour: 14, to: norwegian),
            defaults: defaults))
        let restored = try XCTUnwrap(ATHLTHRunningPrivateWorkoutStore.load(
            userID: user, source: english, defaults: defaults))
        XCTAssertEqual(restored.title, english.title)
        XCTAssertEqual(restored.blocks.map(\.title), english.blocks.map(\.title))
        let work = try XCTUnwrap(restored.blocks.first { $0.kind == .work })
        XCTAssertEqual(work.work.intensity.paceMinSecondsPerKilometer ?? 0, 3600 / 14, accuracy: 0.001)
        XCTAssertTrue(RunningWorkoutLibraryStore.isBuiltInName(norwegian.title))
        XCTAssertTrue(RunningWorkoutLibraryStore.isBuiltInName(english.title))
        XCTAssertFalse(RunningWorkoutLibraryStore.isBuiltInName("My own workout"))
    }
}
