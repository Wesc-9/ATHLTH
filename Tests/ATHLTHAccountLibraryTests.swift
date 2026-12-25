import XCTest
@testable import ATHLTH

final class ATHLTHAccountLibraryTests: XCTestCase {
    private typealias Action = ATHLTHAccountLibraryAction
    private typealias Document = ATHLTHAccountLibraryDocument
    private let agreed = ATHLTHAccountLibraryAgreement(fingerprint: "a", stamp: "1", image: nil)

    private func choose(_ local: String?, deletedHere: Bool = false, remote: String?, remoteDeleted: Bool = false,
                        agreed: ATHLTHAccountLibraryAgreement? = nil) -> Action {
        Action.choose(local: local, deletedHere: deletedHere, remoteStamp: remote, remoteDeleted: remoteDeleted, agreed: agreed)
    }

    func testANewPhoneGetsEverythingAndNothingIsLost() {
        XCTAssertEqual(choose(nil, remote: "1"), .download)
        XCTAssertEqual(choose("a", remote: nil), .upload)
        XCTAssertEqual(choose("a", remote: "1", agreed: agreed), .none)
        XCTAssertEqual(choose("a", remote: "2", agreed: agreed), .download)
        XCTAssertEqual(choose("b", remote: "1", agreed: agreed), .upload)
        XCTAssertEqual(choose("b", remote: "2", agreed: agreed), .merge)
        XCTAssertEqual(choose("a", remote: "1"), .merge)
        XCTAssertEqual(choose(nil, remote: "1", agreed: agreed), .download, "Missing is not the same as deleted")
    }

    func testOnlyAnActiveDeletionRemovesAnItem() {
        XCTAssertEqual(choose(nil, deletedHere: true, remote: "1", agreed: agreed), .deleteOnAccount)
        XCTAssertEqual(choose(nil, deletedHere: true, remote: "2", agreed: agreed), .download, "Changed elsewhere since")
        XCTAssertEqual(choose("a", remote: "2", remoteDeleted: true, agreed: agreed), .deleteHere)
        XCTAssertEqual(choose("b", remote: "2", remoteDeleted: true, agreed: agreed), .upload, "Edited here after the last sync")
        XCTAssertEqual(choose("a", remote: "2", remoteDeleted: true), .upload)
        XCTAssertEqual(choose(nil, deletedHere: true, remote: "2", remoteDeleted: true, agreed: agreed), .forget)
        XCTAssertEqual(choose(nil, remote: "2", remoteDeleted: true), .none)
    }

    func testDeletionsBelongToOneAccount() {
        let name = "account-library-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        let me = UUID(), other = UUID(), route = UUID()
        ATHLTHAccountLibraryDeletions.record(.route, route, userID: me, defaults: store)
        let text = ATHLTHAccountLibraryKey(kind: .route, id: route).text
        XCTAssertEqual(ATHLTHAccountLibraryDeletions.load(userID: me, defaults: store), [text])
        XCTAssertTrue(ATHLTHAccountLibraryDeletions.load(userID: other, defaults: store).isEmpty)
        ATHLTHAccountLibraryDeletions.forget([text], userID: me, defaults: store)
        XCTAssertTrue(ATHLTHAccountLibraryDeletions.load(userID: me, defaults: store).isEmpty)
    }

