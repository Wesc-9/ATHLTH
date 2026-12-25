import Foundation
import SwiftUI

private struct ATHLTHExportPreferences: Codable {
    let trainingDeviceProvider: String
    let measurement: String
    let defaultActivityVisibility: String
    let hideRouteStartAndEnd: Bool
    let preferredWorkoutCapture: String
    let defaultStrengthTracking: String
    let autoPublishCompletedWorkouts: Bool
    let backgroundHealthSyncEnabled: Bool
}

/// Everything the athlete has made or saved in ATHLTH. Measurements that come
/// from Apple Health or a watch are left out, as in a cloud backup.
private struct ATHLTHDataExportEnvelope: Codable {
    let schemaVersion: Int
    let exportedAt: Date
    let profile: UserProfile
    let activePlan: TrainingPlan?
    let scheduledPlans: [TrainingPlan]
    let planTemplates: [TrainingPlan]
    let singleWorkouts: [PlannedSession]
    let savedWorkoutTemplates: [PlannedSession]
    let savedRoutes: [TrainingRoute]
    let trainingPlaces: [ATHLTHTrainingPlace]
    let ownExercises: [Exercise]
    let ownIntervals: [ATHLTHWorkoutMainSection]
    let ownRunningWorkouts: [RunningWorkoutTemplate]
    let goals: [ATHLTHGoal]
    let strengthWorkouts: [StrengthWorkoutLog]
    let runsAndWalks: [PhoneWorkout]
    let gear: [ProfileGearItem]
    let pets: [ATHLTHPet]
    let racesAndGearService: ATHLTHAccountToolsDocument?
    let trainingProfile: ATHLTHTrainingProfile
    let socialPrivacy: SocialPrivacySettings?
    let preferences: ATHLTHExportPreferences
    let note: String
}

