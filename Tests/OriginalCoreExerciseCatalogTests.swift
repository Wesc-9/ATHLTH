import XCTest
@testable import ATHLTH

/// Regression checks for the 20 retired ATHLTH-original core movements.
/// Existing RepDB exercises must remain available.
final class OriginalCoreExerciseCatalogTests: XCTestCase {
    @MainActor
    func testEverySelectableExerciseHasBrowseActivityAndEquipmentFilter() {
        let library = ExerciseLibraryStore()
        for entry in library.selectableExercises where entry.source != .custom {
            XCTAssertTrue(ATHLTHExerciseBrowseActivity.allCases.contains {
                ATHLTHExerciseBrowseActivity.matchesLibraryFilter($0, entry: entry)
            }, entry.sourceIdentifier ?? entry.name)
            if entry.source == .repDB {
                XCTAssertFalse(ExerciseLibraryStore.browseEquipment(entry).isEmpty, entry.name)
            }
        }
        for option in library.browseEquipmentOptions {
            XCTAssertFalse(library.search(query: "", equipment: option).isEmpty, option)
        }
    }

    func testActivityBrowsingIncludesHybridStationsAndDistinguishesCardioAndMobility() {
        func activities(_ slug: String, _ category: String, _ uses: [String] = []) -> Set<ATHLTHExerciseBrowseActivity> {
            ATHLTHExerciseBrowseActivity.libraryActivities(name: slug, category: category,
                bodyPart: nil, sourceIdentifier: slug, uses: uses)
        }
        for slug in ["battle-ropes", "battle-rope-double-slam", "burpees",
                     "mountain-climbers", "rowing-machine", "ski-erg"] {
            XCTAssertEqual(activities(slug, "cardio"), [.strength, .other], slug)
        }
        XCTAssertEqual(activities("stationary-bike", "cardio"), [.other])
        XCTAssertEqual(activities("incline-treadmill-walk", "cardio"), [.walking])
        XCTAssertEqual(activities("heel-flicks", "cardio"), [.running, .other])
        XCTAssertEqual(activities("bench-adductor-stretch", "stretching", ["mobility"]), [.other])
        XCTAssertEqual(activities("tree-pose", "strength", ["strength", "endurance"]), [.strength, .other])
        XCTAssertTrue(activities("box-jump", "plyometrics").contains(.strength))
        XCTAssertEqual(activities("clean", "olympic"), [.strength])
    }

    @MainActor
    func testBodyweightAndEquipmentAliasesUseSameSearchIndex() {
        let library = ExerciseLibraryStore()
        let bodyweight = library.search(query: "", equipment: "bodyweight")
        XCTAssertTrue(bodyweight.contains { $0.sourceIdentifier == "bodyweight-squat" })
        let bench = library.search(query: "", equipment: "flat bench")
        XCTAssertTrue(bench.contains { $0.sourceIdentifier == "bench-dips" })
        let ropes = library.search(query: "", equipment: "battle rope")
        XCTAssertTrue(ropes.contains { $0.sourceIdentifier == "battle-ropes" })
        XCTAssertEqual(Set(ropes.map(\.id)),
                       Set(library.search(query: "", equipment: "Battle Ropes").map(\.id)))
    }

    @MainActor
    func testOriginalCoreExerciseIdentifiersAreTwentyUniqueATHLTHSlugs() {
        let slugs = ExerciseLibraryStore.originalCoreSlugs
        XCTAssertEqual(slugs.count, 20)
        XCTAssertEqual(Set(slugs).count, slugs.count)
        XCTAssertTrue(slugs.allSatisfy { $0.hasPrefix("athlth-core-") })

        // All 20 additions are now retired from new selections.
        XCTAssertTrue(slugs.allSatisfy {
            ExerciseLibraryStore.isRetiredOriginalCoreSlug($0)
        })
        XCTAssertFalse(
            ExerciseLibraryStore.isRetiredOriginalCoreSlug("plank")
        )
        XCTAssertFalse(
            ExerciseLibraryStore.isRetiredOriginalCoreSlug("athlth-core-unknown")
        )
        XCTAssertFalse(
            ExerciseLibraryStore.isRetiredOriginalCoreSlug(nil)
        )

        let translated = slugs.compactMap {
            ExerciseLibraryStore.norwegianExerciseNames[$0]
        }
        XCTAssertEqual(translated.count, 20)
        XCTAssertTrue(translated.allSatisfy { !$0.isEmpty })

        let instructions = slugs.compactMap {
            ExerciseLibraryStore.norwegianCoreInstructions[$0]
        }
        XCTAssertEqual(instructions.count, 20)
        XCTAssertTrue(instructions.allSatisfy { $0.count >= 2 })
    }