    func testAPictureFollowsWithoutPathsFromThePhone() throws {
        let id = UUID(), version = String(repeating: "ab", count: 32)
        let first = "file:///one/ATHLTH/ExerciseLibrary/CustomMedia/"
        let local = ATHLTHPreferenceValue.object([
            "name": .string("Mitt løft"),
            "imageURL": .string(first + id.uuidString + ".image"),
            "videoURL": .string(first + "exercise-video-1.mov")
        ])
        let sent = Document.accountForm(local, kind: .exercise, ownImage: (Document.imageFilename(id), version))
        guard case .object(let fields) = sent else { return XCTFail("Expected an object") }
        XCTAssertNil(fields["videoURL"])
        XCTAssertEqual(Document.imageVersion(in: sent, id: id), version)

        let second = URL(fileURLWithPath: "/two/CustomMedia", isDirectory: true)
        guard case .object(let received) = Document.phoneForm(sent, keeping: nil, mediaDirectory: second),
              case .string(let image)? = received["imageURL"] else { return XCTFail("Expected a picture") }
        XCTAssertEqual(URL(string: image)?.path, "/two/CustomMedia/" + id.uuidString + ".image")
        guard case .object(let kept) = Document.phoneForm(sent, keeping: local, mediaDirectory: second) else {
            return XCTFail("Expected an object")
        }
        XCTAssertEqual(kept["videoURL"], .string(first + "exercise-video-1.mov"), "The video is still on this phone")
        XCTAssertNil(Document.mediaName("athlth-media:///../secret"))
    }

    func testASavedWorkoutKeepsItsPlacesButNotRecoverySnapshots() {
        let local = ATHLTHPreferenceValue.object([
            "title": .string("Økt"), "meetingPoint": .string("hjemme"), "recoveryAdjustedAt": .number(1)])
        let sent = Document.accountForm(local, kind: .savedWorkout)
        XCTAssertEqual(sent, .object(["title": .string("Økt"), "meetingPoint": .string("hjemme")]))
        XCTAssertEqual(Document.phoneForm(sent, keeping: local, mediaDirectory: nil), local)
    }

    private func workout(_ id: UUID, place: String? = nil, meeting: String? = nil) -> PlannedSession {
        var result = PlannedSession(id: id, title: "Økt", kind: .running, scheduledStart: nil, durationMinutes: 40,
                                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil, routeID: nil,
                                    exercises: [], notes: "Eget notat")
        result.plannedTrainingPlace = place.map { ATHLTHTrainingPlace(kind: .gym, name: $0, address: "Testgata 1") }
        result.meetingPoint = meeting.map {
            PlannedWorkoutMeetingPoint(name: $0, address: "Testgata 2", latitude: 59.9139, longitude: 10.7522)
        }
        return result
    }

    private func plan(_ workouts: [PlannedSession]) -> TrainingPlan {
        TrainingPlan(id: UUID(), ownerID: UUID(), title: "Plan", summary: "", visibility: .privateOnly, version: 1,
                     weeks: [TrainingPlanWeek(id: UUID(), weekNumber: 1, title: "", days: [
                        TrainingPlanDay(id: UUID(), dayIndex: 1, title: "", sessions: workouts)])],
                     tags: [], createdAt: Date(), updatedAt: Date())
    }

    @MainActor func testPlacesReachAnotherPhoneWithoutBeingInThePlan() throws {
        let first = UUID(), second = UUID(), third = UUID()
        let source = plan([workout(first, place: "Gymmet"), workout(second, meeting: "Parken"), workout(third)])
        let places = ATHLTHAccountPlanPlaces(source)
        XCTAssertEqual(places.workouts.count, 2)

        let cloud = ATHLTHStudioPlanSyncStore.accountCopy(of: source)
        XCTAssertTrue(ATHLTHAccountPlanPlaces(cloud).workouts.isEmpty, "The plan document holds no addresses")
        let value = try XCTUnwrap(Document.value(of: places))
        let received = try XCTUnwrap(Document.decode(ATHLTHAccountPlanPlaces.self, from: Document.accountForm(value, kind: .planPlaces)))
        XCTAssertEqual(received, places)
        XCTAssertEqual(ATHLTHAccountPlanPlaces(received.applied(to: cloud)), places)
        let back = received.applied(to: source).weeks[0].days[0].sessions
        XCTAssertEqual(back, source.weeks[0].days[0].sessions, "Only the places are touched")
    }

