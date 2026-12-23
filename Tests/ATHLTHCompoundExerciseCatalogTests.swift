import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHCompoundExerciseCatalogTests: XCTestCase {
    @MainActor
    func testLibraryPreviewOnlyUsesFirstEffort() {
        let recipe = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        let preview = ATHLTHCompoundArtwork.previewRoles(in: recipe)
        XCTAssertEqual(preview.count, 1)
        XCTAssertEqual(preview.first?.kind, .run)
        XCTAssertEqual(preview.first?.isRestOrActiveRecovery, false)
        XCTAssertTrue(ATHLTHCompoundArtwork.previewRoles(in: []).isEmpty)
    }

    func testCompoundLibraryDifficultyIsGuidanceWithoutChangingRecipe() {
        let blocks = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        func item(_ category: ATHLTHCompoundExercise.Category, personal: Bool = false,
                  family: String = "test") -> ATHLTHCompoundExercise {
            ATHLTHCompoundExercise(id: "test", title: "Test", category: category,
                blocks: blocks, sourceIDs: [], isPersonal: personal,
                familyID: family, protocolID: "test")
        }
        let hard = item(.intervals, family: "athlth:running:interval:4x4")
        XCTAssertEqual(hard.libraryDifficulty, .advanced)
        XCTAssertEqual(item(.threshold).libraryDifficulty, .intermediateToAdvanced)
        XCTAssertEqual(item(.running).libraryDifficulty, .adaptive)
        XCTAssertEqual(item(.intervals, personal: true).libraryDifficulty, .adaptive)
        XCTAssertFalse(hard.libraryDifficultyTitle.isEmpty)
        XCTAssertFalse(hard.detail.isEmpty)
        XCTAssertEqual(hard.blocks, blocks)
    }

    func testTwentyTenPresetUsesEightTwentySecondEffortsAndTenSecondWalkingRecoveries() throws {
        let blocks = ATHLTHRunningExercisePreset.twentyTen.blocks(in: .main)
        let efforts = blocks.filter { !$0.isRestOrActiveRecovery }
        let rests = blocks.filter(\.isRestOrActiveRecovery)
        XCTAssertEqual(efforts.count, 8)
        XCTAssertEqual(rests.count, 8)
        XCTAssertTrue(efforts.allSatisfy {
            $0.kind == .run && $0.cardioActivity == .running && $0.durationSeconds == 20
        })
        XCTAssertTrue(rests.allSatisfy {
            $0.isActiveRecovery && $0.cardioActivity == .walking && $0.durationSeconds == 10
        })
        let id = try XCTUnwrap(blocks.first?.groupID)
        let summary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: blocks))
        XCTAssertEqual(summary.rounds, 8)
        XCTAssertEqual(summary.exactSeconds, 240)
        let catalog = ATHLTHCompoundExerciseCatalog.build(running: [], workoutCatalog: [], saved: [])
        let entry = try XCTUnwrap(catalog.first { $0.title == ATHLTHRunningExercisePreset.twentyTen.title })
        XCTAssertEqual(entry.category, .intervals)
        XCTAssertFalse(entry.isPersonal)
        XCTAssertTrue(entry.isRunning)
        XCTAssertEqual(entry.blocksForReuse().expandedForExecution().count, 16)
        XCTAssertEqual(ATHLTHCompoundExerciseCatalog.protocolSignature(entry.blocks),
                       ATHLTHCompoundExerciseCatalog.protocolSignature(blocks))
    }

    func testTwentyTwentyVariantsUseActualEffortsAndSetRecoveryWithoutChangingIdentity() {
        func recipe(_ sets: Int, _ reps: Int, pause: Double, id: String, personal: Bool = false) -> ATHLTHCompoundExercise {
            var blocks: [WorkoutTemplateBlock] = []
            for set in 0..<sets {
                for rep in 0..<reps {
                    blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .run,
                        title: "Effort", exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                        durationSeconds: 20, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main))
                    if rep < reps - 1 || set < sets - 1 {
                        blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .rest,
                            title: "Recovery", exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                            durationSeconds: rep == reps - 1 ? pause : 20,
                            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .recovery))
                    }
                }
            }
            return ATHLTHCompoundExercise(id: id, title: "20/20-intervaller", category: .intervals,
                blocks: blocks, sourceIDs: [UUID()], isPersonal: personal,
                familyID: id, protocolID: id)
        }
        let short = recipe(1, 10, pause: 180, id: "short")
        let long = recipe(3, 15, pause: 180, id: "long")
        let alternate = recipe(3, 15, pause: 120, id: "alternate")
        let personal = recipe(1, 12, pause: 180, id: "private", personal: true)
        let items = [short, long, alternate, personal]
        let named = ATHLTHCompoundExerciseCatalog.namingTwentyTwentyVariants(items)
        XCTAssertEqual(Set(named.map(\.title)).count, items.count)
        XCTAssertTrue(named[0].title.contains("10"))
        XCTAssertTrue(named[1].title.contains("3 × 15"))
        XCTAssertTrue(named[1].title.contains("3 min"))
        XCTAssertTrue(named[2].title.contains("2 min"))
        XCTAssertEqual(named[3].title, personal.title)
        for (original, renamed) in zip(items, named) {
            XCTAssertEqual(original.id, renamed.id)
            XCTAssertEqual(original.protocolID, renamed.protocolID)
            XCTAssertEqual(original.familyID, renamed.familyID)
            XCTAssertEqual(original.sourceIDs, renamed.sourceIDs)
            XCTAssertEqual(original.blocks, renamed.blocks)
        }
    }

    func testBundledTwentyTwentyRecipesHaveDistinctNames() {
        let entries = ATHLTHCompoundExerciseCatalog.bundled.filter { $0.title.contains("20/20") }
        XCTAssertFalse(entries.isEmpty)
        XCTAssertEqual(Set(entries.map(\.title)).count, entries.count)
        XCTAssertTrue(entries.contains { $0.title.contains("3 × 15") && $0.title.contains("3 min") })
    }

    func testDownhillLibraryExerciseUsesSameCompactIntervalGroupWithoutChangingTargets() throws {
        var effort = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Downhill",
            exerciseSlug: nil, distanceMeters: 250, repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        effort.targetGradientPercent = -10
        effort.targetHeartRateZone = 3
        effort.cardioActivity = .running
        var recovery = WorkoutTemplateBlock(sequence: 2, kind: .rest, title: "Walk uphill",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 180,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .recovery)
        recovery = ATHLTHActiveRecovery.convert(recovery, active: true)
        recovery.cardioActivity = .walking
        recovery.targetHeartRateZone = 1
        let source = [effort, recovery, effort, recovery, effort]
        let item = ATHLTHCompoundExercise(id: "downhill", title: "Downhill", category: .hills,
            blocks: source, sourceIDs: [], isPersonal: false, familyID: "hill", protocolID: "hill")
        let grouped = item.blocksForReuse()
        let id = try XCTUnwrap(grouped.first?.groupID)
        XCTAssertTrue(grouped.allSatisfy { $0.groupID == id && $0.groupRounds == 1 })
        let summary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: grouped))
        XCTAssertEqual(summary.rounds, 3)
        XCTAssertEqual(summary.recoveryCount, 2)
        XCTAssertFalse(summary.hasFinalRecovery)
        let compact = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: grouped)
        XCTAssertEqual(compact.title, "3 × 250 m")
        XCTAssertEqual(compact.effortTargets.incline, .value(-10))
        let executed = grouped.expandedForExecution()
        XCTAssertEqual(executed.count, source.count)
        XCTAssertEqual(executed.map(\.distanceMeters), source.map(\.distanceMeters))
        XCTAssertEqual(executed.map(\.durationSeconds), source.map(\.durationSeconds))
        XCTAssertEqual(executed.map(\.targetGradientPercent), source.map(\.targetGradientPercent))
        XCTAssertEqual(executed.map(\.targetHeartRateZone), source.map(\.targetHeartRateZone))
        XCTAssertEqual(executed.map(\.isRestOrActiveRecovery), source.map(\.isRestOrActiveRecovery))
        XCTAssertTrue(item.blocks.allSatisfy { $0.groupID == nil })
    }

    func testStudioCreatesIndependentWalkingIntervalInMine() throws {
        let owner = UUID()
        let other = UUID()
        let id = UUID()
        defer { ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(id, userID: owner) }
        let seed = ATHLTHIntervalRecipeEditing.newSeed(
            in: .main, walking: true, activeRecovery: true, entries: [])
        let group = try XCTUnwrap(seed.first?.groupID)
        let blocks = try XCTUnwrap(ATHLTHIntervalGroupEditing.individualSteps(
            in: seed, groupID: group, keepingEditableGroup: true))
        XCTAssertTrue(blocks.filter { !$0.isRestOrActiveRecovery }.allSatisfy {
            $0.cardioActivity == .walking
        })
        XCTAssertTrue(blocks.filter(\.isRestOrActiveRecovery).allSatisfy {
            $0.isActiveRecovery && $0.cardioActivity == .walking
        })
        let metadata = ExerciseSnapshot(
            libraryExerciseID: id, name: "Min gåintervall", instructions: ["Rolig pause"],
            activityCategory: .walking, primaryMuscles: ["quadriceps"],
            equipment: [], imageURL: nil)
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.saveCreatedInterval(
            metadata: metadata, blocks: blocks, userID: owner))
        XCTAssertFalse(ATHLTHWorkoutMainSectionLibrary.saveCreatedInterval(
            metadata: metadata, blocks: blocks, userID: owner))
        XCTAssertFalse(ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: other)
            .contains { $0.id == id })
        let saved = ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner)
        let records = ATHLTHCompoundExerciseCatalog.build(running: [], workoutCatalog: [], saved: saved)
        let item = try XCTUnwrap(records.first { $0.sourceIDs.contains(id) })
        XCTAssertTrue(item.isPersonal)
        XCTAssertTrue(item.isWalking)
        XCTAssertFalse(item.isRunning)
        XCTAssertEqual(item.category, .intervals)
        XCTAssertEqual(item.studioMetadata, metadata)
        XCTAssertEqual(item.title, metadata.name)
        let inserted = item.blocksForReuse()
        XCTAssertEqual(inserted.count, blocks.count)
        XCTAssertNotEqual(inserted.first?.editorDragID, item.blocks.first?.editorDragID)
        XCTAssertNotEqual(inserted.first?.groupID, item.blocks.first?.groupID)
    }

    func testStudioRunningSeedAndPassiveRecoveryUseSameRecipeEditor() throws {
        let seed = ATHLTHIntervalRecipeEditing.newSeed(
            in: .main, walking: false, activeRecovery: true, entries: [])
        let group = try XCTUnwrap(seed.first?.groupID)
        let blocks = try XCTUnwrap(ATHLTHIntervalGroupEditing.individualSteps(
            in: seed, groupID: group, keepingEditableGroup: true))
        let rest = try XCTUnwrap(blocks.first(where: \.isRestOrActiveRecovery))
        let passive = ATHLTHActiveRecovery.convert(rest, active: false)
        let adjusted = try XCTUnwrap(ATHLTHIntervalRecipeEditing.adjusting(
            blocks, groupID: group, rounds: 3, finalRecovery: false,
            sharedWork: nil, sharedRecovery: passive))
        XCTAssertEqual(adjusted.count, 5)
        XCTAssertTrue(adjusted.filter { !$0.isRestOrActiveRecovery }.allSatisfy {
            $0.cardioActivity == .running
        })
        XCTAssertTrue(adjusted.filter(\.isRestOrActiveRecovery).allSatisfy { $0.kind == .rest })
    }

    func testTwelveOneMinuteLibraryIntervalPreservesActiveRecoveries() throws {
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first {
            $0.id.uuidString == "A1000000-0000-0000-0000-000000000034"
        })
        let catalog = ATHLTHCompoundExerciseCatalog.build(running: [source], workoutCatalog: [], saved: [])
        let exercise = try XCTUnwrap(catalog.first { $0.sourceIDs.contains(source.id) })
        let inserted = exercise.blocksForReuse()
        let efforts = inserted.filter { !$0.isRestOrActiveRecovery }
        let recoveries = inserted.filter(\.isRestOrActiveRecovery)
        XCTAssertEqual(efforts.count, 12)
        XCTAssertEqual(recoveries.count, 11)
        XCTAssertTrue(recoveries.allSatisfy {
            $0.isActiveRecovery && $0.cardioActivity == .walking && $0.durationSeconds == 60
        })
        XCTAssertEqual(inserted.compactMap(\.durationSeconds).reduce(0, +), 23 * 60)
        XCTAssertFalse(inserted.last?.isRestOrActiveRecovery ?? true)
        let group = try XCTUnwrap(inserted.first?.groupID)
        let compact = try XCTUnwrap(ATHLTHStudioPhaseRenderRows.GroupIndex(inserted).compactInterval(group))
        XCTAssertEqual(compact.recoveryExercise, .walk)
        XCTAssertTrue(compact.hasRecovery)
    }

    func testLegacyBuiltInRecoveryDefaultsToActiveWithoutOverwritingExplicitRest() throws {
        var source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first {
            $0.id.uuidString == "A1000000-0000-0000-0000-000000000034"
        })
        let index = try XCTUnwrap(source.blocks.firstIndex { $0.recovery != nil })
        source.blocks[index].recoveryStyle = nil
        let legacy = ATHLTHUnifiedWorkout.editorBlocks(fromRunningTemplate: source)
            .filter(\.isRestOrActiveRecovery)
        XCTAssertEqual(legacy.count, 11)
        XCTAssertTrue(legacy.allSatisfy(\.isActiveRecovery))
        source.blocks[index].recoveryStyle = .passive
        let passive = ATHLTHUnifiedWorkout.editorBlocks(fromRunningTemplate: source)
            .filter(\.isRestOrActiveRecovery)
        XCTAssertEqual(passive.count, 11)
        XCTAssertTrue(passive.allSatisfy { $0.kind == .rest })
    }

    func testEveryBuiltInRunningMainIsIndexedWithoutWarmupOrCooldown() {
        let templates = RunningWorkoutLibraryStore.builtInTemplates
        let indexed = ATHLTHCompoundExerciseCatalog.build(
            running: templates, workoutCatalog: [], saved: []
        )
        XCTAssertGreaterThan(indexed.count, 25)
        for source in templates {
            let original = ATHLTHUnifiedWorkout.editorBlocks(
                from: source.plannedSession()
            )
            let main = ATHLTHCompoundExerciseCatalog.mainBlocks(original)
            guard !main.isEmpty else { continue }
            let matches = indexed.filter { $0.sourceIDs.contains(source.id) }
            if main.count == 1, main.first?.groupID == nil,
               ATHLTHRunningLibraryExerciseAdapter.isBasicTreadmillRunTitle(source.title) {
                XCTAssertTrue(matches.isEmpty)
                continue
            }
            XCTAssertEqual(matches.count, 1, "Main missing for \(source.title)")
            guard let match = matches.first else { continue }
            XCTAssertFalse(match.blocks.isEmpty)
            XCTAssertFalse(match.blocks.contains {
                $0.resolvedPhase == .warmup || $0.resolvedPhase == .cooldown
            })
        }
    }

    func testBundledWorkoutMainsExcludeStrengthAndHybridSessions() {
        let templates = WorkoutTemplateCatalogEntry.bundledCatalog
        let indexed = ATHLTHCompoundExerciseCatalog.build(
            running: [], workoutCatalog: templates, saved: []
        )
        for template in templates {
            let main = ATHLTHCompoundExerciseCatalog.mainBlocks(template.blocks)
            let eligible = main.contains { $0.kind == .run && !$0.isActiveRecovery } &&
                !main.contains { $0.kind == .exercise } &&
                !(main.count == 1 && main.first?.groupID == nil && ATHLTHRunningLibraryExerciseAdapter.isBasicTreadmillRunTitle(template.title))
            XCTAssertEqual(indexed.filter {
                $0.sourceIDs.contains(template.id)
            }.count, eligible ? 1 : 0,
                "Unexpected bundled main: \(template.title)")
        }
    }

    func testFourByFourRecoveryVariantsShareFamilyButNotProtocol() throws {
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: RunningWorkoutLibraryStore.builtInTemplates,
            workoutCatalog: [], saved: []
        )
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first {
            ["4 × 4 intervaller", "4 × 4 intervals"].contains($0.title)
        })
        let twoMinute = try XCTUnwrap(entries.first {
            $0.sourceIDs.contains(source.id)
        })
        XCTAssertEqual(twoMinute.category, .intervals)
        XCTAssertEqual(ATHLTHCompoundExerciseCatalog.fourByFourRecovery(
            twoMinute.blocks
        ), 120)
        let threeMinute = try XCTUnwrap(entries.first {
            ATHLTHCompoundExerciseCatalog.fourByFourRecovery($0.blocks) == 180
        })
        XCTAssertEqual(twoMinute.familyID, threeMinute.familyID)
        XCTAssertNotEqual(twoMinute.protocolID, threeMinute.protocolID)
    }

    func testInsertedFourByFourKeepsCanonicalIdentityAndEditableGroupAcrossPersistence() throws {
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: RunningWorkoutLibraryStore.builtInTemplates,
            workoutCatalog: [], saved: []
        )
        let original = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4 × 4 intervaller", "4 × 4 intervals"].contains($0.title)
            }
        )
        let compound = try XCTUnwrap(entries.first {
            $0.sourceIDs.contains(original.id)
        })
        let first = compound.blocksForReuse()
        let second = compound.blocksForReuse()
        XCTAssertTrue(first.allSatisfy { $0.compoundExerciseID == compound.id })
        XCTAssertTrue(first.allSatisfy {
            $0.compoundExerciseProtocolID == compound.protocolID &&
            $0.compoundExerciseFamilyID == compound.familyID
        })
        XCTAssertNotEqual(first.first?.editorDragID, second.first?.editorDragID)
        let group = try XCTUnwrap(first.first?.groupID)
        let summary = try XCTUnwrap(
            ATHLTHIntervalRecipeEditing.summary(for: group, in: first)
        )
        XCTAssertEqual(summary.rounds, 4)
        XCTAssertEqual(summary.recoveryCount, 3)
        XCTAssertFalse(summary.hasFinalRecovery)
        let decoded = try JSONDecoder().decode(
            [WorkoutTemplateBlock].self,
            from: JSONEncoder().encode(first)
        )
        XCTAssertEqual(decoded, first)
        XCTAssertEqual(decoded.first?.compoundExerciseID, compound.id)
        let recoveries = decoded.filter { $0.isRestOrActiveRecovery }
        XCTAssertEqual(recoveries.count, 3)
        XCTAssertTrue(recoveries.allSatisfy {
            $0.isActiveRecovery && $0.cardioActivity == .walking &&
            $0.resolvedPhase == .recovery && $0.durationSeconds == 120
        })
        XCTAssertEqual(decoded.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }.count, 4)
        XCTAssertFalse(decoded.last?.isRestOrActiveRecovery ?? true)
    }

    func testDetailSelectionUsesEditedRecipeAndFreshIDsWithoutSavingPersonalCopy() throws {
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: RunningWorkoutLibraryStore.builtInTemplates,
            workoutCatalog: [], saved: []
        )
        let compound = try XCTUnwrap(entries.first {
            ATHLTHCompoundExerciseCatalog.fourByFourRecovery($0.blocks) == 120
        })
        var edited = compound.blocksForReuse()
        let recovery = try XCTUnwrap(edited.firstIndex(where: { $0.isRestOrActiveRecovery }))
        edited[recovery].durationSeconds = 75
        let inserted = ATHLTHIntervalRecipeEditing.forEditing(
            compound.blocksForReuse(in: .main, sourceBlocks: edited)
        )
        XCTAssertEqual(inserted.filter { !$0.isRestOrActiveRecovery }.count, 4)
        XCTAssertEqual(inserted.filter { $0.isRestOrActiveRecovery }.count, 3)
        XCTAssertEqual(inserted.first(where: { $0.isRestOrActiveRecovery })?.durationSeconds, 75)
        XCTAssertFalse(inserted.last?.isRestOrActiveRecovery ?? true)
        XCTAssertNotEqual(edited.first?.editorDragID, inserted.first?.editorDragID)
        XCTAssertNotEqual(edited.first?.groupID, inserted.first?.groupID)
        XCTAssertEqual(ATHLTHCompoundExerciseCatalog.fourByFourRecovery(compound.blocks), 120)
    }

    func testPrivateSavedMainIsNotPublishedAndReuseDoesNotMutateOriginal() throws {
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first)
        let base = ATHLTHCompoundExerciseCatalog.mainBlocks(
            ATHLTHUnifiedWorkout.editorBlocks(from: source.plannedSession())
        )
        let privateMain = ATHLTHWorkoutMainSection(
            id: UUID(), sourceWorkoutID: UUID(),
            title: "Min intervall", kind: .running,
            blocks: base, savedAt: Date(), explicitlySavedAsExercise: true
        )
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: [source], workoutCatalog: [], saved: [privateMain]
        )
        let personal = try XCTUnwrap(entries.first {
            $0.sourceIDs.contains(privateMain.id)
        })
        XCTAssertTrue(personal.isPersonal)
        XCTAssertEqual(personal.blocks, base)
        let first = personal.blocksForReuse()
        let second = personal.blocksForReuse()
        XCTAssertEqual(first.count, base.count)
        XCTAssertEqual(first.map(\.sequence), Array(1...base.count))
        XCTAssertEqual(personal.blocks, base)
        XCTAssertNotEqual(first.first?.editorDragID, second.first?.editorDragID)
    }

    func testDistinctPersonalPaceTargetsNeverCollapseIntoOneWorkout() throws {
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first)
        let base = ATHLTHCompoundExerciseCatalog.mainBlocks(
            ATHLTHUnifiedWorkout.editorBlocks(from: source.plannedSession())
        )
        var faster = base
        for index in faster.indices where faster[index].kind == .run {
            faster[index].targetPaceSecondsPerKilometer = 275
        }
        let first = ATHLTHWorkoutMainSection(
            id: UUID(), sourceWorkoutID: UUID(),
            title: "Min første", kind: .running,
            blocks: base, savedAt: Date(), explicitlySavedAsExercise: true
        )
        let second = ATHLTHWorkoutMainSection(
            id: UUID(), sourceWorkoutID: UUID(),
            title: "Min raskere", kind: .running,
            blocks: faster, savedAt: Date(), explicitlySavedAsExercise: true
        )
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: [], workoutCatalog: [], saved: [first, second]
        ).filter(\.isPersonal)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(Set(entries.map(\.id)).count, 2)
        XCTAssertTrue(entries.contains { $0.blocks == base })
        XCTAssertTrue(entries.contains { $0.blocks == faster })
    }

    func testAutomaticWorkoutSnapshotDoesNotBecomePersonalExercise() throws {
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first)
        let blocks = ATHLTHCompoundExerciseCatalog.mainBlocks(
            ATHLTHUnifiedWorkout.editorBlocks(from: source.plannedSession())
        )
        let automatic = ATHLTHWorkoutMainSection(
            id: UUID(), sourceWorkoutID: UUID(), title: "Terreng Fart",
            kind: .running, blocks: blocks, savedAt: Date()
        )
        let decoded = try JSONDecoder().decode(ATHLTHWorkoutMainSection.self,
            from: JSONEncoder().encode(automatic))
        XCTAssertNil(decoded.explicitlySavedAsExercise)
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: [], workoutCatalog: [], saved: [decoded]
        )
        XCTAssertFalse(entries.contains(where: \.isPersonal))
        XCTAssertFalse(entries.contains { $0.sourceIDs.contains(automatic.id) })
    }

    func testExplicitSaveIsIdempotentAccountScopedAndDoesNotDeleteWorkoutSnapshot() throws {
        let owner = UUID()
        let other = UUID()
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first)
        let workout = source.plannedSession()
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.capture(workout, userID: owner))
        let snapshot = try XCTUnwrap(ATHLTHWorkoutMainSectionLibrary.load(userID: owner).first)
        defer { ATHLTHWorkoutMainSectionLibrary.delete(snapshot.id, userID: owner) }
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner).isEmpty)
        let publicExercise = try XCTUnwrap(ATHLTHCompoundExerciseCatalog.build(
            running: [source], workoutCatalog: [], saved: []
        ).first { $0.sourceIDs.contains(source.id) })
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.saveExerciseCopy(publicExercise, userID: owner))
        let saved = try XCTUnwrap(ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner).first)
        defer { ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(saved.id, userID: owner) }
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.saveExerciseCopy(publicExercise, userID: owner))
        XCTAssertEqual(ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner).count, 1)
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: other).isEmpty)
        XCTAssertNotEqual(saved.sourceWorkoutID, snapshot.sourceWorkoutID)
        XCTAssertEqual(saved.blocks, publicExercise.blocks)
        ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(snapshot.id, userID: owner)
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.load(userID: owner).contains { $0.id == snapshot.id })
        ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(saved.id, userID: owner)
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner).isEmpty)
        XCTAssertTrue(ATHLTHWorkoutMainSectionLibrary.load(userID: owner).contains { $0.id == snapshot.id })
    }

    func testDuplicatePublishedMainsShareOneIdentityAndKeepBothSources() throws {
        let source = try XCTUnwrap(RunningWorkoutLibraryStore.builtInTemplates.first)
        let originalMain = ATHLTHCompoundExerciseCatalog.mainBlocks(
            ATHLTHUnifiedWorkout.editorBlocks(from: source.plannedSession())
        )
        let publicCopy = WorkoutTemplateCatalogEntry(
            id: UUID(), slug: "copy-of-main",
            title: "Same protocol with another title", summary: "",
            category: "running", difficulty: "All levels",
            estimatedDurationMinutes: nil, tags: [],
            sourceLabel: nil, sourceURL: nil,
            blocks: originalMain, sortOrder: 0
        )
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: [source], workoutCatalog: [publicCopy], saved: []
        )
        let merged = try XCTUnwrap(entries.first {
            $0.sourceIDs.contains(source.id)
        })
        XCTAssertTrue(merged.sourceIDs.contains(publicCopy.id))
        XCTAssertEqual(entries.filter { $0.id == merged.id }.count, 1)
    }

    func testPublicBasicTreadmillDoesNotDuplicateIllustratedExercise() {
        let entries = ATHLTHCompoundExerciseCatalog.build(running: [], workoutCatalog: [], saved: [])
        XCTAssertFalse(entries.contains { !$0.isPersonal && ATHLTHRunningLibraryExerciseAdapter.isBasicTreadmillRunTitle($0.title) })
    }
}