    @MainActor
    func testNativeATHLTHCatalogIsAvailableOfflineWithStableIdentifiers() async {
        let library = ExerciseLibraryStore()
        let exercises = library.athlthCatalogExercises
        XCTAssertGreaterThanOrEqual(exercises.count, 62)
        XCTAssertEqual(Set(exercises.map(\.id)).count, exercises.count)
        XCTAssertTrue(exercises.allSatisfy { $0.source == .athlthCatalog })
        XCTAssertTrue(exercises.allSatisfy { !$0.exercise.primaryMuscles.isEmpty })

        // Historical native IDs remain resolvable, but the restored RepDB
        // catalog is now the source for new selections. Its display names
        // need not be identical to the retired native exercises.
        XCTAssertTrue(exercises.contains { $0.name == "Bench Press" })
        XCTAssertGreaterThanOrEqual(library.repDBExercises.count, 400)
        let benchPress = library.search(query: "benkpress")
        XCTAssertFalse(benchPress.isEmpty)
        XCTAssertTrue(benchPress.contains { $0.source == .repDB })
        // The public barbell Bench Press should resolve to its licensed RepDB
        // entry, but other distinct native bench-press variants can legitimately
        // appear in a broad Norwegian search such as "benkpress".
        XCTAssertFalse(benchPress.contains {
            $0.sourceIdentifier == "athlth-native-bench-press"
        })
        XCTAssertTrue(library.search(query: "knebøy").contains {
            $0.source == .repDB
        })

        let beforeRefresh = exercises.map(\.id)
        await library.refresh(force: true)
        XCTAssertEqual(library.athlthCatalogExercises.map(\.id), beforeRefresh)

        let anotherLibrary = ExerciseLibraryStore()
        XCTAssertEqual(
            anotherLibrary.athlthCatalogExercises.map(\.id),
            beforeRefresh
        )
    }