struct ATHLTHDataExportView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var goals: GoalStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var exercises: ExerciseLibraryStore
    @EnvironmentObject private var running: RunningWorkoutLibraryStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var pets: ATHLTHPetStore

    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var isPreparing = false

    private static let filePrefix = "ATHLTH-export-"

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ATHLTHSettingsScreen(
            title: tr("Export data", "Eksporter data"),
            subtitle: tr("Get a copy of what you have made and saved in ATHLTH.",
                         "Få en kopi av det du har laget og lagret i ATHLTH.")
        ) {
            exportGroup
            contentsGroup
            missingGroup
        }
        .onChange(of: session.profile.userID) { _, _ in exportURL = nil }
    }

    private var exportGroup: some View {
        PremiumSettingsCard {
            if let exportURL {
                ShareLink(item: exportURL) {
                    exportRow("square.and.arrow.up", tr("Share or save the file", "Del eller lagre filen"),
                              tr("The copy is ready", "Kopien er klar"))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Task { await prepareExport() }
                } label: {
                    exportRow("arrow.down.doc", tr("Make a copy", "Lag en kopi"),
                              tr("One file you can save or send", "Én fil du kan lagre eller sende"))
                }
                .buttonStyle(.plain)
                .disabled(isPreparing || !session.signedIn)
                .accessibilityIdentifier("athlth-data-export-prepare")
            }
            if let exportError {
                Text(exportError).font(.caption).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 14)
            }
        }
    }

    private var contentsGroup: some View {
        ATHLTHSettingsGroup(title: tr("Included", "Dette er med")) {
            PremiumSettingsCard {
                item("calendar", tr("Plans and workouts", "Planer og økter"),
                     tr("With meeting points and notes", "Med møtepunkter og notater"))
                SettingsDivider()
                item("dumbbell", tr("Your own exercises", "Egne øvelser"),
                     tr("Intervals and running workouts too", "Også intervaller og løpeøkter"))
                SettingsDivider()
                item("map", tr("Routes and training places", "Ruter og treningssteder"), nil)
                SettingsDivider()
                item("target", tr("Goals", "Mål"), nil)
                SettingsDivider()
                item("figure.run", tr("Completed workouts", "Fullførte økter"),
                     tr("Strength, and runs and walks recorded on iPhone", "Styrke, og løpe- og gåturer registrert på iPhone"))
                SettingsDivider()
                item("person.crop.circle", tr("Profile, gear and pets", "Profil, utstyr og kjæledyr"),
                     tr("With training profile and settings", "Med treningsprofil og innstillinger"))
            }
        }
    }

    private var missingGroup: some View {
        ATHLTHSettingsGroup(title: tr("Not included", "Dette er ikke med")) {
            PremiumSettingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("Heart rate, calories and GPS tracks. You find them in the Health app, which has its own export.",
                            "Puls, kalorier og GPS-spor. Dem finner du i Helse-appen, som har sin egen eksport."))
                    Text(tr("The cycle diary, exercise pictures and videos.",
                            "Syklusdagboken, øvelsesbilder og videoer."))
                    Text(tr("Posts, comments and messages. Write to \(ATHLTHLegalIdentity.supportContactEmail) to get a copy.",
                            "Innlegg, kommentarer og meldinger. Skriv til \(ATHLTHLegalIdentity.supportContactEmail) for å få en kopi."))
                }
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
    }

    private func exportRow(_ icon: String, _ title: String, _ subtitle: String) -> some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep, iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: title, subtitle: subtitle) {
            if isPreparing {
                ProgressView()
            } else {
                Image(systemName: "chevron.right").foregroundStyle(ATHLTHTheme.mutedText.opacity(0.72))
            }
        }
    }

    private func item(_ icon: String, _ title: String, _ subtitle: String?) -> some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep, iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: title, subtitle: subtitle) { EmptyView() }
            .accessibilityElement(children: .combine)
    }

    @MainActor
    private func prepareExport() async {
        guard !isPreparing, session.signedIn else { return }
        isPreparing = true
        exportError = nil
        defer { isPreparing = false }
        // Let the progress indicator appear before a long history is written.
        try? await Task.sleep(for: .milliseconds(150))
        let owner = session.profile.userID
        if gear.items.isEmpty { await gear.refresh() }
        if pets.pets.isEmpty { await pets.refresh() }
        guard session.signedIn, session.profile.userID == owner else { return }

        do {
            let data = try Self.encode(makeEnvelope())
            Self.removeEarlierExports()
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let filename = Self.filePrefix + formatter.string(from: Date()) + ".json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            exportURL = url
        } catch {
            exportError = tr("The copy could not be made: \(error.localizedDescription)",
                             "Kopien kunne ikke lages: \(error.localizedDescription)")
        }
    }

    private func makeEnvelope() -> ATHLTHDataExportEnvelope {
        let owner = session.profile.userID
        let strengthWorkouts = strength.recordingAccountID == owner
            ? strength.workoutHistory.map(TrainingBackupPayload.withoutHealthMeasurements) : []
        let runsAndWalks = phone.recordingAccountID == owner
            ? phone.history.map(TrainingBackupPayload.withoutTracksAndMeasurements) : []
        let ownExercises = exercises.libraryOwnerID == owner ? exercises.customExercises.map(\.exercise) : []
        let ownRunningWorkouts = running.libraryOwnerID == owner ? running.customTemplates : []
        let tools = AccountLocalStorage.read(AthleteToolsData.self, name: "athleteTools", userID: owner)
        return ATHLTHDataExportEnvelope(
            schemaVersion: 4,
            exportedAt: Date(),
            profile: session.profile,
            activePlan: session.activePlan,
            scheduledPlans: session.scheduledPlans,
            planTemplates: session.planTemplates,
            singleWorkouts: session.standalonePlannedSessions,
            savedWorkoutTemplates: session.savedWorkoutTemplates,
            savedRoutes: session.savedRoutes,
            trainingPlaces: ATHLTHTrainingPlaceFavorites.load(userID: owner),
            ownExercises: ownExercises,
            ownIntervals: ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner),
            ownRunningWorkouts: ownRunningWorkouts,
            goals: goals.ownerAccountID == owner ? goals.goals : [],
            strengthWorkouts: strengthWorkouts,
            runsAndWalks: runsAndWalks,
            gear: gear.items,
            pets: pets.pets,
            racesAndGearService: tools.map { ATHLTHAccountToolsDocument($0) },
            trainingProfile: ATHLTHTrainingProfile.load(userID: owner),
            socialPrivacy: social.privacy,
            preferences: ATHLTHExportPreferences(
                trainingDeviceProvider: settings.trainingDeviceProvider.rawValue,
                measurement: settings.measurementPreference.rawValue,
                defaultActivityVisibility: settings.defaultActivityVisibility.rawValue,
                hideRouteStartAndEnd: settings.hideRouteStartAndEnd,
                preferredWorkoutCapture: settings.preferredWorkoutCapture.rawValue,
                defaultStrengthTracking: settings.defaultStrengthTracking.rawValue,
                autoPublishCompletedWorkouts: settings.autoPublishCompletedWorkouts,
                backgroundHealthSyncEnabled: settings.backgroundHealthSyncEnabled
            ),
            note: "Data made or saved in ATHLTH. Heart rate, calories, GPS tracks, Apple Health data, pictures, videos, the cycle diary, posts, comments and messages are not part of this file."
        )
    }

    private static func encode(_ envelope: ATHLTHDataExportEnvelope) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        // One odd measurement must not stop the whole copy.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(envelope)
    }

    /// An export holds private data, so an earlier copy is not left behind.
    private static func removeEarlierExports() {
        let folder = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(filePrefix) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