    func testRemovedAndMergedPlaces() {
        let id = UUID()
        var empty = ATHLTHAccountPlanPlaces()
        XCTAssertNil(empty.applied(to: workout(id, place: "Gymmet", meeting: "Parken")).meetingPoint)
        let mine = ATHLTHAccountPlanPlaces(plan([workout(id, place: "Mitt")]))
        let theirs = ATHLTHAccountPlanPlaces(plan([workout(id, place: "Annet", meeting: "Parken")]))
        empty = mine.merged(with: theirs)
        let place = empty.workouts.values.first
        XCTAssertEqual(place?.trainingPlace?.name, "Mitt")
        XCTAssertEqual(place?.meetingPoint?.name, "Parken")
    }

    func testAMissingPlanNeverRemovesPlacesFromTheAccount() {
        func places(_ local: String?, here: Bool, deleted: Bool = false, remote: String?, remoteDeleted: Bool = false,
                    agreed: ATHLTHAccountLibraryAgreement? = nil) -> Action {
            Action.choosePlaces(local: local, planIsHere: here, deletedHere: deleted, remoteStamp: remote,
                                remoteDeleted: remoteDeleted, agreed: agreed)
        }
        XCTAssertEqual(places(nil, here: false, remote: "1"), .none, "Waits for the plan")
        XCTAssertEqual(places(nil, here: false, remote: "1", agreed: agreed), .forget)
        XCTAssertEqual(places(nil, here: true, remote: "1"), .download)
        XCTAssertEqual(places("empty", here: true, remote: "1", agreed: agreed), .upload, "The athlete removed the place")
        XCTAssertEqual(places(nil, here: false, deleted: true, remote: "2", agreed: agreed), .deleteOnAccount)
        XCTAssertEqual(places("a", here: true, remote: "2", remoteDeleted: true, agreed: agreed), .none)
    }

    func testTheSameFavoriteFromTwoPhonesBecomesOne() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let a = ATHLTHTrainingPlace(id: low, kind: .gym, name: "Gymmet", address: "Testgata 1")
        let b = ATHLTHTrainingPlace(id: high, kind: .gym, name: "gymmet", address: "Testgata 1")
        let onFirst = ATHLTHTrainingPlaceFavorites.combined([a], with: [b])
        let onSecond = ATHLTHTrainingPlaceFavorites.combined([b], with: [a])
        XCTAssertEqual(onFirst.places, onSecond.places)
        XCTAssertEqual(onFirst.places, [a])
        XCTAssertEqual(onFirst.removed, [high])
        XCTAssertEqual(onSecond.removed, [high])
        let park = ATHLTHTrainingPlace(kind: .park, name: "Parken", address: "")
        XCTAssertEqual(ATHLTHTrainingPlaceFavorites.combined([a], with: [park]).places, [a, park])
    }

    func testARouteSurvivesTheTrip() throws {
        let route = TrainingRoute(id: UUID(), ownerID: UUID(), title: "Runden", visibility: .privateOnly,
                                  coordinates: [], distanceKilometers: 5.2, elevationGainMeters: 40.25,
                                  importedFilename: nil, createdAt: Date())
        let value = try XCTUnwrap(Document.value(of: route))
        let sent = Document.accountForm(value, kind: .route)
        XCTAssertEqual(Document.decode(TrainingRoute.self, from: sent), route)
        XCTAssertEqual(Document.fingerprint(sent), Document.fingerprint(value))
    }

    func testToolsFromTwoPhonesAreCombined() {
        var one = AthleteToolsData(), two = AthleteToolsData()
        let shared = AthleteRace(name: "Felles", date: Date(), distanceKM: 10, goal: "")
        one.races = [shared, AthleteRace(name: "En", date: Date(), distanceKM: 5, goal: "")]
        two.races = [shared, AthleteRace(name: "To", date: Date(), distanceKM: 21, goal: "")]
        two.gearRules = [UUID(): AthleteGearRule(intervalKM: 500)]
        two.lastLoadWarning = Date()
        let merged = ATHLTHAccountToolsDocument(one).merged(with: ATHLTHAccountToolsDocument(two))
        XCTAssertEqual(Set(merged.races.map(\.name)), ["Felles", "En", "To"])
        XCTAssertEqual(merged.applied(to: one).gearRules, two.gearRules)
        XCTAssertNil(merged.applied(to: one).lastLoadWarning)
    }
}