    @MainActor
    func testCompetitionStrengthPickerUsesCompleteSelectableLibrary() {
        let library = ExerciseLibraryStore()
        let entries = ATHLTHCompetitionExercisePicker.strengthEntries(in: library, query: "")
        // Single-leg balance is available for personal workouts but has
        // no competition scoring entry in sync_competition_native_catalog.py.
        XCTAssertFalse(entries.contains { $0.sourceIdentifier == "athlth-native-single-leg-balance" })
        let expected = library.search(query: "").filter {
            $0.sourceIdentifier != "athlth-native-single-leg-balance" &&
            $0.source != .custom &&
            ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(sourceIdentifier: $0.sourceIdentifier) &&
            ATHLTHExerciseBrowseActivity.single(name: $0.name, category: $0.category,
                bodyPart: $0.bodyPart) == .strength
        }
        XCTAssertEqual(entries.map(\.id), expected.map(\.id))
        XCTAssertGreaterThan(entries.count, 200)
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count)
        XCTAssertTrue(entries.contains { $0.source == .repDB })
        XCTAssertFalse(entries.contains { $0.sourceIdentifier == "athlth-native-free-strength-training" })
        XCTAssertTrue(entries.contains { $0.exercise.snapshot.defaultStrengthTargetKind == .time })
        let search = ATHLTHCompetitionExercisePicker.strengthEntries(in: library, query: "benkpress")
        XCTAssertFalse(search.isEmpty)
        XCTAssertTrue(Set(search.map(\.id)).isSubset(of: Set(entries.map(\.id))))
    }

    @MainActor
    func testOriginalArtworkRequiresCompleteExactIDPair() {
        let start = URL(fileURLWithPath: "/fixture/bench-press-start.webp")
        let peak = URL(fileURLWithPath: "/fixture/bench-press-peak.webp")
        let complete = ["bench-press-start.webp": start, "bench-press-peak.webp": peak]
        let pair = ExerciseLibraryStore.originalArtworkPair(for: "bench-press", in: complete)
        XCTAssertEqual(pair?.start, start)
        XCTAssertEqual(pair?.peak, peak)
        XCTAssertNil(pair?.middle)
        let middle = URL(fileURLWithPath: "/fixture/bench-press-mid.webp")
        let sequence = complete.merging(["bench-press-mid.webp": middle]) { _, new in new }
        XCTAssertEqual(ExerciseLibraryStore.originalArtworkPair(for: "bench-press", in: sequence)?.middle, middle)
        let incomplete = ["bench-press-start.webp": start, "bench-press-mid.webp": middle]
        XCTAssertNil(ExerciseLibraryStore.originalArtworkPair(for: "bench-press", in: incomplete))
        XCTAssertNil(ExerciseLibraryStore.originalArtworkPair(for: "incline-bench-press", in: complete))
        XCTAssertNil(ExerciseLibraryStore.originalArtworkPair(for: "../bench-press", in: complete))
    }

    @MainActor
    func testIdenticalCalfRaiseArtworkSharesFilesWithoutChangingExerciseIDs() {
        let standingStart = URL(fileURLWithPath: "/standing-calf-raise-start.webp")
        let standingMiddle = URL(fileURLWithPath: "/standing-calf-raise-mid.webp")
        let standingPeak = URL(fileURLWithPath: "/standing-calf-raise-peak.webp")
        let index = [
            standingStart.lastPathComponent: standingStart,
            standingMiddle.lastPathComponent: standingMiddle,
            standingPeak.lastPathComponent: standingPeak
        ]
        let shared = ExerciseLibraryStore.originalArtworkPair(for: "machine-calf-raise", in: index)
        XCTAssertEqual(shared?.start, standingStart)
        XCTAssertEqual(shared?.middle, standingMiddle)
        XCTAssertEqual(shared?.peak, standingPeak)
        let dedicatedStart = URL(fileURLWithPath: "/machine-calf-raise-start.webp")
        let dedicatedPeak = URL(fileURLWithPath: "/machine-calf-raise-peak.webp")
        var dedicated = index
        dedicated[dedicatedStart.lastPathComponent] = dedicatedStart
        dedicated[dedicatedPeak.lastPathComponent] = dedicatedPeak
        XCTAssertEqual(ExerciseLibraryStore.originalArtworkPair(for: "machine-calf-raise", in: dedicated)?.start, dedicatedStart)
        XCTAssertNil(ExerciseLibraryStore.originalArtworkPair(for: "machine-calf-raise", in: [:]))
    }

    @MainActor
    func testInternalTestSquatIsNotSelectableButHistoricalIDRemains() throws {
        let library = ExerciseLibraryStore()
        let prototype = try XCTUnwrap(library.athlthCatalogExercises.first {
            $0.sourceIdentifier == "athlth-native-test-bodyweight-squat"
        })
        XCTAssertEqual(library.entry(withID: prototype.id)?.id, prototype.id)
        XCTAssertFalse(library.selectableExercises.contains { $0.id == prototype.id })
        XCTAssertFalse(library.search(query: "test").contains { $0.id == prototype.id })
        XCTAssertTrue(library.selectableExercises.contains {
            $0.source == .repDB && $0.sourceIdentifier == "bodyweight-squat"
        })
    }

    @MainActor
    func testReviewedIdenticalNativeExercisesUseSinglePublicIdentity() throws {
        let library = ExerciseLibraryStore()
        let reviewed = [
            ("athlth-native-back-squat", "squat"),
            ("athlth-native-back-extension", "back-extension"),
            ("athlth-native-chest-supported-row", "chest-supported-db-row"),
            ("athlth-native-goblet-squat", "db-goblet-squat"),
            ("athlth-native-overhead-triceps-extension", "overhead-tricep-extension"),
        ]
        let selectable = Set(library.selectableExercises.map(\.id))
        for (legacySlug, canonicalSlug) in reviewed {
            let native = try XCTUnwrap(library.athlthCatalogExercises.first {
                $0.sourceIdentifier == legacySlug
            }, legacySlug)
            let canonical = try XCTUnwrap(library.repDBExercises.first {
                $0.sourceIdentifier == canonicalSlug
            }, canonicalSlug)
            XCTAssertTrue(ATHLTHExerciseReferenceResolver.areReviewedAliases(native.id, canonical.id))
            XCTAssertEqual(library.entry(withID: native.id)?.id, canonical.id)
            XCTAssertFalse(selectable.contains(native.id), legacySlug)
            XCTAssertTrue(selectable.contains(canonical.id), canonicalSlug)
        }
        // The differently loaded and differently positioned squat variants
        // are not aliases of the ordinary barbell back squat.
        let squat = try XCTUnwrap(library.repDBExercises.first { $0.sourceIdentifier == "squat" })
        for slug in ["bodyweight-squat", "front-squat", "barbell-box-squat", "db-goblet-squat", "goblet-squat"] {
            let variant = try XCTUnwrap(library.repDBExercises.first { $0.sourceIdentifier == slug }, slug)
            XCTAssertFalse(ATHLTHExerciseReferenceResolver.areReviewedAliases(squat.id, variant.id))
            XCTAssertTrue(selectable.contains(variant.id))
        }
    }

    @MainActor
    func testUnweightedVUpsUseOnePublicIdentityAndKeepWeightedVariant() throws {
        let library = ExerciseLibraryStore()
        let native = try XCTUnwrap(library.athlthCatalogExercises.first {
            $0.sourceIdentifier == "athlth-native-v-ups"
        })
        let canonical = try XCTUnwrap(library.repDBExercises.first {
            $0.sourceIdentifier == "v-ups"
        })
        let weighted = try XCTUnwrap(library.athlthCatalogExercises.first {
            $0.sourceIdentifier == "athlth-native-weighted-v-ups"
        })
        XCTAssertTrue(ATHLTHExerciseReferenceResolver.areReviewedAliases(native.id, canonical.id))
        XCTAssertFalse(ATHLTHExerciseReferenceResolver.areReviewedAliases(weighted.id, canonical.id))
        XCTAssertEqual(library.entry(withID: native.id)?.id, canonical.id)
        let selectable = Set(library.selectableExercises.map(\.id))
        XCTAssertFalse(selectable.contains(native.id))
        XCTAssertTrue(selectable.contains(canonical.id))
        XCTAssertTrue(selectable.contains(weighted.id))
    }

    @MainActor
    func testNativeArtworkReusesOnlyReviewedEquivalentSequence() {
        let start = URL(fileURLWithPath: "/fixture/v-ups-start.webp")
        let middle = URL(fileURLWithPath: "/fixture/v-ups-mid.webp")
        let peak = URL(fileURLWithPath: "/fixture/v-ups-peak.webp")
        let index = ["v-ups-start.webp": start, "v-ups-mid.webp": middle, "v-ups-peak.webp": peak]
        let native = ExerciseLibraryStore.nativeArtworkPair(for: "athlth-native-v-ups", in: index)
        XCTAssertEqual(native?.start, start)
        XCTAssertEqual(native?.middle, middle)
        XCTAssertEqual(native?.peak, peak)
        XCTAssertNil(ExerciseLibraryStore.nativeArtworkPair(for: "athlth-native-weighted-v-ups", in: index))
    }

    @MainActor
    func testEquivalentArtworkWorksBothWaysWithoutCrossingExerciseVariants() {
        let index = Dictionary(uniqueKeysWithValues: [
            "athlth-skierg-start.webp", "athlth-skierg-mid.webp", "athlth-skierg-peak.webp",
            "squat-start.webp", "squat-peak.webp", "bench-press-start.webp", "bench-press-peak.webp",
            "db-goblet-squat-start.webp", "db-goblet-squat-peak.webp",
            "athlth-native-leg-curl-start.webp", "athlth-native-leg-curl-mid.webp", "athlth-native-leg-curl-peak.webp"
        ].map { ($0, URL(fileURLWithPath: "/fixture/" + $0)) })

        XCTAssertEqual(ExerciseLibraryStore.repDBArtworkPair(for: "ski-erg", in: index)?.middle,
                       index["athlth-skierg-mid.webp"])
        XCTAssertEqual(ExerciseLibraryStore.nativeArtworkPair(for: "athlth-native-back-squat", in: index)?.start,
                       index["squat-start.webp"])
        XCTAssertEqual(ExerciseLibraryStore.nativeArtworkPair(for: "athlth-native-bench-press", in: index)?.peak,
                       index["bench-press-peak.webp"])
        XCTAssertEqual(ExerciseLibraryStore.nativeArtworkPair(for: "athlth-native-lying-leg-curl", in: index)?.middle,
                       index["athlth-native-leg-curl-mid.webp"])
        XCTAssertNil(ExerciseLibraryStore.nativeArtworkPair(for: "athlth-native-seated-leg-curl", in: index))
        XCTAssertNil(ExerciseLibraryStore.repDBArtworkPair(for: "goblet-squat", in: index))
    }

    @MainActor
    func testReviewedEnglishDetailsAreKeyedByExactExerciseVariant() throws {
        let loaded = try XCTUnwrap(NorwegianExerciseText.englishRecord(for: "reverse-lunge"))
        let bodyweight = try XCTUnwrap(NorwegianExerciseText.englishRecord(for: "walking-lunge"))
        XCTAssertTrue(try XCTUnwrap(loaded.summary).contains("dumbbell"))
        XCTAssertEqual(loaded.instructions?.count, 3)
        XCTAssertFalse(try XCTUnwrap(bodyweight.summary).contains("dumbbell"))
        XCTAssertNil(NorwegianExerciseText.englishRecord(for: "reverse-lunge-unreviewed"))
    }

    @MainActor
    func testWeightedPlankIsDistinctLocalizedAndHasBundledArtwork() throws {
        let library = ExerciseLibraryStore()
        let slug = "athlth-native-weighted-plank"
        let entry = try XCTUnwrap(library.selectableExercises.first { $0.sourceIdentifier == slug })
        XCTAssertEqual(entry.name, "Weighted Plank")
        XCTAssertEqual(ATHLTHExerciseNameLocalization.norwegianName(for: entry.name), "Planke med vekt")
        XCTAssertEqual(entry.exercise.primaryMuscles, ["Core"])
        XCTAssertEqual(entry.exercise.equipment, ["Weight Plate"])
        XCTAssertEqual(entry.exercise.instructions.count, 4)
        XCTAssertTrue(library.search(query: "Weighted Plank").contains { $0.id == entry.id })
        XCTAssertTrue(library.search(query: "Planke med vekt").contains { $0.id == entry.id })
        let front = try XCTUnwrap(entry.imageStartURL)
        let side = try XCTUnwrap(entry.imagePeakURL)
        XCTAssertTrue(front.isFileURL && side.isFileURL)
        XCTAssertNotEqual(front, side)
        XCTAssertTrue(FileManager.default.fileExists(atPath: front.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: side.path))
        XCTAssertEqual(ExerciseLibraryStore().selectableExercises.first { $0.sourceIdentifier == slug }?.id, entry.id)
        XCTAssertNotEqual(library.selectableExercises.first { $0.sourceIdentifier == "plank" }?.id, entry.id)
    }

    @MainActor
    func testHistoricalOriginalCoreUUIDResolvesButCannotBeSelectedAgain() throws {
        let library = ExerciseLibraryStore()
        let source = try XCTUnwrap(library.athlthCatalogExercises.first {
            ExerciseLibraryStore.isRetiredOriginalCoreSlug($0.sourceIdentifier)
        })
        XCTAssertTrue(library.allExercises.contains { $0.id == source.id })
        XCTAssertFalse(library.selectableExercises.contains { $0.id == source.id })

        var historical = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: source.name,
            exerciseSlug: source.sourceIdentifier,
            distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main
        )
        historical.exerciseID = source.id
        XCTAssertEqual(
            ATHLTHExerciseReferenceResolver.resolve(
                historical, in: library.allExercises
            )?.id,
            source.id,
            "An old workout must retain its exact exercise identity"
        )
        XCTAssertFalse(library.search(query: source.name).contains {
            $0.id == source.id
        })
    }

    @MainActor
    func testCuratedExercisesRemainSelectableButDuplicateNativeMovementsAreHidden() throws {
        let library = ExerciseLibraryStore()
        let featured = ExerciseLibraryStore.featuredNativeExerciseSlugs
        // The initial three curated IDs remain available; 2.2.2 also
        // intentionally exposes additional non-duplicate native movements
        // referenced by bundled training plans.
        let originalFeatured: Set<String> = [
            "athlth-native-tabletop-sit-up",
            "athlth-native-free-strength-training"
        ]
        XCTAssertTrue(featured.isSuperset(of: originalFeatured))
        XCTAssertTrue(featured.contains("athlth-native-cable-curl"))
        XCTAssertTrue(featured.contains("athlth-native-power-clean"))
        XCTAssertTrue(featured.isDisjoint(
            with: ExerciseLibraryStore.retiredNativeDuplicateSlugs
        ))
        XCTAssertEqual(ExerciseLibraryStore.retiredNativeDuplicateSlugs, Set([
            "athlth-native-weighted-russian-twist",
            "athlth-native-six-inch-hold",
            "athlth-native-incline-dumbbell-bench-press",
            "athlth-native-hollow-body-hold",
            "athlth-native-test-bodyweight-squat"
        ]))
        let catalog = library.allExercises
        let selectableIDs = Set(library.selectableExercises.map(\.id))
        for slug in featured.sorted() {
            let native = try XCTUnwrap(catalog.first { entry in
                entry.source == .athlthCatalog && entry.sourceIdentifier == slug
            }, "Missing native exercise: \(slug)")
            let replacement = ATHLTHExerciseReferenceResolver.reviewedReplacement(for: native, in: catalog)
            let preferred = replacement ?? native
            XCTAssertTrue(selectableIDs.contains(preferred.id), "Missing selectable exercise: \(slug)")
        }
        for phrase in [
            "Skråbenk med manualer",
            "Situps med beina i 90 grader",
            "Fri styrketrening"
        ] {
            XCTAssertFalse(library.search(query: phrase).isEmpty,
                           "Curated exercise missing from selectable search: \(phrase)")
        }
        // The incline dumbbell result must be the licensed RepDB original.
        // Do not reintroduce a duplicate native exercise merely to pass search.
        XCTAssertTrue(library.search(query: "Skråbenk med manualer").contains {
            $0.source == .repDB
        })
        XCTAssertTrue(ExerciseLibraryStore.searchableNorwegianTerms(
            sourceIdentifier: "incline-dumbbell-bench-press",
            englishName: "Incline Dumbbell Bench Press",
            bodyPart: "Chest",
            primaryMuscles: ["Chest"]
        ).contains("Skråbenk med manualer"))
        for slug in ExerciseLibraryStore.retiredNativeDuplicateSlugs {
            // Keep the old stable ID available when viewing saved history.
            XCTAssertTrue(library.athlthCatalogExercises.contains {
                $0.source == .athlthCatalog && $0.sourceIdentifier == slug
            })
            // But never offer a duplicate as a new exercise, even offline.
            XCTAssertFalse(library.selectableExercises.contains {
                $0.source == .athlthCatalog && $0.sourceIdentifier == slug
            })
        }
        // None of the licensed RepDB records may be dropped by retiring
        // duplicate ATHLTH-native entries.
        XCTAssertEqual(
            Set(library.repDBExercises.map(\.id)),
            Set(library.selectableExercises
                .filter { $0.source == .repDB }.map(\.id))
        )
        XCTAssertFalse(library.repDBExercises.isEmpty)
        // Retired policy is strictly scoped to ATHLTH-native source records.
        XCTAssertTrue(library.repDBExercises.allSatisfy {
            !ExerciseLibraryStore.isRetiredNativeDuplicate($0)
        })
        XCTAssertFalse(library.selectableExercises.contains {
            ExerciseLibraryStore.isRetiredOriginalCoreSlug($0.sourceIdentifier)
        })
    }

    @MainActor
    func testBundledDeadliftIsDiscoverableWithoutDuplicatingLibraryRecords() throws {
        let library = ExerciseLibraryStore()
        let original = try XCTUnwrap(library.allExercises.first {
            $0.sourceIdentifier == "athlth-native-deadlift"
        })
        let preferred = ATHLTHExerciseReferenceResolver.visibleEquivalent(
            of: original, in: library.allExercises
        )
        let visible = library.selectableExercises
        XCTAssertTrue(visible.contains { $0.id == preferred.id })
        if preferred.id != original.id {
            XCTAssertEqual(preferred.source, .repDB)
            XCTAssertFalse(visible.contains { $0.id == original.id })
        }
        XCTAssertTrue(library.search(query: "Markløft").contains {
            $0.id == preferred.id
        })
        XCTAssertTrue(library.search(query: "Rumensk markløft")
            .allSatisfy { $0.sourceIdentifier != "athlth-native-deadlift" })
    }

    @MainActor
    func testMuscleFiltersMatchSelectableRepDBExercises() {
        let library = ExerciseLibraryStore()

        XCTAssertEqual(
            ExerciseLibraryStore.canonicalMuscleFilter("biceps brachii"),
            "Biceps"
        )
        XCTAssertEqual(
            ExerciseLibraryStore.canonicalMuscleFilter("triceps brachii"),
            "Triceps"
        )
        XCTAssertEqual(
            ExerciseLibraryStore.canonicalMuscleFilter("Deltoid"),
            "Shoulders"
        )

        // All menu choices must actually return an exercise in the same
        // selectable dataset; historical hidden entries must not create
        // misleading empty categories.
        for part in library.bodyParts {
            XCTAssertFalse(
                library.search(query: "", bodyPart: part, equipment: "All").isEmpty,
                "Empty muscle filter: \(part)"
            )
        }

        XCTAssertTrue(library.bodyParts.contains("Biceps"))
        let bicepsExercises = library.search(
            query: "", bodyPart: "Biceps", equipment: "All"
        )
        XCTAssertFalse(bicepsExercises.isEmpty)
        XCTAssertTrue(bicepsExercises.allSatisfy { entry in
            // Allow intentionally featured ATHLTH exercises such as Cable
            // Curl, while keeping retired duplicates out of search results.
            let isSelectableSource = entry.source != .athlthCatalog ||
                (entry.sourceIdentifier.map {
                    ExerciseLibraryStore.featuredNativeExerciseSlugs.contains($0) ||
                    ExerciseLibraryStore.referencedNativeExerciseSlugs.contains($0) ||
                    ExerciseLibraryStore.referencedFallbackExerciseSlugs.contains($0)
                } == true &&
                !ExerciseLibraryStore.isRetiredNativeDuplicate(entry))
            let isBiceps = (entry.bodyPart.map {
                ExerciseLibraryStore.canonicalMuscleFilter($0) == "Biceps"
            } ?? false) ||
            entry.exercise.primaryMuscles.contains {
                ExerciseLibraryStore.canonicalMuscleFilter($0) == "Biceps"
            }
            return isSelectableSource && isBiceps
        })
    }

    func testExerciseStudioCanImportAndDiscardLocalDemoVideo() throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")
        try Data(repeating: 0x31, count: 2_048).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let imported = try ExerciseStudioVideoStorage.importVideo(from: source)
        XCTAssertTrue(ExerciseStudioVideoStorage.isOwnedVideo(imported))
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported.path))
        XCTAssertNotEqual(imported, source)

        ExerciseStudioVideoStorage.discardOwnedVideo(imported)
        XCTAssertFalse(FileManager.default.fileExists(atPath: imported.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testExerciseStudioRejectsUnsupportedVideoAndDoesNotDeleteOtherFiles() throws {
        let unrelated = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("txt")
        try Data("not a movie".utf8).write(to: unrelated)
        defer { try? FileManager.default.removeItem(at: unrelated) }

        XCTAssertThrowsError(
            try ExerciseStudioVideoStorage.importVideo(from: unrelated)
        )
        ExerciseStudioVideoStorage.discardOwnedVideo(unrelated)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    }

    func testRecoveryEngineClassifiesPreviouslyUnrecognizedRepDBAnatomy() {
        let cases: [(String, String)] = [
            ("erector_spinae", "Lower Back"),
            ("lateral_deltoid", "Shoulders"),
            ("anterior_deltoid", "Shoulders"),
            ("posterior_deltoid", "Shoulders"),
            ("adductors", "Adductors"),
            ("abductors", "Glutes"),
            ("hip_flexors", "Hip Flexors"),
            ("soleus", "Calves"),
            ("gastrocnemius", "Calves"),
            ("tibialis_anterior", "Shins"),
            ("brachialis", "Arms"),
            ("brachioradialis", "Arms"),
            ("rectus_abdominis", "Core"),
            ("transverse_abdominis", "Core"),
            ("latissimus_dorsi", "Back"),
            ("quadratus_lumborum", "Lower Back"),
            ("gluteus_medius", "Glutes")
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(
                MuscleRecoveryEngine.normalizedMuscleGroup(raw),
                expected,
                "Incorrect recovery group for \(raw)"
            )
        }
    }

    @MainActor
    func testExpandedExerciseCatalogHasStableSelectableUniqueIdentitiesAndUses() throws {
        let library = ExerciseLibraryStore()
        let slugs = [
            "athlth-native-pogo-jumps",
            "athlth-native-drop-jump",
            "athlth-native-standing-broad-jump",
            "athlth-native-skater-jumps",
            "athlth-native-single-leg-hops",
            "athlth-native-hurdle-hops",
            "athlth-native-bounding",
            "athlth-native-medicine-ball-chest-pass",
            "athlth-native-belt-squat",
            "athlth-native-pendulum-squat",
            "athlth-native-safety-bar-squat",
            "athlth-native-bayesian-curl",
            "athlth-native-glute-ham-raise",
            "athlth-native-reverse-hyperextension",
            "athlth-native-seal-row",
            "athlth-native-meadows-row",
            "athlth-native-b-stance-barbell-deadlift",
            "athlth-native-backward-sled-drag",
            "athlth-native-bent-knee-calf-raise",
            "athlth-native-wall-tibialis-raise",
            "athlth-native-step-down",
            "athlth-native-a-skip",
            "athlth-native-b-skip",
            "athlth-native-ankling",
            "athlth-native-wall-knee-drive",
            "athlth-native-straight-leg-bounds",
            "athlth-native-spanish-squat",
            "athlth-native-assisted-nordic-curl",
            "athlth-native-short-foot-exercise",
            "athlth-native-toe-yoga",
            "athlth-native-push-up-plus",
            "athlth-native-wall-slide",
            "athlth-native-side-lying-external-rotation",
            "athlth-native-star-excursion-balance",
            "athlth-native-single-leg-balance",
            "athlth-native-sit-to-stand",
            "athlth-native-lateral-step-up",
            "athlth-native-eccentric-heel-drop"
        ]
        let other = ExerciseLibraryStore()
        XCTAssertEqual(Set(slugs).count, slugs.count)
        for slug in slugs {
            let entry = try XCTUnwrap(library.selectableExercises.first { $0.sourceIdentifier == slug }, slug)
            XCTAssertEqual(other.selectableExercises.first { $0.sourceIdentifier == slug }?.id, entry.id)
            XCTAssertFalse(entry.exercise.instructions.isEmpty, slug)
            XCTAssertFalse(ExerciseLibraryStore.exerciseUseCases(entry).isEmpty, slug)
            XCTAssertEqual(library.selectableExercises.filter { $0.id == entry.id }.count, 1, slug)
        }
        XCTAssertFalse(slugs.contains("athlth-native-jump-squat"))
        XCTAssertFalse(slugs.contains("athlth-native-countermovement-jump"))
        XCTAssertFalse(slugs.contains("athlth-native-jefferson-split-squat"))
        if let nordic = library.repDBExercises.first(where: { $0.sourceIdentifier == "nordic-hamstring-curl" }) {
            XCTAssertTrue(ExerciseLibraryStore.exerciseUseCases(nordic).contains("eccentric"))
        }
    }
}
