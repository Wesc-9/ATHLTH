import SwiftUI

/// Stores that publish many times per second or minute while training or
/// playing music. Home needs them to start and open workouts, but only a few
/// of their values are visible. Home therefore redraws when `state` changes,
/// not on every tick.
struct ATHLTHHomeLiveStores: Equatable {
    struct State: Equatable {
        var phoneAccount: UUID?
        var phoneWorkoutID: UUID?
        var phonePlannedID: UUID?
        var phoneSession: String
        var phonePendingLaunch: Bool
        var phoneRecovered: Bool
        var phoneHistoryRevision: UInt64
        var mirrorActive: Bool
        var mirrorMinimized: Bool
        var mirrorOwner: UUID?
        var mirrorPlannedID: UUID?
        var mirrorSession: String
    }

    let phone: IPhoneWorkoutStore
    let mirroring: WorkoutMirroringStore
    let spotify: SpotifyPlaybackStore
    let ghostRace: GhostRaceStore
    let state: State

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.phone === rhs.phone && lhs.mirroring === rhs.mirroring &&
            lhs.spotify === rhs.spotify && lhs.ghostRace === rhs.ghostRace &&
            lhs.state == rhs.state
    }

    @MainActor
    init(phone: IPhoneWorkoutStore, mirroring: WorkoutMirroringStore,
         spotify: SpotifyPlaybackStore, ghostRace: GhostRaceStore) {
        self.phone = phone
        self.mirroring = mirroring
        self.spotify = spotify
        self.ghostRace = ghostRace
        let snapshot = mirroring.snapshot
        state = State(
            phoneAccount: phone.recordingAccountID,
            phoneWorkoutID: phone.active?.id,
            phonePlannedID: phone.active?.plannedSessionID,
            phoneSession: String(describing: phone.activeSessionState),
            phonePendingLaunch: phone.hasPendingLaunch,
            phoneRecovered: phone.hasRecoveredActiveWorkout,
            phoneHistoryRevision: phone.historyRevision,
            mirrorActive: mirroring.hasActiveMirroredWorkout,
            mirrorMinimized: mirroring.isUserMinimized,
            mirrorOwner: snapshot?.accountOwnerID,
            mirrorPlannedID: snapshot?.plannedCalendarSessionID,
            mirrorSession: String(describing: snapshot?.state)
        )
    }
}

private struct ATHLTHHomeLiveStoresKey: EnvironmentKey {
    static let defaultValue: ATHLTHHomeLiveStores? = nil
}

extension EnvironmentValues {
    var homeLiveStores: ATHLTHHomeLiveStores? {
        get { self[ATHLTHHomeLiveStoresKey.self] }
        set { self[ATHLTHHomeLiveStoresKey.self] = newValue }
    }
}

/// Observes the live stores on Home's behalf and hands down the summary.
struct ATHLTHHomeLiveStoresModifier: ViewModifier {
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var mirroring: WorkoutMirroringStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var ghostRace: GhostRaceStore

    func body(content: Content) -> some View {
        content.environment(\.homeLiveStores, ATHLTHHomeLiveStores(
            phone: phone, mirroring: mirroring, spotify: spotify, ghostRace: ghostRace
        ))
    }
}
