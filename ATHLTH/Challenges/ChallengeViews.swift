import CoreLocation
import MapKit
import PhotosUI
import SwiftUI
import UIKit

/// Challenge reuses the Training Plan visual language rather than carrying
/// its own green/blue palette or heavier card treatments.
private enum ChallengePlanTheme {
    static let canvas = ATHLTHPlanDesign.canvas
    static let ink = ATHLTHPlanDesign.ink
    static let secondary = ATHLTHPlanDesign.secondaryInk
    static let gold = ATHLTHPlanDesign.accent
    static let line = ATHLTHPlanDesign.outline
    static let soft = ATHLTHTheme.cardWarm.opacity(0.54)
    static let radius = ATHLTHPlanDesign.cardRadius
}

struct ProfileChallengesSection: View {
    @EnvironmentObject private var challenges: ChallengeStore

    @State private var showingCreate = false

    private var highlighted: [ATHLTHChallenge] {
        Array(
            challenges.visibleChallenges
                .filter {
                    $0.status == .active ||
                    $0.status == .upcoming ||
                    $0.status == .invited
                }
                .prefix(2)
        )
    }

    var body: some View {
        ATHLTHPlanSurface {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "CHALLENGES", norwegian: "UTFORDRINGER"
                    ))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.8)
                    .foregroundStyle(ChallengePlanTheme.gold)
                    Text(ATHLTHLocalization.choose(
                        english: "Your friends, your goals, your progress.",
                        norwegian: "Dine venner, dine mål, din fremgang."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ChallengePlanTheme.secondary)
                }

                Spacer()

                NavigationLink {
                    ChallengeHubView()
                } label: {
                    Text("View All")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accent)
                }

                Button {
                    showingCreate = true
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.bold())
                        .frame(width: 32, height: 32)
                        .background(ATHLTHTheme.accent.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
            }

            if highlighted.isEmpty {
                HStack(spacing: 13) {
                    Image(systemName: "person.2.badge.plus")
                        .font(.title2)
                        .foregroundStyle(ATHLTHTheme.accent)
                        .frame(width: 42, height: 42)
                        .background(ATHLTHTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Challenge your friends")
                            .font(.subheadline.weight(.semibold))
                        Text("Running, routes, strength and meet-up sessions.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(.top, 12)
            } else {
                VStack(spacing: 10) {
                    ForEach(highlighted) { challenge in
                        NavigationLink {
                            ChallengeDetailView(challengeID: challenge.id)
                        } label: {
                            ChallengeCompactRow(challenge: challenge)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
            }
        }
        .sheet(isPresented: $showingCreate) {
            ATHLTHCompetitionEntryView()
        }
    }
}

struct ChallengeCompactRow: View {
    let challenge: ATHLTHChallenge

    var body: some View {
        HStack(spacing: 12) {
            ChallengeCoverArtworkView(
                sport: challenge.sport,
                artworkName: challenge.rules.coverArtworkName,
                remoteURL: challenge.rules.coverImageURL
            )
            .frame(width: 44, height: 44)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 13,
                    style: .continuous
                )
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(challenge.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(challenge.rules.scoring.title)
                    Text("·")
                    Text(statusText(challenge.status))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(challenge.participants.count)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Text("people")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Image(systemName: "chevron.right")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(
            Color.white,
            in: RoundedRectangle(cornerRadius: 17, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(ChallengePlanTheme.line, lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.035), radius: 9, y: 4)
    }

    private func statusText(_ status: ATHLTHChallengeStatus) -> String {
        switch status {
        case .draft: return "Draft"
        case .invited: return "Invited"
        case .upcoming: return "Upcoming"
        case .active: return "Live"
        case .completed: return "Finished"
        case .cancelled: return "Cancelled"
        }
    }
}

struct ChallengeHubView: View {
    @EnvironmentObject private var challenges: ChallengeStore
    @EnvironmentObject private var officialChallenges: OfficialWeeklyChallengeStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore

    @State private var showingCreate = false

    private var invitations: [ATHLTHChallenge] {
        challenges.incomingInvitations(
            for: session.profile.userID
        )
    }

    private var currentPersonal: [ATHLTHChallenge] {
        challenges.trainingChallenges(
            for: session.profile.userID
        )
    }

    private var finishedPersonal: [ATHLTHChallenge] {
        challenges.visibleChallenges.filter {
            $0.status == .completed ||
            $0.status == .cancelled
        }
    }

    private var officialHistory: [OfficialWeeklyChallenge] {
        officialChallenges.challenges
            .filter { $0.endsAt <= Date() }
            .sorted { $0.endsAt > $1.endsAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ATHLTHLocalization.choose(
                            english: "YOUR CHALLENGES",
                            norwegian: "DINE UTFORDRINGER"
                        ))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2.2)
                        .foregroundStyle(ChallengePlanTheme.gold)

                        Text(ATHLTHLocalization.choose(
                            english: "Challenges",
                            norwegian: "Utfordringer"
                        ))
                        .font(.system(size: 34, weight: .regular, design: .serif))
                        .foregroundStyle(ChallengePlanTheme.ink)

                        Text(ATHLTHLocalization.choose(
                            english: "Weekly goals, friend duels and routes.",
                            norwegian: "Ukens mål, vennedueller og ruter."
                        ))
                        .font(.subheadline)
                        .foregroundStyle(ChallengePlanTheme.secondary)
                    }

                    Spacer(minLength: 4)

                    Button {
                        showingCreate = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 43, height: 43)
                            .background(ChallengePlanTheme.ink, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Create challenge", norwegian: "Opprett utfordring"
                    ))
                }

                if let weekly = officialChallenges.activeChallenge {
                    sectionTitle("ATHLTH Weekly")

                    OfficialWeeklyChallengeCard(
                        challenge: weekly,
                        profiles:
                            social.visibleProfiles +
                            social.mutualFollows
                    )
                }

                if !officialChallenges.upcomingChallenges.isEmpty {
                    sectionTitle("Coming Up")

                    VStack(spacing: 10) {
                        ForEach(
                            officialChallenges.upcomingChallenges.prefix(4)
                        ) { challenge in
                            NavigationLink {
                                OfficialWeeklyChallengeDetailView(
                                    challengeID: challenge.id
                                )
                            } label: {
                                officialRow(
                                    challenge,
                                    status: "Upcoming"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !invitations.isEmpty {
                    sectionTitle("Invitations")

                    ForEach(invitations) { challenge in
                        NavigationLink {
                            ChallengeDetailView(
                                challengeID: challenge.id
                            )
                        } label: {
                            ChallengeHeroCard(
                                challenge: challenge
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !currentPersonal.isEmpty {
                    sectionTitle("Your Challenges")

                    ForEach(currentPersonal) { challenge in
                        NavigationLink {
                            ChallengeDetailView(
                                challengeID: challenge.id
                            )
                        } label: {
                            ChallengeHeroCard(
                                challenge: challenge
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !officialHistory.isEmpty ||
                    !finishedPersonal.isEmpty {
                    sectionTitle("History")

                    VStack(spacing: 10) {
                        ForEach(officialHistory.prefix(8)) {
                            challenge in
                            NavigationLink {
                                OfficialWeeklyChallengeDetailView(
                                    challengeID: challenge.id
                                )
                            } label: {
                                officialRow(
                                    challenge,
                                    status:
                                        officialChallenges.isCompleted(
                                            challenge.id
                                        )
                                        ? "Completed"
                                        : "Finished"
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(finishedPersonal) { challenge in
                            NavigationLink {
                                ChallengeDetailView(
                                    challengeID: challenge.id
                                )
                            } label: {
                                ChallengeCompactRow(
                                    challenge: challenge
                                )
                                .padding()
                                .background(
                                    Color(
                                        .secondarySystemGroupedBackground
                                    ),
                                    in: RoundedRectangle(
                                        cornerRadius: 20
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if officialChallenges.challenges.isEmpty &&
                    challenges.visibleChallenges.isEmpty {
                    ContentUnavailableView(
                        "No challenges yet",
                        systemImage: "figure.run.circle",
                        description: Text(
                            "The next ATHLTH Weekly challenge will appear here. You can also create a challenge with friends."
                        )
                    )
                    .padding(.vertical, 50)
                }
            }
            .padding()
        }
        .background(ChallengePlanTheme.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Challenges", norwegian: "Utfordringer"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            challenges.refreshStatuses()
            await officialChallenges.refresh()
            await officialChallenges.syncCompletionState(
                workouts: health.workouts
            )
        }
        .task(id: health.workouts.map(\.id)) {
            await officialChallenges.syncCompletionState(
                workouts: health.workouts
            )
        }
        .sheet(isPresented: $showingCreate) {
            ATHLTHCompetitionEntryView()
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.8)
            .foregroundStyle(ChallengePlanTheme.gold)
            .padding(.top, 4)
    }

    private func officialRow(
        _ challenge: OfficialWeeklyChallenge,
        status: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: challenge.kind.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 42, height: 42)
                .background(
                    Color.orange.opacity(0.09),
                    in: RoundedRectangle(
                        cornerRadius: 12,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(challenge.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(
                    challenge.kind.targetText(
                        challenge.targetValue
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(status)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        status == "Completed"
                            ? ChallengePlanTheme.gold
                            : Color.orange
                    )

                Text(
                    challenge.startsAt.formatted(
                        .dateTime.month(.abbreviated).day()
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Image(systemName: "chevron.right")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
        )
    }
}

struct ChallengeHeroCard: View {
    let challenge: ATHLTHChallenge

    private var statusLabel: String {
        if challenge.scoringStartDate == nil &&
           challenge.status != .completed &&
           challenge.status != .cancelled {
            return ATHLTHLocalization.choose(
                english: "AWAITING ACCEPTANCE",
                norwegian: "VENTER PÅ AKSEPT"
            )
        }
        switch challenge.status {
        case .active:
            return ATHLTHLocalization.choose(english: "ACTIVE", norwegian: "AKTIV")
        case .upcoming:
            return ATHLTHLocalization.choose(english: "UPCOMING", norwegian: "KOMMENDE")
        case .completed:
            return ATHLTHLocalization.choose(english: "FINISHED", norwegian: "AVSLUTTET")
        case .cancelled:
            return ATHLTHLocalization.choose(english: "CANCELLED", norwegian: "AVLYST")
        case .draft, .invited:
            return ATHLTHLocalization.choose(english: "INVITATION", norwegian: "INVITASJON")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                ChallengeCoverArtworkView(
                    sport: challenge.sport,
                    artworkName: challenge.rules.coverArtworkName,
                    remoteURL: challenge.rules.coverImageURL
                )
                .frame(height: 116)
                .clipped()

                LinearGradient(
                    colors: [.black.opacity(0.35), .clear],
                    startPoint: .top, endPoint: .bottom
                )

                HStack(spacing: 8) {
                    Label(statusLabel, systemImage: challenge.status == .active
                        ? "dot.radiowaves.left.and.right" : "clock")
                    Spacer(minLength: 4)
                    if challenge.rulesAreLocked {
                        Image(systemName: "lock.fill")
                            .accessibilityLabel(ATHLTHLocalization.choose(
                                english: "Rules locked", norwegian: "Regler låst"
                            ))
                    }
                }
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
                .padding(15)
            }
            .frame(height: 116)
            .clipped()

            VStack(alignment: .leading, spacing: 9) {
                Text(challenge.title)
                    .font(.system(size: 24, weight: .regular, design: .serif))
                    .foregroundStyle(ChallengePlanTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let summary = challenge.rules.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(ChallengePlanTheme.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 9) {
                    Label(challenge.rules.scoring.title,
                          systemImage: challenge.sport.systemImage)
                    Spacer(minLength: 4)
                    Label("\(challenge.participants.count)",
                          systemImage: "person.2.fill")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ChallengePlanTheme.secondary)
            }
            .padding(17)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: ChallengePlanTheme.radius,
                                    style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ChallengePlanTheme.radius,
                             style: .continuous)
                .stroke(ChallengePlanTheme.line, lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.035), radius: 9, y: 4)
    }
}
struct ChallengeCoverArtworkView: View {
    let sport: ATHLTHChallengeSport
    let artworkName: String?
    let remoteURL: String?

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let remoteURL,
                   let url = URL(string: remoteURL) {
                    ATHLTHStorageImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            coverImage(image, size: proxy.size)
                        case .empty:
                            ZStack {
                                fallback
                                ProgressView().tint(.white)
                            }
                        case .failure:
                            fallback
                        @unknown default:
                            fallback
                        }
                    }
                } else if let artworkName,
                          !artworkName.isEmpty {
                    coverImage(
                        Image(artworkName),
                        size: proxy.size
                    )
                } else {
                    fallback
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .clipped()
    }

    private func coverImage(
        _ image: Image,
        size: CGSize
    ) -> some View {
        image
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private var fallback: some View {
        LinearGradient(
            colors: {
                switch sport {
                case .running:
                    return [
                        Color(red: 0.20, green: 0.26, blue: 0.36),
                        Color(red: 0.34, green: 0.43, blue: 0.57)
                    ]
                case .walking:
                    return [
                        Color(red: 0.20, green: 0.34, blue: 0.30),
                        Color(red: 0.42, green: 0.55, blue: 0.43)
                    ]
                case .strength:
                    return [
                        Color(red: 0.26, green: 0.27, blue: 0.31),
                        Color(red: 0.43, green: 0.37, blue: 0.31)
                    ]
                case .heartRate:
                    return [
                        Color(red: 0.28, green: 0.31, blue: 0.40),
                        Color(red: 0.42, green: 0.30, blue: 0.38)
                    ]
                }
            }(),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private enum ChallengeCreationSelectionSheet:
    String,
    Identifiable {
    case sport
    case scoring
    case course
    case verification
    case visibility

    var id: String { rawValue }
}


/// Participant caption: show actual usernames rather than full names.
/// Direct duels use "user1 vs user2". Groups show up to three names and
/// then "med flere" / "and others" without overflowing the preview card.
enum ATHLTHChallengePreviewPeople {
    static func label(creatorName: String, invitedNames: [String]) -> String {
        let fallback = ATHLTHLocalization.choose(
            english: "Athlete", norwegian: "Utøver"
        )
        let names = ([creatorName] + invitedNames).map { raw -> String in
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            return String((clean.isEmpty ? fallback : clean).prefix(22))
        }
        // Up to three participants are shown as an explicit versus line.
        // For larger groups, keep only three usernames plus an overflow label.
        if names.count <= 3 {
            return names.joined(separator: " vs ")
        }
        return names.prefix(3).joined(separator: ", ") + " " +
            ATHLTHLocalization.choose(
                english: "and others", norwegian: "og flere"
            )
    }
}

/// Local, per-account unfinished challenge. Saving the selected running
/// template prevents a background/foreground round trip from resetting the
/// entire interval challenge composer.
struct ATHLTHChallengeCreationDraft: Codable {
    var title: String
    var summary: String
    var sport: ATHLTHChallengeSport
    var scoring: ATHLTHChallengeScoring
    var runningFocus: ATHLTHChallengeRunningFocus
    var runningComparison: ATHLTHChallengeRunningComparison
    var runningTemplateID: UUID?
    var runningVenue: ATHLTHChallengeRunningVenue
    var invited: [ChallengeParticipant]
    var startsAt: Date
    var endsAt: Date
    var hasEnd: Bool
    var coverArtwork: String
    var allowMultipleAttempts: Bool
}

struct ChallengeCreationView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var challenges: ChallengeStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore

    let preselectedFriends: [SocialProfileCard]
    let preselectedRouteID: UUID?
    let preselectedDistanceKm: Double?
    let preselectedSport: ATHLTHChallengeSport?
    let changeProposalFor: ATHLTHChallenge?

    init(
        preselectedFriends: [SocialProfileCard] = [],
        preselectedRouteID: UUID? = nil,
        preselectedDistanceKm: Double? = nil,
        preselectedSport: ATHLTHChallengeSport? = nil,
        changeProposalFor: ATHLTHChallenge? = nil
    ) {
        self.preselectedFriends = preselectedFriends
        self.preselectedRouteID = preselectedRouteID
        self.preselectedDistanceKm = preselectedDistanceKm
        self.preselectedSport = preselectedSport
        self.changeProposalFor = changeProposalFor

        _selectedRouteID = State(initialValue:
            changeProposalFor?.rules.route?.routeID ?? preselectedRouteID
        )
        if let challenge = changeProposalFor {
            let r = challenge.rules
            _sport = State(initialValue: challenge.sport)
            _scoring = State(initialValue: r.scoring == .fastestRoute
                ? .fastestDistance : r.scoring)
            _runningFocus = State(initialValue: r.runningFocus ?? .standard)
            _runningComparison = State(
                initialValue: r.runningComparison ?? .fastestWork
            )
            _intervalRunVenue = State(initialValue: r.runningVenue)
            _runningTemplateID = State(initialValue: r.runningTemplateID)
            _runningMinimumRepetitions = State(
                initialValue: r.runningMinimumRepetitions ?? 3
            )
            _hillMinimumClimbMeters = State(
                initialValue: r.hillMinimumClimbMeters ?? 8
            )
            _title = State(initialValue: challenge.title)
            _challengeSummary = State(initialValue: r.summary ?? "")
            _selectedCoverArtworkName = State(initialValue:
                r.coverArtworkName ?? "GoalRunning")
            _coverWasManuallySelected = State(initialValue: true)
            _targetDistanceKm = State(initialValue:
                (r.targetDistanceMeters ?? 5000) / 1000)
            _targetDurationMinutes = State(initialValue:
                (r.targetDurationSeconds ?? 3600) / 60)
            _timeBasis = State(initialValue: r.timeBasis)
            _usesSpecificRoute = State(initialValue: r.route != nil)
            _gpsRequired = State(initialValue: r.gpsRequired)
            _routeMatchPercent = State(initialValue:
                r.minimumRouteMatchPercent ?? 90)
            _distanceTolerancePercent = State(initialValue:
                r.distanceTolerancePercent ?? 2)
            _startFinishToleranceMeters = State(initialValue:
                r.startFinishToleranceMeters ?? 100)
            _routeDirection = State(initialValue: r.routeDirection ?? .sameDirection)
            _attemptPolicy = State(initialValue: r.attemptPolicy ?? .best)
            _attemptLimit = State(initialValue: r.maximumAttempts ?? 0)
            _allowTreadmill = State(initialValue: r.allowTreadmill ?? false)
            _allowTargetGhost = State(initialValue: r.allowTargetGhost ?? true)
            _allowLiveGhost = State(initialValue: r.allowLiveGhost ?? true)
            _advancedRules = State(initialValue: true)
            _heartRateZone = State(initialValue: r.heartRateZone ?? 5)
            _heartRateAggregation = State(initialValue:
                r.heartRateAggregation ?? .totalChallenge)
            _exerciseName = State(initialValue: r.exerciseName ?? "")
            _requiredWeightEnabled = State(initialValue:
                r.fixedWeightKilograms != nil)
            _requiredWeightKg = State(initialValue:
                r.fixedWeightKilograms ?? 80)
            _verificationPolicy = State(initialValue:
                challenge.sport == .strength ? .manualAllowed : r.verificationPolicy
            )
            _startsAt = State(initialValue: r.startsAt)
            _hasEnd = State(initialValue: r.endsAt != nil)
            _endsAt = State(initialValue: r.endsAt ??
                Calendar.current.date(byAdding: .day, value: 7,
                                      to: r.startsAt) ?? r.startsAt)
            _allowMultipleAttempts = State(initialValue: r.allowMultipleAttempts)
            _invitees = State(initialValue: challenge.participants.filter {
                $0.state != .creator
            })
            // Older same-workout agreements remain readable, but editing
            // offers only an explicit physical meetup.
            _meetupEnabled = State(initialValue:
                r.trainTogetherMode == .physical || r.meetup != nil)
            _meetupPlaceName = State(initialValue: r.meetup?.placeName ?? "")
            _meetupAt = State(initialValue: r.meetup?.scheduledAt ?? r.startsAt)
            if let meetup = r.meetup {
                _meetupCoordinate = State(initialValue:
                    CLLocationCoordinate2D(latitude: meetup.latitude,
                                           longitude: meetup.longitude))
            }
        }

        if changeProposalFor == nil,
           let distance = preselectedDistanceKm,
           distance.isFinite,
           (0.1...500).contains(distance) {
            _targetDistanceKm = State(initialValue: distance)
            _sport = State(initialValue: .running)
            _scoring = State(initialValue: .fastestDistance)
            _verificationPolicy = State(initialValue: .verifiedRequired)
        }

        if changeProposalFor == nil, preselectedSport == .strength {
            _sport = State(initialValue: .strength)
            _scoring = State(initialValue: .heaviestWeight)
            _selectedCoverArtworkName = State(initialValue: "GoalStrength")
            _verificationPolicy = State(initialValue: .manualAllowed)
        }

        if changeProposalFor == nil, preselectedRouteID != nil {
            _step = State(initialValue: 0)
            _sport = State(initialValue: .running)
            _scoring = State(initialValue: .fastestDistance)
            _usesSpecificRoute = State(initialValue: true)
            _gpsRequired = State(initialValue: true)
            _verificationPolicy = State(
                initialValue: .verifiedRequired
            )
        }
    }

    @State private var step = 0
    @State private var sport: ATHLTHChallengeSport = .running
    @State private var scoring: ATHLTHChallengeScoring = .fastestDistance
    @State private var runningFocus: ATHLTHChallengeRunningFocus = .standard
    @State private var runningComparison: ATHLTHChallengeRunningComparison = .fastestWork
    @State private var intervalRunVenue: ATHLTHChallengeRunningVenue = .outdoor
    @State private var runningTemplateID: UUID?
    @State private var runningMinimumRepetitions = 3
    @State private var hillMinimumClimbMeters = 8.0
    @State private var showingRunningTemplatePicker = false
    @State private var showingCustomRunningBuilder = false
    @State private var recoveredDraftSport: ATHLTHChallengeSport?
    @State private var recoveredDraftFocus: ATHLTHChallengeRunningFocus?
    @State private var completedOrCancelledDraft = false
    @State private var title = ""
    @State private var challengeSummary = ""
    @State private var selectedCoverArtworkName = "GoalRunning"
    @State private var selectedCoverPhoto: PhotosPickerItem?
    @State private var selectedCoverImageData: Data?
    @State private var challengeImageExpanded = false
    @State private var coverWasManuallySelected = false

    @State private var targetDistanceKm = 5.0
    @State private var targetDurationMinutes = 60.0
    @State private var timeBasis: ChallengeTimeBasis = .elapsed
    @State private var selectedRouteID: UUID?
    @State private var usesSpecificRoute = false
    @State private var gpsRequired = true
    @State private var routeMatchPercent = 90.0
    @State private var distanceTolerancePercent = 2.0
    @State private var startFinishToleranceMeters = 100.0
    @State private var routeDirection:
        ChallengeRouteDirection = .sameDirection
    @State private var attemptPolicy:
        ChallengeAttemptPolicy = .best
    @State private var attemptLimit = 0
    @State private var allowTreadmill = false
    @State private var allowTargetGhost = true
    @State private var allowLiveGhost = true
    @State private var advancedRules = false

    @State private var heartRateZone = 5
    @State private var heartRateAggregation:
        ChallengeHeartRateAggregation = .totalChallenge

    @State private var exerciseName = ""
    @State private var selectedExerciseID: UUID?
    @State private var requiredWeightEnabled = false
    @State private var requiredWeightKg = 80.0
    @State private var verificationPolicy: ChallengeVerificationPolicy = .verifiedPreferredManualAllowed

    // Give the recipient a real window to review or negotiate the rules.
    // The backend locks rule changes at the scheduled start time.
    @State private var startsAt = Calendar.current.date(
        byAdding: .day, value: 1, to: Date()
    ) ?? Date().addingTimeInterval(86_400)
    @State private var hasEnd = true
    @State private var endsAt = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @State private var allowMultipleAttempts = true

    @State private var invitees: [ChallengeParticipant] = []

    @State private var meetupEnabled = false
    @State private var meetupPlaceName = ""
    @State private var meetupPlaceAddress = ""
    @State private var meetupAt = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var meetupCoordinate: CLLocationCoordinate2D?
    @State private var mapPosition: MapCameraPosition = .automatic
    @StateObject private var meetupSearch =
        MeetupLocationSearchStore()
    @State private var activeSelectionSheet:
        ChallengeCreationSelectionSheet?

    // Direct challenges are participant-only until an athlete explicitly
    // publishes a completed result to their own activity feed.
    @State private var visibility: ProfileVisibility = .privateOnly
    @State private var shareToCommunity = false
    @State private var creatingChallenge = false
    @State private var createError: String?
    @State private var showingInvitePicker = false
    @State private var showingExercisePicker = false
    @State private var exerciseSearchQuery = ""

    private var clubForest: Color { ChallengePlanTheme.ink }
    private var clubEmerald: Color { ChallengePlanTheme.gold }
    private var clubMint: Color { ChallengePlanTheme.soft }

    var body: some View {
        NavigationStack {
            ATHLTHTrainDeferredContent(makeContent: { makeChallengeEditor() })
        }
    }

    // Build 153 crashed in the Swift runtime while resolving the concrete
    // generic type of the four combined sections in this ScrollView.
    // Opaque properties alone do not form a runtime metadata boundary.
    // Defer each section to its own body with a concrete AnyView result.
    @inline(never)
    private func makeChallengeEditor() -> AnyView {
        AnyView(challengeEditorWithSheets)
    }

    @inline(never)
    private func makeCreationHero() -> AnyView { AnyView(creationHero) }

    @inline(never)
    private func makeCreationChallenge() -> AnyView { AnyView(creationChallengeSection) }

    @inline(never)
    private func makeCreationRules() -> AnyView { AnyView(creationRulesSection) }

    @inline(never)
    private func makeCreationParticipants() -> AnyView { AnyView(creationParticipantsSection) }

    @inline(never)
    private func makeSportRules() -> AnyView {
        switch sport {
        case .running: return AnyView(creationRunningRules)
        case .walking: return AnyView(creationWalkingRules)
        case .strength: return AnyView(creationStrengthRules)
        case .heartRate: return AnyView(creationHeartRateRules)
        }
    }

    private var challengeEditorCore: some View {
            ZStack {
                ChallengePlanTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        ATHLTHTrainDeferredContent(makeContent: { makeCreationHero() })
                        ATHLTHTrainDeferredContent(makeContent: { makeCreationChallenge() })
                        ATHLTHTrainDeferredContent(makeContent: { makeCreationRules() })
                        ATHLTHTrainDeferredContent(makeContent: { makeCreationParticipants() })
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(
                    .interactively
                )
                .accessibilityIdentifier("athlth-challenge-editor-scroll")
            }
            .athlthStablePresentationBoundary()
            .navigationTitle(
                changeProposalFor != nil
                    ? ATHLTHLocalization.choose(
                        english: "Propose changes", norwegian: "Foreslå endringer"
                    )
                    : preselectedRouteID == nil
                        ? ATHLTHLocalization.choose(
                            english: "Create Challenge", norwegian: "Opprett utfordring"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Challenge Route", norwegian: "Challenge-rute"
                        )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        completedOrCancelledDraft = true
                        removeCreationDraft()
                        dismiss()
                    }
                    .foregroundStyle(
                        clubForest
                    )
                    .accessibilityIdentifier("athlth-challenge-editor-cancel")
                }

                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button {
                        Task {
                            await createChallenge()
                        }
                    } label: {
                        Text(
                            changeProposalFor != nil
                                ? ATHLTHLocalization.choose(
                                    english: "Send proposal", norwegian: "Send forslag"
                                )
                                : creatingChallenge
                                ? ATHLTHLocalization.choose(
                                    english: "Creating…",
                                    norwegian: "Oppretter…"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Create",
                                    norwegian: "Opprett"
                                )
                        )
                        .font(
                            .subheadline
                                .weight(.semibold)
                        )
                    }
                    .disabled(
                        !creationIsValid ||
                        creatingChallenge
                    )
                }
            }
            .athlthStablePresentationBoundary()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                        .opacity(0.32)

                    Button {
                        Task {
                            await createChallenge()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if creatingChallenge {
                                ProgressView()
                                    .tint(.white)
                            }

                            Text(
                                changeProposalFor != nil
                                    ? ATHLTHLocalization.choose(
                                        english: "Send change proposal",
                                        norwegian: "Send endringsforslag"
                                    )
                                    : creatingChallenge
                                    ? ATHLTHLocalization.choose(
                                        english: "Creating…",
                                        norwegian: "Oppretter…"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Create challenge",
                                        norwegian: "Opprett utfordring"
                                    )
                            )
                            .font(.headline)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(
                            clubForest,
                            in: Capsule(
                                style: .continuous
                            )
                        )
                        .opacity(
                            creationIsValid &&
                            !creatingChallenge
                                ? 1
                                : 0.34
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(
                        !creationIsValid ||
                        creatingChallenge
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .background(.ultraThinMaterial)
            }
            .athlthStablePresentationBoundary()
    }

    private var challengeEditorWithLifecycle: some View {
        challengeEditorCore
            .task { await prepareChallengeCreation() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveCreationDraft() }
            }
            .onDisappear {
                saveCreationDraft()
            }
            .onChange(of: runningTemplateID) { _, _ in
                if runningFocus == .intervals &&
                   runningComparison == .completedRepeats &&
                   !(selectedRunningTemplate?.type == .custom &&
                     selectedRunningTemplate?.isBuiltIn == false) {
                    runningComparison = .mostWorkDistance
                }
                saveCreationDraft()
            }
            .onChange(of: runningFocus) { _, focus in
                if recoveredDraftFocus == focus {
                    recoveredDraftFocus = nil
                    return
                }
                recoveredDraftFocus = nil
                if focus != .standard {
                    runningTemplateID = nil
                    usesSpecificRoute = false
                    selectedRouteID = nil
                    runningComparison = focus == .intervals
                        ? .mostWorkDistance : .fastestWork
                    scoring = focus == .intervals
                        ? .farthestInTime : .fastestDistance
                    gpsRequired = focus == .hills ||
                        (focus == .intervals && intervalRunVenue == .outdoor)
                    allowTreadmill = focus == .intervals &&
                        intervalRunVenue != .outdoor
                } else {
                    scoring = .fastestDistance
                }
            }
            .onChange(of: intervalRunVenue) { _, venue in
                guard sport == .running && runningFocus == .intervals else { return }
                allowTreadmill = venue != .outdoor
                gpsRequired = venue == .outdoor
            }
            .onChange(of: runningComparison) { _, comparison in
                guard runningFocus != .standard else { return }
                if runningFocus == .intervals &&
                   comparison != .mostWorkDistance &&
                   !(comparison == .completedRepeats &&
                     selectedRunningTemplate?.type == .custom &&
                     selectedRunningTemplate?.isBuiltIn == false) {
                    runningComparison = .mostWorkDistance
                    scoring = .farthestInTime
                    return
                }
                scoring = comparison == .fastestWork
                    ? .fastestDistance : .farthestInTime
            }
            .athlthStablePresentationBoundary()
            .onChange(of: sport) { _, newSport in
                if recoveredDraftSport == newSport {
                    recoveredDraftSport = nil
                    return
                }
                recoveredDraftSport = nil
                if !coverWasManuallySelected &&
                    selectedCoverImageData == nil {
                    selectedCoverArtworkName =
                        defaultCoverArtwork(
                            for: newSport
                        )
                }

                switch newSport {
                case .running:
                    scoring =
                        .fastestDistance
                    verificationPolicy =
                        .verifiedRequired

                case .walking:
                    scoring =
                        .mostDistance
                    usesSpecificRoute =
                        false
                    selectedRouteID = nil
                    gpsRequired = false
                    allowTreadmill = false
                    allowTargetGhost = false
                    allowLiveGhost = false
                    verificationPolicy =
                        .verifiedRequired

                case .strength:
                    scoring =
                        .heaviestWeight
                    usesSpecificRoute =
                        false
                    selectedRouteID = nil
                    verificationPolicy =
                        .manualAllowed

                case .heartRate:
                    scoring =
                        .heartRateZoneTime
                    usesSpecificRoute =
                        false
                    selectedRouteID = nil
                    gpsRequired = false
                    verificationPolicy =
                        .verifiedRequired
                    allowMultipleAttempts =
                        true
                }
            }
            .onChange(
                of: selectedCoverPhoto
            ) { _, item in
                guard let item else {
                    return
                }

                Task {
                    guard let data =
                            try? await item
                                .loadTransferable(
                                    type: Data.self
                                ),
                          let image =
                            UIImage(data: data),
                          let jpeg =
                            image.jpegData(
                                compressionQuality:
                                    0.86
                            )
                    else {
                        await MainActor.run {
                            createError =
                                ATHLTHLocalization.choose(
                                    english:
                                        "The selected image could not be read.",
                                    norwegian:
                                        "Det valgte bildet kunne ikke leses."
                                )
                        }
                        return
                    }

                    await MainActor.run {
                        selectedCoverImageData =
                            jpeg
                        coverWasManuallySelected =
                            true
                    }
                }
            }
            .athlthStablePresentationBoundary()
            .sensoryFeedback(
                .selection,
                trigger: sport
            )
            .sensoryFeedback(
                .selection,
                trigger: scoring
            )
            .onChange(
                of: scoring
            ) { _, newScoring in
                guard sport == .running
                else {
                    return
                }

                verificationPolicy =
                    .verifiedRequired

                if newScoring !=
                    .fastestDistance {
                    usesSpecificRoute =
                        false
                    selectedRouteID = nil
                }
            }
            .onChange(
                of: usesSpecificRoute
            ) { _, enabled in
                if enabled {
                    gpsRequired = true
                    allowTreadmill =
                        false
                    allowTargetGhost =
                        true
                    allowLiveGhost =
                        true
                } else {
                    selectedRouteID =
                        nil
                }
            }
            .onChange(
                of: gpsRequired
            ) { _, required in
                if required {
                    allowTreadmill =
                        false
                }
            }
            .onChange(
                of: heartRateAggregation
            ) { _, aggregation in
                if aggregation ==
                    .totalChallenge {
                    allowMultipleAttempts =
                        true
                }
            }
            .onChange(
                of: selectedRouteID
            ) { _, routeID in
                guard
                    let routeID,
                    let route =
                        session.savedRoutes
                            .first(
                                where: {
                                    $0.id ==
                                        routeID
                                }
                            ),
                    let first =
                        route.coordinates
                            .first
                else {
                    return
                }

                meetupCoordinate =
                    CLLocationCoordinate2D(
                        latitude:
                            first.latitude,
                        longitude:
                            first.longitude
                    )
                mapPosition = .region(
                    MKCoordinateRegion(
                        center:
                            meetupCoordinate!,
                        span:
                            MKCoordinateSpan(
                                latitudeDelta:
                                    0.02,
                                longitudeDelta:
                                    0.02
                            )
                    )
                )
            }
    }

    private var challengeEditorWithSheets: some View {
        challengeEditorWithLifecycle
            .athlthStablePresentationBoundary()
            .sheet(
                isPresented:
                    $showingInvitePicker
            ) {
                creationInvitePicker
            }
            .sheet(isPresented: $showingExercisePicker) {
                strengthExercisePicker
            }
            .sheet(isPresented: $showingRunningTemplatePicker) {
                creationRunningTemplatePicker
            }
            .athlthStablePresentationBoundary()
            .sheet(isPresented: $showingCustomRunningBuilder) {
                RunningWorkoutBuilderView()
                    .environmentObject(runningLibrary)
            }
            .sheet(
                item:
                    $activeSelectionSheet
            ) { sheet in
                creationSelectionSheet(
                    sheet
                )
                .presentationDetents([
                    .medium,
                    .large
                ])
                .presentationDragIndicator(
                    .visible
                )
            }
            .alert(
                ATHLTHLocalization.choose(
                    english:
                        "Could not complete challenge",
                    norwegian:
                        "Kunne ikke fullføre utfordringen"
                ),
                isPresented: Binding(
                    get: {
                        createError != nil
                    },
                    set: { shown in
                        if !shown {
                            createError = nil
                        }
                    }
                )
            ) {
                Button(
                    "OK",
                    role: .cancel
                ) {
                    createError = nil
                }
            } message: {
                Text(createError ?? "")
            }
    }

    private var strengthExercisePicker: some View {
        NavigationStack {
            List {
                ForEach(exerciseLibrary.search(query: exerciseSearchQuery)) { entry in
                    Button {
                        // Preserve the canonical exercise name for consistent scoring.
                        exerciseName = entry.name
                        selectedExerciseID = entry.id
                        showingExercisePicker = false
                    } label: {
                        HStack(spacing: 12) {
                            // Reuse the real exercise-library artwork,
                            // including bundled images and offline fallback.
                            ExerciseArtwork(entry: entry, size: 56)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(exerciseLibrary.localizedExerciseName(entry))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Text(entry.exercise.equipment.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if exerciseName == entry.name {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(ATHLTHPlanDesign.accent)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .searchable(
                text: $exerciseSearchQuery,
                prompt: ATHLTHLocalization.choose(
                    english: "Search exercises", norwegian: "Søk etter øvelse"
                )
            )
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Choose exercise", norwegian: "Velg øvelse"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Close", norwegian: "Lukk"
                    )) {
                        showingExercisePicker = false
                    }
                }
            }
        }
    }

    /// Premium compact creation layout: preview first, optional image
    /// picker second, activity and rule chips next. No redundant hero card.
    private var creationHero: some View {
        VStack(alignment: .leading, spacing: 13) {
            ATHLTHTrainDeferredContent(makeContent: { AnyView(creationLivePreview) })

            DisclosureGroup(isExpanded: $challengeImageExpanded) {
                ATHLTHTrainDeferredContent(makeContent: { AnyView(creationArtworkPicker) })
                    .padding(.top, 10)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ChallengePlanTheme.gold)
                    Text(ATHLTHLocalization.choose(
                        english: "Challenge image",
                        norwegian: "Challenge-bilde"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ChallengePlanTheme.ink)
                    Spacer()
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .tint(ChallengePlanTheme.gold)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .athlthBrandedCard(radius: 18)

            VStack(alignment: .leading, spacing: 10) {
                Text(ATHLTHLocalization.choose(
                    english: "CHOOSE ACTIVITY",
                    norwegian: "VELG AKTIVITET"
                ))
                .font(.caption2.bold())
                .tracking(1.1)
                .foregroundStyle(ATHLTHTheme.mutedText)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(challengeSportOptions) { option in
                            Button {
                                sport = option
                            } label: {
                                Label(option.title, systemImage: option.systemImage)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(
                                        sport == option
                                            ? Color.white
                                            : ChallengePlanTheme.ink
                                    )
                                    .frame(minWidth: 88, minHeight: 40)
                                    .padding(.horizontal, 7)
                                    .background(
                                        sport == option
                                            ? ChallengePlanTheme.ink
                                            : ATHLTHTheme.cardWarm,
                                        in: RoundedRectangle(cornerRadius: 13)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 13)
                                            .stroke(
                                                ChallengePlanTheme.gold.opacity(
                                                    sport == option ? 0.45 : 0.22
                                                ),
                                                lineWidth: 0.8
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(
                                sport == option ? .isSelected : []
                            )
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        activeSelectionSheet = .sport
                    } label: {
                        creationHeroChip(
                            title: sport.title, icon: sport.systemImage
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        activeSelectionSheet = .scoring
                    } label: {
                        creationHeroChip(
                            title: sport == .running && runningFocus != .standard
                                ? runningComparison.title
                                : effectiveScoring.title,
                            icon: scoringIcon(effectiveScoring)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            hasEnd.toggle()
                        }
                    } label: {
                        creationHeroChip(
                            title: hasEnd
                                ? ATHLTHLocalization.choose(
                                    english: "Timed", norwegian: "Tidsbestemt"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Open", norwegian: "Åpen"
                                ),
                            icon: "calendar"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var creationLivePreview: some View {
        ZStack(
            alignment: .bottomLeading
        ) {
            Group {
                if let data =
                        selectedCoverImageData,
                   let image =
                        UIImage(
                            data: data
                        ) {
                    Image(
                        uiImage: image
                    )
                    .resizable()
                    .scaledToFill()
                } else {
                    ChallengeCoverArtworkView(
                        sport: sport,
                        artworkName:
                            selectedCoverArtworkName,
                        remoteURL: nil
                    )
                }
            }
            .athlthBoundedFill()
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity
            )
            .clipped()

            LinearGradient(
                colors: [
                    Color.black
                        .opacity(0.02),
                    Color.black
                        .opacity(0.18),
                    Color.black
                        .opacity(0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [
                    Color.black
                        .opacity(0.42),
                    Color.clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            VStack(
                alignment: .leading,
                spacing: 6
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "PREVIEW",
                        norwegian:
                            "FORHÅNDSVISNING"
                    )
                )
                .font(
                    .system(
                        size: 9,
                        weight: .bold
                    )
                )
                .tracking(1.2)
                .foregroundStyle(
                    .white.opacity(0.78)
                )

                Text(resolvedTitle)
                    .font(
                        .title3.weight(.bold)
                    )
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)

                if let resolvedSummary {
                    Text(resolvedSummary)
                        .font(.caption)
                        .foregroundStyle(
                            .white.opacity(0.88)
                        )
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    Label(
                        sport.title,
                        systemImage:
                            sport.systemImage
                    )

                    Label(
                        sport == .running && runningFocus != .standard
                            ? runningComparison.title
                            : effectiveScoring.title,
                        systemImage:
                            scoringIcon(
                                effectiveScoring
                            )
                    )


                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.68)

                Label(
                    ATHLTHChallengePreviewPeople.label(
                        creatorName: creatorHandle,
                        invitedNames: invitedHandles
                    ),
                    systemImage: "person.2.fill"
                )
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(2)
                .minimumScaleFactor(0.78)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .padding(.trailing, 48)

            PhotosPicker(
                selection:
                    $selectedCoverPhoto,
                matching: .images
            ) {
                Image(
                    systemName:
                        "photo.badge.plus"
                )
                .font(
                    .system(
                        size: 15,
                        weight: .semibold
                    )
                )
                .foregroundStyle(.white)
                .frame(
                    width: 38,
                    height: 38
                )
                .background(
                    Color.black
                        .opacity(0.34),
                    in: Circle()
                )
                .overlay {
                    Circle()
                        .stroke(
                            Color.white
                                .opacity(0.34),
                            lineWidth: 0.8
                        )
                }
            }
            .buttonStyle(.plain)
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: .topTrailing
            )
            .padding(11)
        }
        .frame(height: 200)
        .frame(maxWidth: .infinity)
        .clipped()
        .clipShape(
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
            .stroke(
                Color.white
                    .opacity(0.52),
                lineWidth: 0.8
            )
        }
    }

    private var creationArtworkPicker: some View {
        VStack(
            alignment: .leading,
            spacing: 8
        ) {
            HStack {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Choose image",
                        norwegian:
                            "Velg bilde"
                    )
                )
                .font(
                    .caption.weight(
                        .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )

                Spacer()

                if selectedCoverImageData != nil {
                    Button {
                        selectedCoverImageData =
                            nil
                        selectedCoverPhoto =
                            nil
                        selectedCoverArtworkName =
                            defaultCoverArtwork(
                                for: sport
                            )
                        coverWasManuallySelected =
                            false
                    } label: {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Reset",
                                norwegian:
                                    "Tilbakestill"
                            )
                        )
                        .font(
                            .caption2.weight(
                                .semibold
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(
                        clubEmerald
                    )
                }
            }

            ScrollView(
                .horizontal,
                showsIndicators: false
            ) {
                HStack(spacing: 9) {
                    ForEach(
                        challengeCoverArtworkOptions,
                        id: \.self
                    ) { artwork in
                        Button {
                            selectedCoverArtworkName =
                                artwork
                            selectedCoverImageData =
                                nil
                            selectedCoverPhoto =
                                nil
                            coverWasManuallySelected =
                                true
                        } label: {
                            ZStack(
                                alignment:
                                    .topTrailing
                            ) {
                                Image(
                                    "\(artwork)Thumbnail"
                                )
                                .resizable()
                                .scaledToFill()
                                .frame(
                                    width: 88,
                                    height: 56
                                )
                                .clipped()
                                .clipShape(
                                    RoundedRectangle(
                                        cornerRadius: 13,
                                        style:
                                            .continuous
                                    )
                                )

                                if selectedCoverImageData ==
                                    nil &&
                                    selectedCoverArtworkName ==
                                    artwork {
                                    Image(
                                        systemName:
                                            "checkmark.circle.fill"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        .white
                                    )
                                    .shadow(
                                        color:
                                            .black.opacity(
                                                0.26
                                            ),
                                        radius: 3,
                                        y: 1
                                    )
                                    .padding(5)
                                }
                            }
                            .overlay {
                                RoundedRectangle(
                                    cornerRadius: 13,
                                    style:
                                        .continuous
                                )
                                .stroke(
                                    selectedCoverImageData ==
                                        nil &&
                                    selectedCoverArtworkName ==
                                        artwork
                                        ? clubEmerald
                                        : Color.black
                                            .opacity(
                                                0.06
                                            ),
                                    lineWidth:
                                        selectedCoverImageData ==
                                            nil &&
                                        selectedCoverArtworkName ==
                                            artwork
                                            ? 2
                                            : 0.8
                                )
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            artwork
                                .replacingOccurrences(
                                    of: "Goal",
                                    with: ""
                                )
                        )
                    }

                    PhotosPicker(
                        selection:
                            $selectedCoverPhoto,
                        matching: .images
                    ) {
                        ZStack {
                            if let data =
                                    selectedCoverImageData,
                               let image =
                                    UIImage(
                                        data: data
                                    ) {
                                Image(
                                    uiImage: image
                                )
                                .resizable()
                                .scaledToFill()
                                // PhotosPicker labels are evaluated in a
                                // nonisolated Swift 6 context. Keep this
                                // thumbnail bounded without calling the
                                // main-actor isolated view helper.
                                .frame(width: 88, height: 56)
                                .clipped()
                            } else {
                                VStack(spacing: 3) {
                                    Image(
                                        systemName:
                                            "photo.badge.plus"
                                    )
                                    .font(
                                        .headline
                                    )

                                    Text(
                                        ATHLTHLocalization.choose(
                                            english: "Own",
                                            norwegian:
                                                "Eget"
                                        )
                                    )
                                    .font(
                                        .caption2
                                            .weight(
                                                .semibold
                                            )
                                    )
                                }
                                .foregroundStyle(
                                    clubForest
                                )
                            }
                        }
                        .frame(
                            width: 88,
                            height: 56
                        )
                        .background(
                            clubMint.opacity(
                                0.72
                            )
                        )
                        .clipped()
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: 13,
                                style:
                                    .continuous
                            )
                        )
                        .overlay {
                            RoundedRectangle(
                                cornerRadius: 13,
                                style:
                                    .continuous
                            )
                            .stroke(
                                selectedCoverImageData !=
                                    nil
                                    ? clubEmerald
                                    : Color.black
                                        .opacity(0.06),
                                lineWidth:
                                    selectedCoverImageData !=
                                        nil
                                        ? 2
                                        : 0.8
                            )
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func creationHeroChip(
        title: String,
        icon: String
    ) -> some View {
        Label(
            title,
            systemImage: icon
        )
        .font(
            .caption
                .weight(.semibold)
        )
        .foregroundStyle(
            ATHLTHTheme
                .primaryText
        )
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        .frame(
            maxWidth: .infinity
        )
        .padding(
            .horizontal,
            8
        )
        .padding(
            .vertical,
            9
        )
        .background(ChallengePlanTheme.soft, in: Capsule())
    }

    private var creationHeroLabel: String {
        switch sport {
        case .running:
            return ATHLTHLocalization.choose(
                english: "Running challenge",
                norwegian: "Løpechallenge"
            )
        case .walking:
            return ATHLTHLocalization.choose(
                english: "Walking challenge",
                norwegian: "Gåchallenge"
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Strength challenge",
                norwegian: "Styrkechallenge"
            )
        case .heartRate:
            return ATHLTHLocalization.choose(
                english: "Heart-rate challenge",
                norwegian: "Pulschallenge"
            )
        }
    }

    private var creationChallengeSection:
        some View {
        creationSection(
            title:
                ATHLTHLocalization.choose(
                    english: "Challenge",
                    norwegian: "Utfordring"
                ),
            icon: "trophy.fill"
        ) {
            creationTextField(
                title:
                    ATHLTHLocalization.choose(
                        english: "Challenge name",
                        norwegian: "Navn på utfordring"
                    ),
                placeholder:
                    ATHLTHLocalization.choose(
                        english:
                            "Optional name",
                        norwegian:
                            "Valgfritt navn"
                    ),
                text: Binding(
                    get: { title },
                    set: {
                        title =
                            String(
                                $0.prefix(60)
                            )
                    }
                ),
                icon: "textformat"
            )

            if title
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
                .isEmpty {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "If left empty, ATHLTH uses “\(resolvedTitle)”.",
                        norwegian:
                            "Står feltet tomt, brukes «\(resolvedTitle)»."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 50)
            }

            creationDivider

            creationTextField(
                title:
                    ATHLTHLocalization.choose(
                        english: "Description",
                        norwegian: "Beskrivelse"
                    ),
                placeholder:
                    ATHLTHLocalization.choose(
                        english: "Optional",
                        norwegian: "Valgfritt"
                    ),
                text: Binding(
                    get: {
                        challengeSummary
                    },
                    set: {
                        challengeSummary =
                            String(
                                $0.prefix(160)
                            )
                    }
                ),
                icon: "text.alignleft",
                axis: .vertical
            )

            creationDivider

            Button {
                activeSelectionSheet = .scoring
            } label: {
                creationScoringSelectionRow
            }
            .buttonStyle(.plain)
            .disabled(sport == .running && runningFocus == .intervals)
        }
    }

    /// Full-width title and a wrap-capable selected value: the iOS system
    /// LabeledContent style previously shortened "Heaviest weight" to "Heaviest…".
    private var creationScoringSelectionRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: scoringIcon(effectiveScoring))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ChallengePlanTheme.gold)
                .frame(width: 43, height: 43)
                .background(
                    ATHLTHTheme.cardWarm,
                    in: RoundedRectangle(cornerRadius: 13)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(ATHLTHLocalization.choose(
                    english: "Scoring", norwegian: "Poengberegning"
                ))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ChallengePlanTheme.ink)

                Text(sport == .running && runningFocus == .intervals
                    ? ATHLTHLocalization.choose(
                        english: "Only measured work intervals count, not recovery or warm-up.",
                        norwegian: "Bare målte arbeidsdrag teller, ikke pauser eller oppvarming."
                    )
                    : scoringSubtitle(effectiveScoring))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(
                sport == .running && runningFocus == .intervals
                    ? runningComparison.title
                    : effectiveScoring.title
            )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ChallengePlanTheme.ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)

            if !(sport == .running && runningFocus == .intervals) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    private var creationRulesSection:
        some View {
        creationSection(
            title:
                ATHLTHLocalization.choose(
                    english: "Rules",
                    norwegian: "Regler"
                ),
            icon: "gearshape.fill"
        ) {
            ATHLTHTrainDeferredContent(makeContent: { makeSportRules() })

            creationDivider

            VStack(
                alignment: .leading,
                spacing: 8
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Period",
                        norwegian: "Periode"
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                ViewThatFits(
                    in: .horizontal
                ) {
                    HStack(spacing: 10) {
                        creationDateControl(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "Starts",
                                    norwegian: "Starter"
                                ),
                            selection: $startsAt,
                            range:
                                Date()...Date.distantFuture
                        )

                        if hasEnd {
                            creationDateControl(
                                title:
                                    ATHLTHLocalization.choose(
                                        english: "Ends",
                                        norwegian: "Slutter"
                                    ),
                                selection: $endsAt,
                                range:
                                    startsAt...Date.distantFuture
                            )
                        }
                    }

                    VStack(spacing: 10) {
                        creationDateControl(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "Starts",
                                    norwegian: "Starter"
                                ),
                            selection: $startsAt,
                            range:
                                Date()...Date.distantFuture
                        )

                        if hasEnd {
                            creationDateControl(
                                title:
                                    ATHLTHLocalization.choose(
                                        english: "Ends",
                                        norwegian: "Slutter"
                                    ),
                                selection: $endsAt,
                                range:
                                    startsAt...Date.distantFuture
                            )
                        }
                    }
                }

                Toggle(
                    ATHLTHLocalization.choose(
                        english: "Set an end date",
                        norwegian: "Sett sluttdato"
                    ),
                    isOn: $hasEnd
                )
                .font(.subheadline)
                .tint(clubForest)
            }

            creationDivider

            DisclosureGroup(
                isExpanded:
                    $advancedRules
            ) {
                ATHLTHTrainDeferredContent(makeContent: { AnyView(creationAdvancedRules) })
                    .padding(.top, 12)
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Advanced rules",
                        norwegian: "Avanserte regler"
                    ),
                    systemImage:
                        "slider.horizontal.3"
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )
                .foregroundStyle(
                    clubForest
                )
            }

            creationDivider

            // Every challenge already defines the common exercise or goal.
            // Only an optional in-person meeting needs separate setup.
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $meetupEnabled) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Meet and train in person",
                            norwegian: "Møtes og trene fysisk sammen"
                        ),
                        systemImage: "person.2.wave.2"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(clubForest)
                }
                .tint(clubForest)

                if meetupEnabled {
                    meetupPlaceSearch

                    DatePicker(
                        ATHLTHLocalization.choose(
                            english: "Meet at",
                            norwegian: "Møtetid"
                        ),
                        selection:
                            $meetupAt,
                        in: Date()...,
                        displayedComponents: [
                            .date,
                            .hourAndMinute
                        ]
                    )
                    .datePickerStyle(.compact)

                    MeetupLocationPicker(
                        coordinate:
                            $meetupCoordinate,
                        position:
                            $mapPosition
                    ) { coordinate in
                        meetupPlaceAddress =
                            ""
                        if meetupPlaceName
                            .trimmingCharacters(
                                in:
                                    .whitespacesAndNewlines
                            )
                            .isEmpty {
                            meetupPlaceName =
                                ATHLTHLocalization.choose(
                                    english:
                                        "Selected map point",
                                    norwegian:
                                        "Valgt kartpunkt"
                                )
                        }
                    }

                    if selectedRouteID !=
                        nil {
                        Button {
                            guard
                                let routeID =
                                    selectedRouteID,
                                let route =
                                    session
                                        .savedRoutes
                                        .first(
                                            where: {
                                                $0.id ==
                                                    routeID
                                            }
                                        ),
                                let first =
                                    route
                                        .coordinates
                                        .first
                            else {
                                return
                            }

                            let coordinate =
                                CLLocationCoordinate2D(
                                    latitude:
                                        first.latitude,
                                    longitude:
                                        first.longitude
                                )

                            meetupCoordinate =
                                coordinate
                            meetupPlaceName =
                                route.title
                            meetupPlaceAddress =
                                ATHLTHLocalization.choose(
                                    english:
                                        "Route start",
                                    norwegian:
                                        "Rutestart"
                                )
                            meetupSearch.clear()
                            mapPosition =
                                .region(
                                    MKCoordinateRegion(
                                        center:
                                            coordinate,
                                        span:
                                            MKCoordinateSpan(
                                                latitudeDelta:
                                                    0.015,
                                                longitudeDelta:
                                                    0.015
                                            )
                                    )
                                )
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Use route start",
                                    norwegian:
                                        "Bruk rutestart"
                                ),
                                systemImage:
                                    "location.fill"
                            )
                        }
                        .buttonStyle(.bordered)
                    }

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Check-in is explicit. ATHLTH does not continuously share participants’ live location.",
                            norwegian:
                                "Innsjekking er aktiv. ATHLTH deler ikke deltakernes posisjon kontinuerlig."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                }
            }
        }
    }

    private var meetupPlaceSearch:
        some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            HStack(spacing: 10) {
                Image(
                    systemName:
                        "magnifyingglass"
                )
                .font(
                    .system(
                        size: 16,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .premiumGold
                )

                TextField(
                    ATHLTHLocalization.choose(
                        english:
                            "Search for a place or address",
                        norwegian:
                            "Søk etter sted eller adresse"
                    ),
                    text:
                        $meetupSearch.query
                )
                .textInputAutocapitalization(
                    .words
                )
                .autocorrectionDisabled(
                    false
                )

                if meetupSearch
                    .isSearching {
                    ProgressView()
                        .controlSize(.small)
                } else if !meetupSearch
                    .query.isEmpty {
                    Button {
                        meetupSearch.clear()
                    } label: {
                        Image(
                            systemName:
                                "xmark.circle.fill"
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(
                .horizontal,
                12
            )
            .frame(height: 48)
            .background(
                ATHLTHTheme
                    .surfaceStone
                    .opacity(0.72),
                in: RoundedRectangle(
                    cornerRadius: 15,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 15,
                    style: .continuous
                )
                .stroke(
                    ATHLTHTheme
                        .border,
                    lineWidth: 0.8
                )
            }
            .onChange(
                of:
                    meetupSearch.query
            ) { _, query in
                meetupSearch
                    .scheduleSearch(
                        query
                    )
            }

            if !meetupSearch
                .results.isEmpty {
                VStack(spacing: 7) {
                    ForEach(
                        meetupSearch.results
                    ) { result in
                        Button {
                            selectMeetupSearchResult(
                                result
                            )
                        } label: {
                            HStack(
                                alignment: .top,
                                spacing: 11
                            ) {
                                Image(
                                    systemName:
                                        "mappin.circle.fill"
                                )
                                .font(.title3)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .premiumGold
                                )

                                VStack(
                                    alignment:
                                        .leading,
                                    spacing: 3
                                ) {
                                    Text(
                                        result.name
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
                                    .lineLimit(1)

                                    if !result.address
                                        .isEmpty,
                                       result.address !=
                                        result.name {
                                        Text(
                                            result.address
                                        )
                                        .font(.caption)
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .mutedText
                                        )
                                        .lineLimit(2)
                                    }
                                }

                                Spacer(
                                    minLength: 6
                                )

                                Image(
                                    systemName:
                                        "chevron.right"
                                )
                                .font(
                                    .caption
                                        .weight(.bold)
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                            }
                            .padding(11)
                            .frame(
                                maxWidth:
                                    .infinity,
                                alignment:
                                    .leading
                            )
                            .background(
                                Color.white
                                    .opacity(
                                        0.56
                                    ),
                                in:
                                    RoundedRectangle(
                                        cornerRadius:
                                            14,
                                        style:
                                            .continuous
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if meetupCoordinate != nil {
                HStack(
                    alignment: .top,
                    spacing: 11
                ) {
                    Image(
                        systemName:
                            "checkmark.circle.fill"
                    )
                    .font(.title3)
                    .foregroundStyle(
                        ATHLTHTheme
                            .premiumGold
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 3
                    ) {
                        Text(
                            meetupPlaceName
                                .isEmpty
                                ? ATHLTHLocalization.choose(
                                    english:
                                        "Meetup point selected",
                                    norwegian:
                                        "Møtested valgt"
                                )
                                : meetupPlaceName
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

                        if !meetupPlaceAddress
                            .isEmpty {
                            Text(
                                meetupPlaceAddress
                            )
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                            .lineLimit(2)
                        }
                    }

                    Spacer()

                    Button {
                        clearMeetupPlace()
                    } label: {
                        Image(
                            systemName:
                                "xmark.circle.fill"
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(11)
                .background(
                    ATHLTHTheme
                        .cardWarm,
                    in: RoundedRectangle(
                        cornerRadius: 15,
                        style: .continuous
                    )
                )
            }
        }
    }

    private func selectMeetupSearchResult(
        _ result:
            MeetupLocationSearchResult
    ) {
        meetupPlaceName =
            result.name
        meetupPlaceAddress =
            result.address
        meetupCoordinate =
            result.coordinate
        mapPosition = .region(
            MKCoordinateRegion(
                center:
                    result.coordinate,
                span:
                    MKCoordinateSpan(
                        latitudeDelta:
                            0.012,
                        longitudeDelta:
                            0.012
                    )
            )
        )
        meetupSearch.clear()
    }

    private func clearMeetupPlace() {
        meetupPlaceName = ""
        meetupPlaceAddress = ""
        meetupCoordinate = nil
        mapPosition = .automatic
        meetupSearch.clear()
    }

    @ViewBuilder
    private var creationRunningRules:
        some View {
        VStack(alignment: .leading, spacing: 14) {
            challengeSegmentedRow(
                items: ATHLTHChallengeRunningFocus.allCases,
                selected: $runningFocus,
                label: { $0.title }
            )

            if runningFocus == .standard {
        if scoring ==
            .fastestDistance {
            Button {
                activeSelectionSheet = .course
            } label: {
                creationSelectionRow(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Course",
                            norwegian: "Løype"
                        ),
                    value:
                        usesSpecificRoute
                            ? ATHLTHLocalization.choose(
                                english: "Specific route",
                                norwegian: "Bestemt rute"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Run anywhere",
                                norwegian: "Løp hvor som helst"
                            ),
                    icon:
                        "point.topleft.down.to.point.bottomright.curvepath"
                )
            }
            .buttonStyle(.plain)

            creationDivider

            if usesSpecificRoute {
                creationRoutePicker
            } else {
                creationNumberRow(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Distance",
                            norwegian: "Distanse"
                        ),
                    value:
                        $targetDistanceKm,
                    suffix: "km",
                    icon: "mappin"
                )
            }
        }

        if scoring ==
            .farthestInTime {
            creationNumberRow(
                title:
                    ATHLTHLocalization.choose(
                        english: "Time window",
                        norwegian: "Tidsvindu"
                    ),
                value:
                    $targetDurationMinutes,
                suffix:
                    ATHLTHLocalization.choose(
                        english: "min",
                        norwegian: "min"
                    ),
                icon: "clock.fill"
            )
        }

        if scoring !=
            .fastestDistance ||
            !usesSpecificRoute {
            creationDivider

            HStack(spacing: 12) {
                Image(
                    systemName:
                        "location.fill"
                )
                .foregroundStyle(
                    clubEmerald
                )
                .frame(
                    width: 38,
                    height: 38
                )
                .background(
                    clubMint,
                    in: RoundedRectangle(
                        cornerRadius: 12,
                        style:
                            .continuous
                    )
                )

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "GPS verification",
                            norwegian:
                                "GPS-verifisering"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Running results must come from ATHLTH or a qualifying Apple Health workout.",
                            norwegian:
                                "Løperesultater må komme fra ATHLTH eller en godkjent Apple Health-økt."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )
                }

                Spacer()

                Toggle(
                    "",
                    isOn: $gpsRequired
                )
                .labelsHidden()
                .tint(clubForest)
            }
        } else {
            creationDivider

            creationSelectionRow(
                title:
                    ATHLTHLocalization.choose(
                        english: "Verification",
                        norwegian: "Verifisering"
                    ),
                value:
                    ATHLTHLocalization.choose(
                        english:
                            "GPS / verified run",
                        norwegian:
                            "GPS / registrert løp"
                    ),
                icon:
                    "checkmark.shield.fill",
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Specific-route attempts always require GPS.",
                        norwegian:
                            "Forsøk på bestemt rute krever alltid GPS."
                    )
            )
        }
            } else {
                creationSpecialRunningRules
            }
        }
    }

    private var availableSpecialWorkouts: [RunningWorkoutTemplate] {
        runningLibrary.allTemplates.filter { template in
            guard template.blocks.contains(where: { $0.kind == .work }) else {
                return false
            }
            switch runningFocus {
            case .standard: return false
            case .hills: return template.type == .hills
            case .intervals:
                return template.type == .intervals || template.type == .custom ||
                    template.type == .fartlek
            }
        }
    }

    private var selectedRunningTemplate: RunningWorkoutTemplate? {
        availableSpecialWorkouts.first { $0.id == runningTemplateID }
    }

    private var creationSpecialRunningRules: some View {
        VStack(alignment: .leading, spacing: 12) {
            if runningFocus == .intervals {
                Picker(
                    ATHLTHLocalization.choose(
                        english: "Running environment", norwegian: "Hvor løper dere?"
                    ),
                    selection: $intervalRunVenue
                ) {
                    ForEach(ATHLTHChallengeRunningVenue.allCases) { venue in
                        Text(venue.title).tag(venue)
                    }
                }
                .pickerStyle(.segmented)

                if intervalRunVenue == .treadmill {
                    Text(ATHLTHLocalization.choose(
                        english: "Each athlete chooses speed and target incline before the workout. Incline is a prescribed setting, not verified distance or elevation.",
                        norwegian: "Hver deltaker velger tempo og ønsket stigning før økten. Stigning er en innstilling, ikke verifisert distanse eller høydemeter."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                Button {
                    showingCustomRunningBuilder = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(ChallengePlanTheme.gold)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Create a custom interval workout",
                                norwegian: "Lag egen intervalløkt"
                            ))
                            .font(.subheadline.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "Create work and recovery blocks",
                                norwegian: "Sett opp egne drag og pauser"
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding(12)
                    .background(ATHLTHTheme.cardWarm,
                                in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
            Text(ATHLTHLocalization.choose(
                english: "Competition result",
                norwegian: "Hva skal avgjøre vinneren?"
            ))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ChallengePlanTheme.ink)

            if runningFocus == .intervals {
                Label(
                    runningComparison == .completedRepeats &&
                    selectedRunningTemplate?.type == .custom &&
                    selectedRunningTemplate?.isBuiltIn == false
                    ? ATHLTHLocalization.choose(
                        english: "Winner: most completed work intervals",
                        norwegian: "Vinner: flest fullførte arbeidsdrag"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Winner: longest recorded work distance",
                        norwegian: "Vinner: lengst målt distanse i dragene"
                    ),
                    systemImage: "ruler"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ChallengePlanTheme.ink)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHTheme.cardWarm,
                            in: RoundedRectangle(cornerRadius: 14))
                if selectedRunningTemplate?.type == .custom &&
                   selectedRunningTemplate?.isBuiltIn == false {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Custom workout scoring",
                            norwegian: "Poeng for egen økt"
                        ),
                        selection: $runningComparison
                    ) {
                        Text(ATHLTHChallengeRunningComparison.mostWorkDistance.title)
                            .tag(ATHLTHChallengeRunningComparison.mostWorkDistance)
                        Text(ATHLTHChallengeRunningComparison.completedRepeats.title)
                            .tag(ATHLTHChallengeRunningComparison.completedRepeats)
                    }
                    .pickerStyle(.segmented)
                }
            } else {
                challengeSegmentedRow(
                    items: ATHLTHChallengeRunningComparison.allCases,
                    selected: $runningComparison,
                    label: { $0.title }
                )
            }

            Button {
                showingRunningTemplatePicker = true
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "list.bullet.rectangle")
                        .foregroundStyle(ChallengePlanTheme.gold)
                        .frame(width: 38, height: 38)
                        .background(
                            ATHLTHTheme.cardWarm,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(
                            english: "Workout from the library or My Workouts",
                            norwegian: "Økt fra biblioteket eller Mine økter"
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(selectedRunningTemplate?.title ??
                            ATHLTHLocalization.choose(
                                english: "Choose a saved workout",
                                norwegian: "Velg en lagret økt"
                            ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ChallengePlanTheme.ink)
                        .lineLimit(2)
                    }
                    Spacer(minLength: 5)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if runningFocus == .intervals,
               let template = selectedRunningTemplate,
               runningComparison == .mostWorkDistance &&
               !ATHLTHChallengeIntervalPolicy.hasFixedWorkDuration(template) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Choose an interval session with time-based work blocks. Distance-based intervals cannot be ranked by distance.",
                        norwegian: "Velg en intervalløkt med tidsbestemte arbeidsdrag. Distansebaserte drag kan ikke rangeres på lengst distanse."
                    ),
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }

            if runningFocus == .hills {
                Stepper(
                    value: $runningMinimumRepetitions, in: 1...20
                ) {
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Minimum hill repeats",
                            norwegian: "Minst antall bakkedrag"
                        ))
                        Spacer()
                        Text("\(runningMinimumRepetitions)")
                            .monospacedDigit()
                            .foregroundStyle(ChallengePlanTheme.gold)
                    }
                    .font(.subheadline)
                }
                Text(ATHLTHLocalization.choose(
                    english: "The uphill work steps count. Downhill recovery and warmup are excluded. GPS is required.",
                    norwegian: "Bakkedragene teller. Nedoverjogg, oppvarming og nedjogging holdes utenfor. GPS kreves."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text(ATHLTHLocalization.choose(
                    english: "Only recorded work intervals in the main part count. Warmup, rest and cooldown are excluded. Everyone uses the selected workout.",
                    norwegian: "Bare registrerte arbeidsdrag i hoveddelen teller. Oppvarming, pauser og nedjogging er utenfor. Alle bruker den valgte økten."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Text(ATHLTHLocalization.choose(
                english: "Requires a completed ATHLTH workout with measured work steps. A normal Apple Health session cannot be counted as an interval attempt.",
                norwegian: "Krever fullført ATHLTH-økt med målte drag. Vanlige Apple Health-økter kan ikke brukes som intervallresultat."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private var creationRunningTemplatePicker: some View {
        NavigationStack {
            List {
                if availableSpecialWorkouts.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "No suitable workouts",
                            norwegian: "Ingen passende økter"
                        ),
                        systemImage: "figure.run",
                        description: Text(ATHLTHLocalization.choose(
                            english: "Save a structured workout with work intervals first.",
                            norwegian: "Lagre en økt med arbeidsdrag først."
                        ))
                    )
                } else {
                    ForEach(availableSpecialWorkouts) { item in
                        Button {
                            runningTemplateID = item.id
                            showingRunningTemplatePicker = false
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.type.systemImage)
                                    .foregroundStyle(ChallengePlanTheme.gold)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .foregroundStyle(ChallengePlanTheme.ink)
                                    Text(item.isBuiltIn
                                        ? ATHLTHLocalization.choose(
                                            english: "Library", norwegian: "Bibliotek"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "My Workouts", norwegian: "Mine økter"
                                        ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if runningTemplateID == item.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(ChallengePlanTheme.gold)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .athlthBrandedForm()
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Choose workout", norwegian: "Velg treningsøkt"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) {
                        showingRunningTemplatePicker = false
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var creationWalkingRules:
        some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            if scoring ==
                .fastestDistance {
                creationTextField(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Distance",
                            norwegian: "Distanse"
                        ),
                    placeholder: "5.0",
                    text:
                        Binding(
                            get: {
                                targetDistanceKm
                                    .formatted(
                                        .number
                                            .precision(
                                                .fractionLength(
                                                    0...2
                                                )
                                            )
                                    )
                            },
                            set: {
                                targetDistanceKm =
                                    Double(
                                        $0.replacingOccurrences(
                                            of: ",",
                                            with: "."
                                        )
                                    ) ??
                                    targetDistanceKm
                            }
                        ),
                    icon: "figure.walk"
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Fastest verified walk over the selected distance.",
                        norwegian:
                            "Raskeste verifiserte gåtur over valgt distanse."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if scoring ==
                        .farthestInTime {
                creationTextField(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Time",
                            norwegian: "Tid"
                        ),
                    placeholder: "60",
                    text:
                        Binding(
                            get: {
                                Int(
                                    targetDurationMinutes
                                )
                                .description
                            },
                            set: {
                                targetDurationMinutes =
                                    Double($0) ??
                                    targetDurationMinutes
                            }
                        ),
                    icon: "clock.fill"
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Longest verified walking distance within the selected time.",
                        norwegian:
                            "Lengst verifiserte gådistanse innen valgt tid."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "All verified walking distance in the challenge period is added together.",
                        norwegian:
                            "All verifisert gådistanse i utfordringsperioden summeres."
                    )
                )
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
            }

            Toggle(
                ATHLTHLocalization.choose(
                    english:
                        "Require GPS verification",
                    norwegian:
                        "Krev GPS-verifisering"
                ),
                isOn: $gpsRequired
            )
        }
    }

    @ViewBuilder
    private var creationStrengthRules:
        some View {
        if scoring != .workoutVolume {
            HStack(spacing: 12) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ChallengePlanTheme.gold)
                    .frame(width: 38, height: 38)
                    .background(ATHLTHTheme.cardWarm,
                                in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Exercise", norwegian: "Øvelse"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text(exerciseName.isEmpty
                        ? ATHLTHLocalization.choose(
                            english: "Choose an exercise",
                            norwegian: "Velg øvelse"
                        )
                        : exerciseName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ChallengePlanTheme.ink)
                }
                Spacer(minLength: 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                exerciseSearchQuery = ""
                showingExercisePicker = true
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Choose from ATHLTH exercises",
                        norwegian: "Velg fra ATHLTH-øvelser"
                    ),
                    systemImage: "list.bullet"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)

            if scoring == .mostReps {
                creationDivider
            }
        }

        if scoring == .mostReps {
            HStack {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Require a specific weight",
                        norwegian:
                            "Krev en bestemt vekt"
                    )
                )
                .font(.subheadline)
                Spacer()
                Toggle(
                    "",
                    isOn:
                        $requiredWeightEnabled
                )
                .labelsHidden()
                .tint(clubForest)
            }

            if requiredWeightEnabled {
                creationDivider

                creationNumberRow(
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "Required weight",
                            norwegian:
                                "Påkrevd vekt"
                        ),
                    value:
                        $requiredWeightKg,
                    suffix: "kg",
                    icon:
                        "scalemass.fill"
                )
            }
        }
    }

    private var creationHeartRateRules:
        some View {
        VStack(
            alignment: .leading,
            spacing: 12
        ) {
            Text(
                ATHLTHLocalization.choose(
                    english: "Heart-rate zone",
                    norwegian: "Pulssone"
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 7) {
                ForEach(
                    1...5,
                    id: \.self
                ) { zone in
                    Button {
                        heartRateZone = zone
                    } label: {
                        VStack(spacing: 3) {
                            Text("Z\(zone)")
                                .font(
                                    .subheadline
                                        .weight(.bold)
                                )
                            Text(
                                heartRateZonePercentText(
                                    zone
                                )
                            )
                            .font(
                                .system(
                                    size: 9,
                                    weight: .medium
                                )
                            )
                        }
                        .foregroundStyle(
                            heartRateZone ==
                                zone
                                ? Color.white
                                : clubForest
                        )
                        .frame(
                            maxWidth:
                                .infinity,
                            minHeight: 54
                        )
                        .background(
                            heartRateZone ==
                                zone
                                ? clubForest
                                : clubMint,
                            in:
                                RoundedRectangle(
                                    cornerRadius:
                                        14,
                                    style:
                                        .continuous
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let maximumHeartRateBPM {
                Text(
                    ATHLTHLocalization.format(
                        english:
                            "Zone %d · %@",
                        norwegian:
                            "Sone %d · %@",
                        heartRateZone,
                        heartRateZoneBPMText(
                            zone:
                                heartRateZone,
                            maxHR:
                                maximumHeartRateBPM
                        )
                    )
                )
                .font(
                    .caption
                        .weight(.semibold)
                )
                .foregroundStyle(
                    .secondary
                )
            } else {
                NavigationLink {
                    PersonalHealthProfileView()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Set maximum heart rate",
                            norwegian:
                                "Sett makspuls"
                        ),
                        systemImage:
                            "heart.text.square"
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                }
                .buttonStyle(
                    .borderedProminent
                )
                .tint(clubForest)
            }

            creationDivider

            Picker(
                ATHLTHLocalization.choose(
                    english: "Leaderboard",
                    norwegian: "Toppliste"
                ),
                selection:
                    $heartRateAggregation
            ) {
                ForEach(
                    ChallengeHeartRateAggregation
                        .allCases
                ) { aggregation in
                    Text(
                        aggregation.title
                    )
                    .tag(aggregation)
                }
            }
            .pickerStyle(.segmented)

            Text(
                heartRateAggregation
                    .subtitle
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var creationAdvancedRules:
        some View {
        switch sport {
        case .running:
            if runningFocus != .standard {
                VStack(alignment: .leading, spacing: 12) {
                    if runningFocus == .hills {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text(ATHLTHLocalization.choose(
                                    english: "Minimum climb per repeat",
                                    norwegian: "Minste stigning per bakkedrag"
                                ))
                                .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 8)
                                Text("\(Int(hillMinimumClimbMeters)) m")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(ChallengePlanTheme.gold)
                            }
                            Slider(
                                value: $hillMinimumClimbMeters,
                                in: 5...40, step: 5
                            )
                            .tint(ChallengePlanTheme.gold)
                            Text(ATHLTHLocalization.choose(
                                english: "GPS must verify climbing and downhill return. Only uphill work intervals count.",
                                norwegian: "GPS må bekrefte stigning og retur ned bakken. Bare arbeidsdragene oppover teller."
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            ATHLTHTheme.cardWarm,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                    }

                    creationAttemptControls

                    Label(
                        ATHLTHLocalization.choose(
                            english: "Only measured work intervals from the chosen session count.",
                            norwegian: "Bare målte arbeidsdrag fra den valgte økten teller."
                        ),
                        systemImage: "checkmark.shield"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } else {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                if scoring ==
                    .fastestDistance {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Timing",
                            norwegian: "Tidtaking"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )

                    challengeSegmentedRow(
                        items: ChallengeTimeBasis.allCases,
                        selected: $timeBasis,
                        label: { $0.title }
                    )
                }

                if scoring ==
                    .fastestDistance &&
                    !usesSpecificRoute {
                    VStack(
                        alignment: .leading,
                        spacing: 7
                    ) {
                        HStack {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Distance tolerance",
                                    norwegian:
                                        "Distanseavvik"
                                )
                            )
                            Spacer()
                            Text(
                                "±\(distanceTolerancePercent.formatted(.number.precision(.fractionLength(0...1))))%"
                            )
                            .monospacedDigit()
                        }
                        .font(
                            .subheadline
                        )

                        Slider(
                            value:
                                $distanceTolerancePercent,
                            in: 0.5...5,
                            step: 0.5
                        )
                    }
                }

                if scoring ==
                    .fastestDistance &&
                    usesSpecificRoute {
                    VStack(
                        alignment: .leading,
                        spacing: 8
                    ) {
                        HStack {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Allowed route deviation",
                                    norwegian:
                                        "Tillatt ruteavvik"
                                )
                            )
                            Spacer()
                            Text(
                                "\(Int(allowedRouteDeviationPercent))%"
                            )
                            .monospacedDigit()
                        }

                        Slider(
                            value:
                                allowedRouteDeviationBinding,
                            in: 2...20,
                            step: 1
                        )

                        HStack {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Start / finish tolerance",
                                    norwegian:
                                        "Start-/måltoleranse"
                                )
                            )
                            Spacer()
                            Text(
                                "\(Int(startFinishToleranceMeters)) m"
                            )
                            .monospacedDigit()
                        }

                        Slider(
                            value:
                                $startFinishToleranceMeters,
                            in: 25...500,
                            step: 25
                        )

                        Text(ATHLTHLocalization.choose(
                            english: "Route direction",
                            norwegian: "Ruteretning"
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        challengeSegmentedRow(
                            items: ChallengeRouteDirection.allCases,
                            selected: $routeDirection,
                            label: { $0.title }
                        )

                        Toggle(
                            ATHLTHLocalization.choose(
                                english:
                                    "Allow target ghost",
                                norwegian:
                                    "Tillat Target Ghost"
                            ),
                            isOn:
                                $allowTargetGhost
                        )

                        Toggle(
                            ATHLTHLocalization.choose(
                                english:
                                    "Allow Live Ghost",
                                norwegian:
                                    "Tillat Live Ghost"
                            ),
                            isOn:
                                $allowLiveGhost
                        )
                    }
                }

                if !usesSpecificRoute {
                    Toggle(
                        ATHLTHLocalization.choose(
                            english:
                                "Allow Live Ghost",
                            norwegian:
                                "Tillat Live Ghost"
                        ),
                        isOn:
                            $allowLiveGhost
                    )

                    Toggle(
                        ATHLTHLocalization.choose(
                            english:
                                "Allow treadmill",
                            norwegian:
                                "Tillat tredemølle"
                        ),
                        isOn:
                            $allowTreadmill
                    )
                    .disabled(gpsRequired)
                }

                creationAttemptControls

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        resetRunningAdvancedRules()
                    }
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Use recommended settings",
                            norwegian: "Bruk anbefalte innstillinger"
                        ),
                        systemImage: "arrow.uturn.backward"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ChallengePlanTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        LinearGradient(
                            colors: [
                                ATHLTHTheme.cardWarm,
                                ATHLTHTheme.card
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 15)
                            .stroke(ChallengePlanTheme.gold.opacity(0.35),
                                    lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
            }

        case .walking:
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                creationAttemptControls

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Walking challenges use verified distance and time. Ghost and treadmill-specific running controls are disabled.",
                        norwegian:
                            "Gåutfordringer bruker verifisert distanse og tid. Ghost og løpespecifikke møllevalg er slått av."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

        case .strength:
            creationAttemptControls

        case .heartRate:
            VStack(
                alignment: .leading,
                spacing: 10
            ) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Personal zones",
                        norwegian: "Personlige soner"
                    ),
                    systemImage:
                        "person.crop.circle.badge.checkmark"
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Each participant is scored against their own private maximum heart rate.",
                        norwegian:
                            "Hver deltaker måles mot sin egen private makspuls."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                if heartRateAggregation !=
                    .totalChallenge {
                    creationAttemptControls
                }
            }
        }
    }

    /// Single compact control: one attempt or a configurable amount.
    /// The old toggle and the separated "Unlimited" row were redundant.
    private var attemptCountBinding: Binding<Int> {
        Binding(
            get: { allowMultipleAttempts ? attemptLimit : 1 },
            set: { selected in
                if selected == 1 {
                    allowMultipleAttempts = false
                    attemptLimit = 0
                } else {
                    allowMultipleAttempts = true
                    attemptLimit = selected
                }
            }
        )
    }

    /// Single compact row replaces the separate multiple-attempt switch and
    /// the unlabeled unlimited picker. 1 = only one attempt; 0 = unlimited.
    private var challengeAttemptCountSelection: Binding<Int> {
        Binding(
            get: { allowMultipleAttempts ? attemptLimit : 1 },
            set: { count in
                allowMultipleAttempts = count != 1
                attemptLimit = count == 1 ? 0 : count
            }
        )
    }

    private var creationAttemptControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(ATHLTHLocalization.choose(
                    english: "Number of attempts",
                    norwegian: "Antall forsøk"
                ))
                .font(.subheadline)
                .foregroundStyle(ChallengePlanTheme.ink)

                Spacer(minLength: 5)

                Picker(
                    ATHLTHLocalization.choose(
                        english: "Number of attempts",
                        norwegian: "Antall forsøk"
                    ),
                    selection: challengeAttemptCountSelection
                ) {
                    Text(ATHLTHLocalization.choose(
                        english: "One attempt",
                        norwegian: "Ett forsøk"
                    )).tag(1)
                    Text(ATHLTHLocalization.choose(
                        english: "Unlimited",
                        norwegian: "Ubegrenset"
                    )).tag(0)
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("5").tag(5)
                    Text("10").tag(10)
                }
                .labelsHidden()
                .tint(ChallengePlanTheme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    ATHLTHTheme.cardWarm,
                    in: RoundedRectangle(cornerRadius: 13)
                )
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)

            if allowMultipleAttempts && sport == .running {
                Text(ATHLTHLocalization.choose(
                    english: "Which attempt counts?",
                    norwegian: "Hvilket forsøk teller?"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                challengeSegmentedRow(
                    items: ChallengeAttemptPolicy.allCases,
                    selected: $attemptPolicy,
                    label: { $0.title }
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func challengeSegmentedRow<Item: Hashable & Identifiable>(
        items: [Item],
        selected: Binding<Item>,
        label: @escaping (Item) -> String
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                Button {
                    selected.wrappedValue = item
                } label: {
                    Text(label(item))
                        .font(.caption.weight(
                            selected.wrappedValue == item ? .semibold : .regular
                        ))
                        .foregroundStyle(
                            selected.wrappedValue == item
                                ? ChallengePlanTheme.ink
                                : ATHLTHTheme.mutedText
                        )
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(
                            selected.wrappedValue == item
                                ? ATHLTHTheme.card
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity)
        .background(
            ATHLTHTheme.cardWarm,
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(ChallengePlanTheme.gold.opacity(0.16),
                        lineWidth: 0.75)
        }
    }

    private var creationRoutePicker:
        some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            if let route =
                    selectedRoute {
                if route.coordinates.count >=
                    2 {
                    Map(
                        initialPosition:
                            .region(
                                challengeRegion(
                                    for: route
                                )
                            )
                    ) {
                        MapPolyline(
                            coordinates:
                                route.coordinates
                                    .map(
                                        \.coordinate
                                    )
                        )
                        .stroke(
                            clubForest,
                            lineWidth: 5
                        )
                    }
                    .allowsHitTesting(false)
                    .frame(height: 130)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 17,
                            style:
                                .continuous
                        )
                    )
                }

                HStack(spacing: 10) {
                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(route.title)
                            .font(
                                .subheadline
                                    .weight(
                                        .semibold
                                    )
                            )

                        Text(
                            String(
                                format:
                                    "%.1f km",
                                route
                                    .distanceKilometers
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    }

                    Spacer()

                    NavigationLink {
                        ChallengeRouteSelectionView(
                            selectedRouteID:
                                $selectedRouteID
                        )
                    } label: {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Change",
                                norwegian: "Bytt"
                            )
                        )
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                NavigationLink {
                    ChallengeRouteSelectionView(
                        selectedRouteID:
                            $selectedRouteID
                    )
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Choose route",
                            norwegian: "Velg rute"
                        ),
                        systemImage: "map.fill"
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                }
                .buttonStyle(
                    .borderedProminent
                )
                .tint(clubForest)
            }
        }
    }

    private var creationParticipantsSection:
        some View {
        creationSection(
            title:
                ATHLTHLocalization.choose(
                    english: "Participants",
                    norwegian: "Deltakere"
                ),
            icon: "person.2.fill"
        ) {
            if preselectedFriends.count == 1,
               let recipient = preselectedFriends.first {
                ATHLTHDirectParticipantRow(
                    recipient: recipient,
                    fallbackTitle: recipient.resolvedName,
                    subtitle: ATHLTHLocalization.choose(
                        english: "Direct challenge · one recipient",
                        norwegian: "Direkte utfordring · én mottaker"
                    )
                )
            } else {
            Button {
                showingInvitePicker =
                    true
            } label: {
                HStack(spacing: 12) {
                    Image(
                        systemName:
                            "person.badge.plus"
                    )
                    .font(
                        .system(
                            size: 17,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        clubForest
                    )
                    .frame(
                        width: 38,
                        height: 38
                    )
                    .background(
                        clubMint,
                        in: RoundedRectangle(
                            cornerRadius: 12,
                            style:
                                .continuous
                        )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Invite friends",
                                norwegian:
                                    "Inviter venner"
                            )
                        )
                        .font(
                            .subheadline
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            .primary
                        )

                        Text(
                            invitees.isEmpty
                                ? (
                                    visibility == .publicProfile
                                        ? ATHLTHLocalization.choose(
                                            english:
                                                "Optional · public users can join",
                                            norwegian:
                                                "Valgfritt · offentlige brukere kan bli med"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english:
                                                "Choose at least one participant",
                                            norwegian:
                                                "Velg minst én deltaker"
                                        )
                                )
                                : (
                                    invitees.count == 1
                                        ? ATHLTHLocalization.choose(
                                            english: "1 invited",
                                            norwegian: "1 invitert"
                                        )
                                        : ATHLTHLocalization.format(
                                            english: "%d invited",
                                            norwegian: "%d invitert",
                                            invitees.count
                                        )
                                )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                    }

                    Spacer()

                    creationInviteeAvatars

                    Image(
                        systemName:
                            "chevron.right"
                    )
                    .font(.caption.bold())
                    .foregroundStyle(
                        .secondary
                    )
                }
            }
            .buttonStyle(.plain)

            }
        }
    }

    @ViewBuilder
    private var creationInviteeAvatars:
        some View {
        if invitees.isEmpty {
            Circle()
                .fill(
                    clubMint
                )
                .frame(
                    width: 34,
                    height: 34
                )
                .overlay {
                    Image(
                        systemName: "plus"
                    )
                    .font(.caption.bold())
                    .foregroundStyle(
                        clubForest
                    )
                }
        } else {
            HStack(spacing: -9) {
                ForEach(
                    Array(
                        invitees.prefix(3)
                    )
                ) { participant in
                    if let profile =
                        social.mutualFollows
                            .first(
                                where: {
                                    $0.userID ==
                                        participant
                                            .userID
                                }
                            ) {
                        SocialAvatar(
                            profile: profile,
                            size: 34
                        )
                        .overlay {
                            Circle()
                                .stroke(
                                    Color.white,
                                    lineWidth: 2
                                )
                        }
                    } else {
                        Circle()
                            .fill(
                                clubMint
                            )
                            .frame(
                                width: 34,
                                height: 34
                            )
                            .overlay {
                                Text(
                                    participant
                                        .displayName
                                        .prefix(1)
                                        .uppercased()
                                )
                                .font(
                                    .caption
                                        .bold()
                                )
                                .foregroundStyle(
                                    clubForest
                                )
                            }
                            .overlay {
                                Circle()
                                    .stroke(
                                        Color.white,
                                        lineWidth: 2
                                    )
                            }
                    }
                }

                if invitees.count > 3 {
                    Circle()
                        .fill(
                            clubForest
                        )
                        .frame(
                            width: 34,
                            height: 34
                        )
                        .overlay {
                            Text(
                                "+\(invitees.count - 3)"
                            )
                            .font(
                                .caption2
                                    .bold()
                            )
                            .foregroundStyle(
                                .white
                            )
                        }
                        .overlay {
                            Circle()
                                .stroke(
                                    Color.white,
                                    lineWidth: 2
                                )
                        }
                }
            }
        }
    }

    private var creationVisibilityTitle:
        String {
        switch visibility {
        case .publicProfile:
            return ATHLTHLocalization.choose(
                english: "Public",
                norwegian: "Offentlig"
            )
        case .friends:
            return ATHLTHLocalization.choose(
                english: "Followers",
                norwegian: "Følgere"
            )
        case .privateOnly:
            return ATHLTHLocalization.choose(
                english: "Private",
                norwegian: "Privat"
            )
        }
    }

    private var creationVisibilityIcon:
        String {
        switch visibility {
        case .publicProfile:
            return "globe"
        case .friends:
            return "person.2.fill"
        case .privateOnly:
            return "lock.fill"
        }
    }

    private var creationVisibilitySubtitle:
        String {
        switch visibility {
        case .publicProfile:
            return ATHLTHLocalization.choose(
                english:
                    "Signed-in ATHLTH users can discover the challenge.",
                norwegian:
                    "Innloggede ATHLTH-brukere kan oppdage utfordringen."
            )
        case .friends:
            return ATHLTHLocalization.choose(
                english:
                    "Limited to your ATHLTH network.",
                norwegian:
                    "Begrenset til ATHLTH-nettverket ditt."
            )
        case .privateOnly:
            return ATHLTHLocalization.choose(
                english:
                    "Only invited participants can access it.",
                norwegian:
                    "Kun inviterte deltakere får tilgang."
            )
        }
    }

    private var creationIsValid: Bool {
        guard !creatingChallenge else {
            return false
        }

        if invitees.isEmpty {
            return false
        }

        if startsAt <= Date().addingTimeInterval(60) &&
            changeProposalFor == nil {
            return false
        }

        if hasEnd &&
            endsAt <= startsAt {
            return false
        }

        if meetupEnabled &&
            meetupCoordinate == nil {
            return false
        }

        switch sport {
        case .running, .walking:
            if sport == .running && runningFocus != .standard {
                guard let template = selectedRunningTemplate else { return false }
                if runningFocus == .intervals {
                    let isCustomRepeatChallenge =
                        runningComparison == .completedRepeats &&
                        template.type == .custom && !template.isBuiltIn
                    guard ATHLTHChallengeIntervalPolicy.hasFixedWorkDuration(template) ||
                          isCustomRepeatChallenge else { return false }
                }
                let availableRepetitions = template.blocks.reduce(0) { total, block in
                    total + (block.kind == .work ? max(1, block.repetitions) : 0)
                }
                return runningFocus != .hills ||
                    ((1...20).contains(runningMinimumRepetitions) &&
                     availableRepetitions >= runningMinimumRepetitions)
            }
            if scoring ==
                .fastestDistance {
                return usesSpecificRoute
                    ? (selectedRouteID != nil ||
                       changeProposalFor?.rules.route != nil)
                    : targetDistanceKm > 0
            }

            if scoring ==
                .farthestInTime {
                return targetDurationMinutes >
                    0
            }

            return true

        case .strength:
            if scoring != .workoutVolume {
                return exerciseLibrary.allExercises.contains {
                    $0.name == exerciseName &&
                    (selectedExerciseID == nil || $0.id == selectedExerciseID)
                }
            }
            return true

        case .heartRate:
            return maximumHeartRateBPM !=
                nil &&
                (1...5).contains(
                    heartRateZone
                )
        }
    }

    private func creationSelectionSheet(
        _ sheet: ChallengeCreationSelectionSheet
    ) -> some View {
        NavigationStack {
            ZStack {
                ATHLTHPremiumCanvas(
                    accent:
                        ATHLTHTheme
                            .premiumGold
                            .opacity(0.14)
                )

                ScrollView {
                    LazyVStack(
                        spacing: 10
                    ) {
                        creationSelectionChoices(
                            sheet
                        )
                    }
                    .padding(16)
                    .frame(
                        maxWidth: 620
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                }
                .scrollIndicators(
                    .hidden
                )
            }
            .navigationTitle(
                selectionSheetTitle(
                    sheet
                )
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        activeSelectionSheet =
                            nil
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func creationSelectionChoices(
        _ sheet: ChallengeCreationSelectionSheet
    ) -> some View {
        switch sheet {
        case .sport:
            ForEach(
                challengeSportOptions
            ) { option in
                selectionSheetButton(
                    title: option.title,
                    subtitle: nil,
                    icon:
                        option.systemImage,
                    selected:
                        sport == option
                ) {
                    sport = option
                    activeSelectionSheet =
                        nil
                }
            }

        case .scoring:
            ForEach(
                scoringOptions
            ) { option in
                selectionSheetButton(
                    title: option.title,
                    subtitle:
                        scoringSubtitle(
                            option
                        ),
                    icon:
                        scoringIcon(
                            option
                        ),
                    selected:
                        effectiveScoring ==
                            option
                ) {
                    scoring = option
                    activeSelectionSheet =
                        nil
                }
            }

        case .course:
            selectionSheetButton(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "Run anywhere",
                        norwegian:
                            "Løp hvor som helst"
                    ),
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Everyone completes the same distance on their own course.",
                        norwegian:
                            "Alle gjennomfører samme distanse på valgfri løype."
                    ),
                icon: "figure.run",
                selected:
                    !usesSpecificRoute
            ) {
                usesSpecificRoute =
                    false
                activeSelectionSheet =
                    nil
            }

            selectionSheetButton(
                title:
                    ATHLTHLocalization.choose(
                        english:
                            "Specific route",
                        norwegian:
                            "Bestemt rute"
                    ),
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Everyone competes on the same saved route.",
                        norwegian:
                            "Alle konkurrerer på den samme lagrede ruten."
                    ),
                icon:
                    "point.topleft.down.to.point.bottomright.curvepath",
                selected:
                    usesSpecificRoute
            ) {
                usesSpecificRoute =
                    true
                activeSelectionSheet =
                    nil
            }

        case .verification:
            ForEach(
                ChallengeVerificationPolicy
                    .allCases
            ) { policy in
                selectionSheetButton(
                    title: policy.title,
                    subtitle:
                        policy.subtitle,
                    icon:
                        "checkmark.shield.fill",
                    selected:
                        verificationPolicy ==
                            policy
                ) {
                    verificationPolicy =
                        policy
                    activeSelectionSheet =
                        nil
                }
            }

        case .visibility:
            selectionSheetButton(
                title:
                    ATHLTHLocalization.choose(
                        english: "Public",
                        norwegian: "Offentlig"
                    ),
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Visible to ATHLTH users.",
                        norwegian:
                            "Synlig for ATHLTH-brukere."
                    ),
                icon: "globe",
                selected:
                    visibility ==
                        .publicProfile
            ) {
                visibility =
                    .publicProfile
                activeSelectionSheet =
                    nil
            }

            selectionSheetButton(
                title:
                    ATHLTHLocalization.choose(
                        english: "Followers",
                        norwegian: "Følgere"
                    ),
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Visible to people who follow you.",
                        norwegian:
                            "Synlig for personer som følger deg."
                    ),
                icon: "person.2.fill",
                selected:
                    visibility ==
                        .friends
            ) {
                visibility =
                    .friends
                activeSelectionSheet =
                    nil
            }

            selectionSheetButton(
                title:
                    ATHLTHLocalization.choose(
                        english: "Private",
                        norwegian: "Privat"
                    ),
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Only invited participants can see it.",
                        norwegian:
                            "Kun inviterte deltakere kan se den."
                    ),
                icon: "lock.fill",
                selected:
                    visibility ==
                        .privateOnly
            ) {
                visibility =
                    .privateOnly
                activeSelectionSheet =
                    nil
            }
        }
    }

    private func selectionSheetButton(
        title: String,
        subtitle: String?,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(
            action: action
        ) {
            ATHLTHPremiumChoiceRow(
                title: title,
                icon: icon,
                subtitle: subtitle,
                selected: selected,
                tint:
                    ATHLTHTheme
                        .premiumGold
            )
        }
        .buttonStyle(.plain)
    }

    private var challengeSportOptions:
        [ATHLTHChallengeSport] {
        if !preselectedFriends.isEmpty &&
            preselectedRouteID == nil {
            return [
                .running,
                .walking,
                .strength
            ]
        }

        return ATHLTHChallengeSport
            .allCases
    }

    private func selectionSheetTitle(
        _ sheet: ChallengeCreationSelectionSheet
    ) -> String {
        switch sheet {
        case .sport:
            return ATHLTHLocalization.choose(
                english: "Activity",
                norwegian: "Aktivitet"
            )
        case .scoring:
            return ATHLTHLocalization.choose(
                english: "Scoring",
                norwegian: "Poengberegning"
            )
        case .course:
            return ATHLTHLocalization.choose(
                english: "Course",
                norwegian: "Løype"
            )
        case .verification:
            return ATHLTHLocalization.choose(
                english: "Verification",
                norwegian: "Verifisering"
            )
        case .visibility:
            return ATHLTHLocalization.choose(
                english: "Visibility",
                norwegian: "Synlighet"
            )
        }
    }

    private var creationInvitePicker:
        some View {
        NavigationStack {
            List {
                if social.mutualFollows
                    .isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english:
                                "No people available",
                            norwegian:
                                "Ingen å invitere ennå"
                        ),
                        systemImage:
                            "person.2.slash",
                        description: Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Follow each other before sending a challenge.",
                                norwegian:
                                    "Dere må følge hverandre før du kan sende en challenge."
                            )
                        )
                    )

                    NavigationLink {
                        SocialHubView(
                            initialTab:
                                .discover
                        )
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Find people",
                                norwegian:
                                    "Finn personer"
                            ),
                            systemImage:
                                "person.badge.plus"
                        )
                    }
                } else {
                    ForEach(
                        social.mutualFollows
                    ) { friend in
                        Button {
                            toggleFriend(friend)
                        } label: {
                            HStack(
                                spacing: 12
                            ) {
                                SocialAvatar(
                                    profile:
                                        friend,
                                    size: 42
                                )

                                VStack(
                                    alignment:
                                        .leading,
                                    spacing: 2
                                ) {
                                    Text(
                                        friend
                                            .resolvedName
                                    )
                                    .font(
                                        .subheadline
                                            .weight(
                                                .semibold
                                            )
                                    )
                                    .foregroundStyle(
                                        .primary
                                    )

                                    Text(
                                        friend
                                            .usernameLabel
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        .secondary
                                    )
                                }

                                Spacer()

                                Image(
                                    systemName:
                                        invitees
                                            .contains(
                                                where: {
                                                    $0.userID ==
                                                        friend
                                                            .userID
                                                }
                                            )
                                            ? "checkmark.circle.fill"
                                            : "circle"
                                )
                                .font(.title3)
                                .foregroundStyle(
                                    invitees
                                        .contains(
                                            where: {
                                                $0.userID ==
                                                    friend
                                                        .userID
                                            }
                                        )
                                        ? clubForest
                                        : .secondary
                                )
                            }
                            .contentShape(
                                Rectangle()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english:
                        "Invite friends",
                    norwegian:
                        "Inviter venner"
                )
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        showingInvitePicker =
                            false
                    }
                }
            }
        }
    }

    private func creationSection<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 9) {
                    Capsule()
                        .fill(ChallengePlanTheme.gold)
                        .frame(width: 3, height: 20)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ChallengePlanTheme.gold)
                    Text(title)
                        .font(.system(size: 23, weight: .regular, design: .serif))
                        .foregroundStyle(ChallengePlanTheme.ink)
                    Spacer(minLength: 0)
                }
                content()
            }
        }
    }

    private var creationDivider:
        some View {
        Divider()
            .overlay(
                ATHLTHTheme.divider
            )
            .padding(.leading, 50)
    }

    private func creationTextField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        icon: String,
        axis: Axis = .horizontal
    ) -> some View {
        HStack(
            alignment:
                axis == .vertical
                    ? .top
                    : .center,
            spacing: 12
        ) {
            Image(
                systemName: icon
            )
            .font(
                .system(
                    size: 17,
                    weight: .semibold
                )
            )
            .foregroundStyle(
                clubForest
            )
            .frame(
                width: 38,
                height: 38
            )
            .background(
                clubMint,
                in: RoundedRectangle(
                    cornerRadius: 12,
                    style: .continuous
                )
            )

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )

                TextField(
                    placeholder,
                    text: text,
                    axis: axis
                )
                .font(.body)
                .lineLimit(
                    axis == .vertical
                        ? 2...4
                        : 1...1
                )
            }
        }
        .padding(.vertical, 2)
    }

    private func creationSelectionRow(
        title: String,
        value: String,
        icon: String,
        subtitle: String? = nil
    ) -> some View {
        ATHLTHPremiumSelectionRow(
            title: title,
            value: value,
            icon: icon,
            subtitle: subtitle,
            tint:
                ATHLTHTheme
                    .premiumGold
        )
    }

    private func creationNumberRow(
        title: String,
        value: Binding<Double>,
        suffix: String,
        icon: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(
                systemName: icon
            )
            .font(
                .system(
                    size: 17,
                    weight: .semibold
                )
            )
            .foregroundStyle(
                clubForest
            )
            .frame(
                width: 38,
                height: 38
            )
            .background(
                clubMint,
                in: RoundedRectangle(
                    cornerRadius: 12,
                    style: .continuous
                )
            )

            Text(title)
                .font(.subheadline)

            Spacer()

            HStack(spacing: 5) {
                TextField(
                    "0",
                    value: value,
                    format:
                        .number
                            .precision(
                                .fractionLength(
                                    0...2
                                )
                            )
                )
                .keyboardType(
                    .decimalPad
                )
                .multilineTextAlignment(
                    .trailing
                )
                .frame(width: 70)

                Text(suffix)
                    .font(.subheadline)
                    .foregroundStyle(
                        .secondary
                    )
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(
                clubMint,
                in: Capsule()
            )
        }
    }

    private func creationDateControl(
        title: String,
        selection: Binding<Date>,
        range: ClosedRange<Date>
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 5
        ) {
            Text(title)
                .font(.caption)
                .foregroundStyle(
                    .secondary
                )

            DatePicker(
                "",
                selection: selection,
                in: range,
                displayedComponents: [
                    .date,
                    .hourAndMinute
                ]
            )
            .labelsHidden()
            .datePickerStyle(.compact)
        }
        .padding(12)
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(
                cornerRadius: 15,
                style: .continuous
            )
        )
    }

    private var typeStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Challenge name",
                        norwegian: "Navn på utfordring"
                    )
                )
                .font(.title3.bold())

                HStack(spacing: 10) {
                    TextField(
                        ATHLTHLocalization.choose(
                            english: "Optional name",
                            norwegian: "Valgfritt navn"
                        ),
                        text: Binding(
                            get: { title },
                            set: { title = String($0.prefix(60)) }
                        )
                    )
                    .textInputAutocapitalization(.words)
                    .font(.body.weight(.medium))

                    if !title.isEmpty {
                        Button {
                            title = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 15)
                .frame(height: 54)
                .background(
                    Color.white.opacity(0.96),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.8)
                }

                Text(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? ATHLTHLocalization.choose(
                            english: "Optional · if left empty, ATHLTH uses “\(automaticTitle)”.",
                            norwegian: "Valgfritt · står feltet tomt, brukes «\(automaticTitle)»."
                        )
                        : ATHLTHLocalization.choose(
                            english: "\(title.count)/60 characters",
                            norwegian: "\(title.count)/60 tegn"
                        )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Short description",
                        norwegian: "Kort beskrivelse"
                    )
                )
                .font(.headline)

                TextField(
                    ATHLTHLocalization.choose(
                        english: "Optional · tell participants what the challenge is about",
                        norwegian: "Valgfritt · fortell deltakerne hva utfordringen går ut på"
                    ),
                    text: Binding(
                        get: { challengeSummary },
                        set: { challengeSummary = String($0.prefix(160)) }
                    ),
                    axis: .vertical
                )
                .lineLimit(2...4)
                .padding(14)
                .background(
                    Color.white.opacity(0.96),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                }

                HStack {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Shown on challenge cards and invitations.",
                            norwegian: "Vises på challenge-kort og invitasjoner."
                        )
                    )
                    Spacer()
                    Text("\(challengeSummary.count)/160")
                        .monospacedDigit()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 11) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Challenge image",
                        norwegian: "Challenge-bilde"
                    )
                )
                .font(.headline)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Choose an ATHLTH image or upload your own.",
                        norwegian: "Velg et ATHLTH-bilde eller last opp ditt eget."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(challengeCoverArtworkOptions, id: \.self) { artwork in
                            Button {
                                selectedCoverArtworkName = artwork
                                selectedCoverImageData = nil
                                selectedCoverPhoto = nil
                                coverWasManuallySelected = true
                            } label: {
                                Image(artwork)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 96, height: 62)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .stroke(
                                                selectedCoverImageData == nil &&
                                                selectedCoverArtworkName == artwork
                                                    ? clubEmerald
                                                    : Color.primary.opacity(0.08),
                                                lineWidth:
                                                    selectedCoverImageData == nil &&
                                                    selectedCoverArtworkName == artwork
                                                        ? 2
                                                        : 0.8
                                            )
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        if selectedCoverImageData == nil &&
                                           selectedCoverArtworkName == artwork {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.white)
                                                .padding(6)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(artwork)
                        }

                        PhotosPicker(
                            selection: $selectedCoverPhoto,
                            matching: .images
                        ) {
                            ZStack {
                                if let data = selectedCoverImageData,
                                   let image = UIImage(data: data) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    VStack(spacing: 5) {
                                        Image(systemName: "photo.badge.plus")
                                            .font(.title3)
                                        Text(
                                            ATHLTHLocalization.choose(
                                                english: "Own",
                                                norwegian: "Eget"
                                            )
                                        )
                                        .font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(clubForest)
                                }
                            }
                            .frame(width: 96, height: 62)
                            .background(clubMint.opacity(0.72))
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(
                                        selectedCoverImageData != nil
                                            ? clubEmerald
                                            : Color.primary.opacity(0.08),
                                        lineWidth: selectedCoverImageData != nil ? 2 : 0.8
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "What are you competing in?",
                        norwegian: "Hva konkurrerer dere i?"
                    )
                )
                .font(.title2.bold())

                LazyVGrid(
                    columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ],
                    spacing: 10
                ) {
                    sportButton(.running)
                    sportButton(.walking)
                    sportButton(.strength)

                    if preselectedFriends.isEmpty {
                        sportButton(.heartRate)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 11) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Scoring",
                        norwegian: "Poengberegning"
                    )
                )
                .font(.title3.bold())

                ForEach(scoringOptions) { option in
                    let selected = scoring == option

                    Button {
                        scoring = option
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: scoringIcon(option))
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(selected ? clubEmerald : clubForest)
                                .frame(width: 44, height: 44)
                                .background(
                                    selected ? clubMint : Color.primary.opacity(0.045),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 4) {
                                Text(option.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)

                                Text(scoringSubtitle(option))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selected ? clubEmerald : Color.secondary.opacity(0.72))
                        }
                        .padding(14)
                        .background(
                            selected ? clubMint.opacity(0.72) : Color.white.opacity(0.96),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(
                                    selected ? clubEmerald.opacity(0.52) : Color.primary.opacity(0.07),
                                    lineWidth: selected ? 1.1 : 0.8
                                )
                        }
                        .shadow(
                            color: Color.black.opacity(selected ? 0.045 : 0.022),
                            radius: 9,
                            y: 4
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var rulesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Set the rules")
                    .font(.title2.bold())

                Spacer()

                Text(advancedRules ? "ADVANCED" : "BASIC")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(ATHLTHTheme.accent)
            }

            Picker(
                "Rule detail",
                selection: $advancedRules
            ) {
                Text("Basic").tag(false)
                Text("Advanced").tag(true)
            }
            .pickerStyle(.segmented)

            switch sport {
            case .running:
                runningRules
            case .walking:
                walkingRules
            case .strength:
                strengthRules
            case .heartRate:
                heartRateRules
            }

            if advancedRules &&
                sport != .running &&
                !(sport == .heartRate &&
                  heartRateAggregation == .totalChallenge) {
                Toggle(
                    "Allow multiple attempts",
                    isOn: $allowMultipleAttempts
                )
                .padding()
                .challengeCard()
            }

            VStack(alignment: .leading, spacing: 7) {
                Label(
                    "Rules lock when the challenge starts",
                    systemImage: "lock.fill"
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    "Once live, target, route, verification and scoring cannot be changed."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding()
            .challengeCard()
        }
    }

    private var runningRules: some View {
        VStack(alignment: .leading, spacing: 14) {
            if scoring == .fastestDistance {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Course")
                        .font(.headline)

                    HStack(spacing: 12) {
                        routeRequirementButton(
                            title: "Run Anywhere",
                            subtitle: "Choose a distance",
                            icon: "figure.run",
                            selected: !usesSpecificRoute,
                            disabled: false
                        ) {
                            usesSpecificRoute = false
                        }

                        routeRequirementButton(
                            title: "Specific Route",
                            subtitle: "Same course",
                            icon:
                                "point.topleft.down.to.point.bottomright.curvepath",
                            selected: usesSpecificRoute,
                            disabled: false
                        ) {
                            usesSpecificRoute = true
                        }
                    }

                    Text(
                        usesSpecificRoute
                            ? "Everyone competes on the same saved route."
                            : "Everyone runs the same distance, but may choose their own course."
                    )
                    .challengeHint()
                }

                if usesSpecificRoute {
                    routeSelectionCard
                } else {
                    numberField(
                        title: "Distance",
                        suffix: "km",
                        value: $targetDistanceKm
                    )
                }
            }

            if scoring == .farthestInTime {
                numberField(
                    title: "Time",
                    suffix: "min",
                    value: $targetDurationMinutes
                )
            }

            if scoring == .fastestDistance &&
                usesSpecificRoute {
                HStack(spacing: 10) {
                    Image(systemName: "location.fill")
                        .foregroundStyle(ChallengePlanTheme.gold)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("GPS verification required")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            "Specific-route challenges must include GPS data."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(ChallengePlanTheme.gold)
                }
                .padding()
                .challengeCard()
            } else {
                Toggle(
                    "Require GPS verification",
                    isOn: $gpsRequired
                )
                .padding()
                .challengeCard()
            }

            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundStyle(ATHLTHTheme.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Verified running only")
                        .font(.subheadline.weight(.semibold))

                    Text(
                        "Running results must come from ATHLTH or a qualifying Apple Health workout. Manual entries are not accepted."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding()
            .challengeCard()

            if advancedRules {
                if scoring == .fastestDistance {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Timing")
                            .font(.headline)

                        Picker(
                            "Timing",
                            selection: $timeBasis
                        ) {
                            ForEach(
                                ChallengeTimeBasis.allCases
                            ) { basis in
                                Text(basis.title)
                                    .tag(basis)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(
                            timeBasis == .elapsed
                                ? "Elapsed time includes pauses."
                                : "Moving time excludes detected stops."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                    .challengeCard()
                }

                if scoring == .fastestDistance &&
                    !usesSpecificRoute {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("Distance tolerance")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(
                                "±\(distanceTolerancePercent.formatted(.number.precision(.fractionLength(0...1))))%"
                            )
                            .font(.subheadline.bold())
                            .monospacedDigit()
                        }

                        Slider(
                            value: $distanceTolerancePercent,
                            in: 0.5...5,
                            step: 0.5
                        )

                        Text(
                            distanceToleranceDescription
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                    .challengeCard()
                }

                if scoring == .fastestDistance &&
                    usesSpecificRoute {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("Allowed route deviation")
                                .font(.subheadline.weight(.semibold))

                            Spacer()

                            Text(
                                "\(Int(allowedRouteDeviationPercent))%"
                            )
                            .font(.subheadline.bold())
                            .monospacedDigit()
                        }

                        Slider(
                            value: allowedRouteDeviationBinding,
                            in: 2...20,
                            step: 1
                        )

                        Text(
                            ATHLTHLocalization.format(
                                english: "Participants must match at least %d%% of the selected route.",
                                norwegian: "Deltakere må matche minst %d %% av den valgte ruten.",
                                Int(routeMatchPercent)
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Divider()

                        HStack {
                            Text("Start & finish tolerance")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(
                                "\(Int(startFinishToleranceMeters)) m"
                            )
                            .font(.subheadline.bold())
                            .monospacedDigit()
                        }

                        Slider(
                            value: $startFinishToleranceMeters,
                            in: 25...500,
                            step: 25
                        )

                        Text(
                            "The attempt must start and finish within this distance of the saved route endpoints."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Divider()

                        Text("Route direction")
                            .font(.subheadline.weight(.semibold))

                        Picker(
                            "Route direction",
                            selection: $routeDirection
                        ) {
                            ForEach(
                                ChallengeRouteDirection.allCases
                            ) { direction in
                                Text(direction.title)
                                    .tag(direction)
                            }
                        }
                        .pickerStyle(.segmented)

                        Divider()

                        Toggle(
                            "Allow target ghost",
                            isOn: $allowTargetGhost
                        )

                        Text(
                            allowTargetGhost
                                ? "Participants may use a synthetic pace ghost to target a chosen finish time on this route."
                                : "Participants must run the challenge route without a synthetic target-time pacer."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Divider()

                        Toggle(
                            "Allow Live Ghost",
                            isOn: $allowLiveGhost
                        )

                        Text(
                            allowLiveGhost
                                ? "Participants can use another active participant as a Live Ghost."
                                : "Live Ghost is disabled for this challenge."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                    .challengeCard()
                }

                if !usesSpecificRoute {
                    VStack(alignment: .leading, spacing: 7) {
                        Toggle(
                            "Allow Live Ghost",
                            isOn: $allowLiveGhost
                        )

                        Text(
                            allowLiveGhost
                                ? "Participants can use another active participant as a Live Ghost. Distance comparison is used when no route is available."
                                : "Live Ghost is disabled for this challenge."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Divider()

                        Toggle(
                            "Allow treadmill",
                            isOn: $allowTreadmill
                        )
                        .disabled(gpsRequired)

                        Text(
                            gpsRequired
                                ? "Turn off GPS verification to allow indoor treadmill runs."
                                : "When enabled, verified indoor runs may qualify without a GPS route."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                    .challengeCard()
                }

                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "Allow multiple attempts",
                        isOn: $allowMultipleAttempts
                    )

                    if allowMultipleAttempts {
                        Divider()

                        Text("Attempt policy")
                            .font(.subheadline.weight(.semibold))

                        Picker(
                            "Attempt policy",
                            selection: $attemptPolicy
                        ) {
                            ForEach(
                                ChallengeAttemptPolicy.allCases
                            ) { policy in
                                Text(policy.title)
                                    .tag(policy)
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker(
                            "Maximum attempts",
                            selection: $attemptLimit
                        ) {
                            Text("Unlimited").tag(0)
                            Text("3").tag(3)
                            Text("5").tag(5)
                        }
                    } else {
                        Text(
                            "Only the first qualifying attempt is recorded."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .challengeCard()

                Button {
                    resetRunningAdvancedRules()
                } label: {
                    Label(
                        "Reset to Recommended",
                        systemImage: "arrow.counterclockwise"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    private var routeSelectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let route = selectedRoute {
                if route.coordinates.count >= 2 {
                    Map(
                        initialPosition: .region(
                            challengeRegion(for: route)
                        )
                    ) {
                        MapPolyline(
                            coordinates:
                                route.coordinates.map(\.coordinate)
                        )
                        .stroke(
                            ATHLTHTheme.accent,
                            style: StrokeStyle(
                                lineWidth: 5,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )

                        if let first = route.coordinates.first {
                            Marker(
                                route.startName ?? "Start",
                                coordinate: first.coordinate
                            )
                            .tint(ATHLTHTheme.accent)
                        }

                        if let last = route.coordinates.last {
                            Marker(
                                route.endName ?? "Finish",
                                coordinate: last.coordinate
                            )
                            .tint(.red)
                        }
                    }
                    .allowsHitTesting(false)
                    .frame(height: 170)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 18,
                            style: .continuous
                        )
                    )
                }

                VStack(alignment: .leading, spacing: 7) {
                    Text(route.title)
                        .font(.headline)

                    if let start = route.startName,
                       let end = route.endName {
                        Text("\(start) → \(end)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 12) {
                        Label(
                            String(
                                format: "%.1f km",
                                route.distanceKilometers
                            ),
                            systemImage: "figure.run"
                        )

                        if let elevation = route.elevationGainMeters {
                            Label(
                                "\(Int(elevation.rounded())) m",
                                systemImage: "mountain.2.fill"
                            )
                        }

                        Label(
                            "\(route.coordinates.count) points",
                            systemImage: "point.3.connected.trianglepath.dotted"
                        )
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    NavigationLink {
                        ChallengeRouteSelectionView(
                            selectedRouteID: $selectedRouteID
                        )
                    } label: {
                        Label(
                            "Change Route",
                            systemImage: "map"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    NavigationLink {
                        RunRouteBuilderView()
                    } label: {
                        Label(
                            "New Route",
                            systemImage: "plus"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "map.fill")
                        .font(.title2)
                        .foregroundStyle(ATHLTHTheme.accent)
                        .frame(width: 50, height: 50)
                        .background(
                            ATHLTHTheme.accentSoft,
                            in: RoundedRectangle(
                                cornerRadius: 14,
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Choose a route")
                            .font(.headline)

                        Text(
                            session.savedRoutes.isEmpty
                                ? "You do not have any saved routes yet."
                                : "Select one of your saved routes or create a new one."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()
                }

                HStack(spacing: 10) {
                    if !session.savedRoutes.isEmpty {
                        NavigationLink {
                            ChallengeRouteSelectionView(
                                selectedRouteID: $selectedRouteID
                            )
                        } label: {
                            Label(
                                "My Routes",
                                systemImage: "map"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accent)
                    }

                    if session.savedRoutes.isEmpty {
                        NavigationLink {
                            RunRouteBuilderView()
                        } label: {
                            Label(
                                "Create New",
                                systemImage: "plus"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accent)
                    } else {
                        NavigationLink {
                            RunRouteBuilderView()
                        } label: {
                            Label(
                                "Create New",
                                systemImage: "plus"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTheme.accent)
                    }
                }
            }
        }
        .padding()
        .challengeCard()
    }

    private var walkingRules:
        some View {
        runningRules
    }

    private var heartRateRules: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Heart-rate zone")
                    .font(.headline)

                HStack(spacing: 7) {
                    ForEach(1...5, id: \.self) { zone in
                        Button {
                            heartRateZone = zone
                        } label: {
                            VStack(spacing: 4) {
                                Text("Z\(zone)")
                                    .font(.subheadline.weight(.bold))
                                Text(heartRateZonePercentText(zone))
                                    .font(.system(size: 9, weight: .medium))
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(
                                heartRateZone == zone
                                    ? .white
                                    : ATHLTHTheme.primaryText
                            )
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(
                                heartRateZone == zone
                                    ? ATHLTHTheme.accent
                                    : Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(
                                    cornerRadius: 14,
                                    style: .continuous
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let maximumHeartRateBPM {
                    HStack(spacing: 11) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                ATHLTHLocalization.format(
                                    english: "Zone %d · %@",
                                    norwegian: "Sone %d · %@",
                                    heartRateZone,
                                    heartRateZoneBPMText(
                                        zone: heartRateZone,
                                        maxHR: maximumHeartRateBPM
                                    )
                                )
                            )
                            .font(.subheadline.weight(.semibold))

                            Text(
                                ATHLTHLocalization.format(
                                    english: "Calculated from your private max HR of %d bpm.",
                                    norwegian: "Beregnet fra din private makspuls på %d bpm.",
                                    maximumHeartRateBPM
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding()
                    .challengeCard()
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(
                            "Maximum heart rate required",
                            systemImage: "heart.slash"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)

                        Text(
                            "ATHLTH compares time in a personal heart-rate zone. Add your maximum heart rate before creating this challenge."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        NavigationLink {
                            PersonalHealthProfileView()
                        } label: {
                            Label(
                                "Set Maximum Heart Rate",
                                systemImage: "heart.text.square"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accent)
                    }
                    .padding()
                    .challengeCard()
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("Leaderboard")
                    .font(.headline)

                Picker(
                    "Leaderboard",
                    selection: $heartRateAggregation
                ) {
                    ForEach(
                        ChallengeHeartRateAggregation.allCases
                    ) { aggregation in
                        Text(aggregation.title)
                            .tag(aggregation)
                    }
                }
                .pickerStyle(.segmented)

                Text(heartRateAggregation.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .challengeCard()

            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundStyle(ATHLTHTheme.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Verified heart-rate data only")
                        .font(.subheadline.weight(.semibold))

                    Text(
                        "Any qualifying workout can count when it contains Apple Health heart-rate samples. Manual heart-rate results are never accepted."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding()
            .challengeCard()

            if advancedRules {
                VStack(alignment: .leading, spacing: 6) {
                    Label(
                        "Personal zones",
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                    .font(.subheadline.weight(.semibold))

                    Text(
                        "Every participant is scored against their own private maximum heart rate. ATHLTH never exposes that value to the challenge or leaderboard."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding()
                .challengeCard()
            }
        }
    }

    private var strengthRules: some View {
        VStack(alignment: .leading, spacing: 14) {
            if scoring != .workoutVolume {
                TextField("Exercise", text: $exerciseName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    exerciseSearchQuery = ""
                    showingExercisePicker = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Choose from ATHLTH exercises",
                        norwegian: "Velg fra ATHLTH-øvelser"
                    ), systemImage: "list.bullet")
                }
            }

            if scoring == .mostReps {
                Toggle("Require a specific weight", isOn: $requiredWeightEnabled)

                if requiredWeightEnabled {
                    numberField(
                        title: "Required weight",
                        suffix: "kg",
                        value: $requiredWeightKg
                    )
                }
            }

            Text(ATHLTHLocalization.choose(
                english: "Manual strength results are allowed and labelled by how they were recorded.",
                norwegian: "Manuelle styrkeresultater er tillatt og merkes etter registreringsmåte."
            ))
            .challengeHint()
        }
    }

    private var peopleStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Who are you challenging?")
                .font(.title2.bold())

            if let route = selectedRoute {
                HStack(spacing: 10) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(
                            ATHLTHTheme.accentSoft,
                            in: RoundedRectangle(
                                cornerRadius: 10,
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Route Challenge")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Text(route.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(
                        String(
                            format: "%.1f km",
                            route.distanceKilometers
                        )
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                .padding()
                .challengeCard()
            }

            participantRow(
                name: session.profile.displayName,
                username: session.profile.username,
                state: "You · Creator"
            )

            if !invitees.isEmpty {
                Text("SELECTED")
                    .font(.caption2.bold())
                    .tracking(1.1)
                    .foregroundStyle(.secondary)

                ForEach(invitees) { participant in
                    HStack(spacing: 12) {
                        Circle()
                            .fill(ATHLTHTheme.accent.opacity(0.10))
                            .frame(width: 42, height: 42)
                            .overlay {
                                Image(systemName: "person.fill")
                                    .foregroundStyle(ATHLTHTheme.accent)
                            }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(participant.displayName)
                                .font(.subheadline.weight(.semibold))
                            if let username = participant.username, !username.isEmpty {
                                Text("@\(username)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Button {
                            invitees.removeAll { $0.userID == participant.userID }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding()
                    .challengeCard()
                }
            }

            Text("FRIENDS")
                .font(.caption2.bold())
                .tracking(1.1)
                .foregroundStyle(.secondary)

            if social.mutualFollows.isEmpty {
                VStack(spacing: 10) {
                    Text("Add friends before sending a challenge.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    NavigationLink {
                        SocialHubView(initialTab: .discover)
                    } label: {
                        Label("Find Friends", systemImage: "person.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accent)
                }
                .frame(maxWidth: .infinity)
                .padding()
                .challengeCard()
            } else {
                ForEach(social.mutualFollows) { friend in
                    Button {
                        toggleFriend(friend)
                    } label: {
                        HStack(spacing: 12) {
                            SocialAvatar(profile: friend, size: 42)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(friend.resolvedName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(friend.usernameLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(
                                systemName: invitees.contains(where: { $0.userID == friend.userID })
                                    ? "checkmark.circle.fill"
                                    : "circle"
                            )
                            .foregroundStyle(
                                invitees.contains(where: { $0.userID == friend.userID })
                                    ? ATHLTHTheme.accent
                                    : .secondary
                            )
                        }
                        .padding()
                        .challengeCard()
                    }
                    .buttonStyle(.plain)
                }
            }

            Picker("Visibility", selection: $visibility) {
                Text("Friends").tag(ProfileVisibility.friends)
                Text("Private").tag(ProfileVisibility.privateOnly)
                Text("Public").tag(ProfileVisibility.publicProfile)
            }
        }
    }

    private var scheduleStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("When does it count?")
                .font(.title2.bold())

            DatePicker(
                "Starts",
                selection: $startsAt,
                in: Date()...,
                displayedComponents: [.date, .hourAndMinute]
            )

            Toggle("Set an end time", isOn: $hasEnd)

            if hasEnd {
                DatePicker(
                    "Ends",
                    selection: $endsAt,
                    in: startsAt...,
                    displayedComponents: [.date, .hourAndMinute]
                )
            }

            Toggle(
                ATHLTHLocalization.choose(
                    english: "Meet and train in person",
                    norwegian: "Møtes og trene fysisk sammen"
                ),
                isOn: $meetupEnabled
            )

            if meetupEnabled {
                TextField("Meetup name", text: $meetupPlaceName)
                    .textFieldStyle(.roundedBorder)

                DatePicker(
                    "Meet at",
                    selection: $meetupAt,
                    in: Date()...,
                    displayedComponents: [.date, .hourAndMinute]
                )

                Text("Tap the map to set the meetup point.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                MeetupLocationPicker(
                    coordinate: $meetupCoordinate,
                    position: $mapPosition
                )

                if selectedRouteID != nil {
                    Button("Use route start") {
                        guard let routeID = selectedRouteID,
                              let route = session.savedRoutes.first(where: { $0.id == routeID }),
                              let first = route.coordinates.first
                        else {
                            return
                        }

                        let coordinate = CLLocationCoordinate2D(
                            latitude: first.latitude,
                            longitude: first.longitude
                        )
                        meetupCoordinate = coordinate
                        mapPosition = .region(
                            MKCoordinateRegion(
                                center: coordinate,
                                span: MKCoordinateSpan(
                                    latitudeDelta: 0.015,
                                    longitudeDelta: 0.015
                                )
                            )
                        )
                    }
                    .font(.caption.weight(.semibold))
                }

                Text("Check-in is explicit. ATHLTH does not continuously share participants’ live location.")
                    .challengeHint()
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ready to challenge")
                .font(.title2.bold())

            ChallengeReviewCard(
                title: resolvedTitle,
                summary: resolvedSummary,
                sport: sport,
                scoring: effectiveScoring,
                verification:
                    sport == .running
                        ? .verifiedRequired
                        : verificationPolicy,
                coverArtworkName:
                    selectedCoverImageData == nil
                        ? selectedCoverArtworkName
                        : nil,
                customImageData: selectedCoverImageData,
                startsAt: startsAt,
                endsAt: hasEnd ? endsAt : nil,
                participantCount: invitees.count + 1
            )

            reviewRow("Starts", startsAt.formatted(date: .abbreviated, time: .shortened))

            if hasEnd {
                reviewRow("Ends", endsAt.formatted(date: .abbreviated, time: .shortened))
            }

            reviewRow(
                "Participants",
                "\(invitees.count + 1)"
            )

            reviewRow(
                "Attempts",
                runningAttemptSummary
            )

            if sport == .running &&
                scoring == .fastestDistance {
                if let route = selectedRoute,
                   usesSpecificRoute {
                    reviewRow("Course", "Specific Route")
                    reviewRow("Route", route.title)

                    if advancedRules {
                        reviewRow(
                            "Route deviation",
                            "\(Int(allowedRouteDeviationPercent))%"
                        )
                        reviewRow(
                            "Start/finish",
                            "Within \(Int(startFinishToleranceMeters)) m"
                        )
                        reviewRow(
                            "Direction",
                            routeDirection.title
                        )
                        reviewRow(
                            "Target ghost",
                            allowTargetGhost
                                ? "Allowed"
                                : "Disabled"
                        )
                        reviewRow(
                            "Live Ghost",
                            allowLiveGhost
                                ? "Allowed"
                                : "Disabled"
                        )
                    }
                } else {
                    reviewRow("Course", "Run Anywhere")
                    reviewRow(
                        "Distance",
                        String(
                            format:
                                "%.1f km",
                            targetDistanceKm
                        )
                    )

                    if advancedRules {
                        reviewRow(
                            "Distance tolerance",
                            "±\(distanceTolerancePercent.formatted(.number.precision(.fractionLength(0...1))))%"
                        )
                        reviewRow(
                            "Treadmill",
                            allowTreadmill
                                ? "Allowed"
                                : "Not allowed"
                        )
                    }
                }

                if advancedRules {
                    reviewRow("Timing", timeBasis.title)
                    reviewRow(
                        "GPS",
                        usesSpecificRoute || gpsRequired
                            ? "Required"
                            : "Optional"
                    )
                }
            }

            if sport == .heartRate {
                reviewRow(
                    "Zone",
                    "Zone \(heartRateZone) · \(heartRateZonePercentText(heartRateZone))"
                )
                reviewRow(
                    "Leaderboard",
                    heartRateAggregation.title
                )
                reviewRow(
                    "Verification",
                    "Verified HR samples only"
                )
            } else if sport == .running {
                reviewRow(
                    "Verification",
                    "Verified only · no manual results"
                )
            }

            if meetupEnabled {
                reviewRow(
                    "Meetup",
                    meetupPlaceName.isEmpty ? "Pinned location" : meetupPlaceName
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Label("Community activity", systemImage: "person.2.wave.2.fill")
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.accent)

                Toggle(
                    "Share this challenge to Community",
                    isOn: $shareToCommunity
                )

                Text(
                    "People who can see the challenge will get a compact challenge card in their Community feed."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding()
            .challengeCard()

            VStack(alignment: .leading, spacing: 6) {
                Label("Fair-play rules", systemImage: "checkmark.shield.fill")
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.accent)
                Text("Only attempts inside the challenge window count. Rules lock at start. Verified and Manual strength results stay visibly different.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .challengeCard()
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button {
                    withAnimation {
                        step -= 1
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .foregroundStyle(clubForest)
                        .frame(width: 54, height: 54)
                        .background(
                            Color.white.opacity(0.94),
                            in: RoundedRectangle(
                                cornerRadius: 22,
                                style: .continuous
                            )
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                if step == 4 {
                    Task {
                        await createChallenge()
                    }
                } else {
                    withAnimation {
                        step += 1
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    if creatingChallenge {
                        ProgressView()
                            .tint(.white)
                    }

                    Text(
                        step == 4
                            ? (
                                creatingChallenge
                                    ? ATHLTHLocalization.choose(
                                        english: "Sending…",
                                        norwegian: "Sender…"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Send Challenge",
                                        norwegian: "Send utfordring"
                                    )
                            )
                            : ATHLTHLocalization.choose(
                                english: "Continue",
                                norwegian: "Fortsett"
                            )
                    )
                    .font(.headline)

                    if step < 4 && !creatingChallenge {
                        Image(systemName: "arrow.right")
                            .font(.subheadline.bold())
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    LinearGradient(
                        colors: [
                            clubForest,
                            clubEmerald
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule(style: .continuous)
                )
                .opacity(
                    canContinue && !creatingChallenge
                        ? 1
                        : 0.34
                )
            }
            .buttonStyle(.plain)
            .disabled(
                !canContinue ||
                creatingChallenge
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private var scoringOptions: [ATHLTHChallengeScoring] {
        switch sport {
        case .running, .walking:
            return [.fastestDistance, .farthestInTime, .mostDistance]
        case .strength:
            return [.heaviestWeight, .mostReps, .exerciseVolume, .workoutVolume]
        case .heartRate:
            return [.heartRateZoneTime]
        }
    }

    private var stepTitle: String {
        [
            ATHLTHLocalization.choose(
                english: "Basics",
                norwegian: "Grunnoppsett"
            ),
            ATHLTHLocalization.choose(
                english: "Rules",
                norwegian: "Regler"
            ),
            ATHLTHLocalization.choose(
                english: "People",
                norwegian: "Personer"
            ),
            ATHLTHLocalization.choose(
                english: "Schedule",
                norwegian: "Tid"
            ),
            ATHLTHLocalization.choose(
                english: "Review",
                norwegian: "Se over"
            )
        ][step]
    }

    private var canContinue: Bool {
        switch step {
        case 0:
            return true
        case 1:
            if sport == .running ||
                sport == .walking {
                if scoring == .fastestDistance {
                    if usesSpecificRoute {
                        return selectedRouteID != nil
                    }

                    return targetDistanceKm > 0
                }

                if scoring == .farthestInTime &&
                    targetDurationMinutes <= 0 {
                    return false
                }

                return true
            }

            if sport == .heartRate {
                return maximumHeartRateBPM != nil &&
                    (1...5).contains(heartRateZone)
            }

            if scoring != .workoutVolume &&
                exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }

            return true

        case 2:
            return !invitees.isEmpty

        case 3:
            if hasEnd && endsAt <= startsAt { return false }
            if meetupEnabled &&
                meetupCoordinate == nil { return false }
            return true

        default:
            return true
        }
    }

    private var selectedRoute: TrainingRoute? {
        guard let selectedRouteID else { return nil }
        return session.savedRoutes.first { $0.id == selectedRouteID }
    }

    private var effectiveScoring: ATHLTHChallengeScoring {
        if sport == .running && runningFocus != .standard {
            if runningFocus == .intervals { return .farthestInTime }
            return runningComparison == .fastestWork
                ? .fastestDistance : .farthestInTime
        }
        if (sport == .running ||
            sport == .walking) &&
            scoring == .fastestDistance &&
            usesSpecificRoute {
            return .fastestRoute
        }

        return scoring
    }

    private var automaticTitle: String {
        ChallengeCreationPolicy
            .automaticTitle(
                sport: sport,
                scoring: effectiveScoring
            )
    }

    /// Names used on this preview are usernames, not public display names.
    /// Fall back only for profiles that have no usable username yet.
    private var creatorHandle: String {
        let handle = session.profile.username
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return handle.isEmpty ? session.profile.displayName : handle
    }

    private var invitedHandles: [String] {
        invitees.map { participant in
            let handle = (participant.username ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return handle.isEmpty ? participant.displayName : handle
        }
    }

    private var resolvedTitle: String {
        ChallengeCreationPolicy.resolvedTitle(
            title,
            sport: sport,
            scoring: effectiveScoring,
            creatorName: session.profile.displayName,
            invitedNames: invitees.map(\.displayName),
            creatorUsername: session.profile.username,
            invitedUsernames: invitees.map(\.username),
            scoringTitle: sport == .running && runningFocus != .standard
                ? sport.title + " • " + runningComparison.title
                : nil
        )
    }

    private var resolvedSummary: String? {
        let clean =
            challengeSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return String(clean.prefix(160))
    }

    private var challengeCoverArtworkOptions: [String] {
        [
            "GoalRunning",
            "GoalSprint",
            "GoalStrength",
            "GoalEndurance",
            "GoalMountain",
            "GoalEvent",
            "GoalAdventure",
            "GoalConsistency",
            "GoalProgress",
            "GoalRecovery",
            "GoalRelax",
            "GoalWalking"
        ]
    }

    private func defaultCoverArtwork(
        for sport: ATHLTHChallengeSport
    ) -> String {
        switch sport {
        case .running: return "GoalRunning"
        case .walking: return "GoalWalking"
        case .strength: return "GoalStrength"
        case .heartRate: return "GoalEndurance"
        }
    }

    @MainActor
    private func prepareChallengeCreation() async {
        restoreCreationDraftIfAvailable()
        if social.mutualFollows.isEmpty {
            // Challenge creation needs friend eligibility, not an
            // expensive full Community/inbox/session reload.
            await social.refreshHomeFriends()
        }

        guard invitees.isEmpty, !preselectedFriends.isEmpty else {
            return
        }
        let allowed = Set(social.mutualFollows.map(\.userID))
        let people = preselectedFriends.filter { allowed.contains($0.userID) }
        invitees = people.map { challengeParticipant($0) }
        if people.count != preselectedFriends.count {
            createError = ATHLTHLocalization.choose(
                english: "Follow each other before sending a challenge.",
                norwegian: "Dere må følge hverandre før du kan sende en utfordring."
            )
        }
    }

    private func challengeParticipant(_ friend: SocialProfileCard) -> ChallengeParticipant {
        ChallengeParticipant(
            userID: friend.userID,
            username: friend.username,
            displayName: friend.resolvedName,
            state: .invited
        )
    }

    private func toggleFriend(_ friend: SocialProfileCard) {
        if invitees.contains(where: { $0.userID == friend.userID }) {
            invitees.removeAll { $0.userID == friend.userID }
        } else {
            invitees.append(challengeParticipant(friend))
        }
    }

    private var creationDraftKey: String {
        // Scope recovery to the owner AND the entry point. A challenge
        // started from a friend's profile must restore that same friend,
        // without overwriting a separate challenge created elsewhere.
        let friends = preselectedFriends.map { $0.userID.uuidString }
            .sorted().joined(separator: "_")
        let route = preselectedRouteID?.uuidString ?? "none"
        let sport = preselectedSport?.rawValue ?? "any"
        let distance = preselectedDistanceKm.map { String(Int($0 * 1_000)) }
            ?? "none"
        return [
            "athlth.challenge.composer.v2",
            session.profile.userID.uuidString, friends,
            route, sport, distance
        ].joined(separator: ".")
    }

    private var canPersistCreationDraft: Bool {
        changeProposalFor == nil
    }

    private func saveCreationDraft() {
        guard canPersistCreationDraft, !completedOrCancelledDraft else { return }
        let data = ATHLTHChallengeCreationDraft(
            title: title, summary: challengeSummary,
            sport: sport, scoring: scoring,
            runningFocus: runningFocus,
            runningComparison: runningComparison,
            runningTemplateID: runningTemplateID,
            runningVenue: intervalRunVenue,
            invited: invitees, startsAt: startsAt,
            endsAt: endsAt, hasEnd: hasEnd,
            coverArtwork: selectedCoverArtworkName,
            allowMultipleAttempts: allowMultipleAttempts
        )
        guard let encoded = try? JSONEncoder().encode(data) else { return }
        UserDefaults.standard.set(encoded, forKey: creationDraftKey)
    }

    private func restoreCreationDraftIfAvailable() {
        guard canPersistCreationDraft,
              let data = UserDefaults.standard.data(forKey: creationDraftKey),
              let draft = try? JSONDecoder().decode(
                  ATHLTHChallengeCreationDraft.self, from: data
              ) else { return }
        // Only restore a selected workout that still exists in the
        // current account's library. Never silently pick another workout.
        recoveredDraftSport = draft.sport
        recoveredDraftFocus = draft.runningFocus
        title = draft.title
        challengeSummary = draft.summary
        sport = draft.sport
        scoring = draft.scoring
        runningFocus = draft.runningFocus
        runningComparison = draft.runningComparison
        intervalRunVenue = draft.runningVenue
        runningTemplateID = draft.runningTemplateID
        invitees = draft.invited
        startsAt = draft.startsAt
        endsAt = draft.endsAt
        hasEnd = draft.hasEnd
        selectedCoverArtworkName = draft.coverArtwork
        allowMultipleAttempts = draft.allowMultipleAttempts
    }

    private func removeCreationDraft() {
        UserDefaults.standard.removeObject(forKey: creationDraftKey)
    }

    @MainActor
    private func createChallenge() async {
        creatingChallenge = true
        createError = nil

        let inviteeIDs =
            Set(
                invitees.compactMap(
                    \.userID
                )
            )

        if changeProposalFor == nil &&
           !inviteeIDs.isEmpty,
           let duplicate =
                challenges.visibleChallenges.first(
                    where: { existing in
                        existing.creatorID ==
                            session.profile.userID &&
                        existing.status != .completed &&
                        existing.status != .cancelled &&
                        existing.title
                            .localizedCaseInsensitiveCompare(
                                resolvedTitle
                            ) == .orderedSame &&
                        existing.sport == sport &&
                        existing.rules.scoring ==
                            effectiveScoring &&
                        abs(
                            existing.rules.startsAt
                                .timeIntervalSince(
                                    startsAt
                                )
                        ) <= 900 &&
                        existing.participants
                            .contains {
                                guard
                                    let userID =
                                        $0.userID
                                else {
                                    return false
                                }

                                return inviteeIDs
                                    .contains(
                                        userID
                                    ) &&
                                    $0.state ==
                                        .invited
                            }
                    }
                ) {
            creatingChallenge = false

            let waitingName =
                duplicate.participants
                    .first(
                        where: {
                            guard
                                let userID =
                                    $0.userID
                            else {
                                return false
                            }

                            return inviteeIDs
                                .contains(
                                    userID
                                ) &&
                                $0.state ==
                                    .invited
                        }
                    )?
                    .displayName

            createError =
                ATHLTHLocalization.choose(
                    english:
                        waitingName.map {
                            "A matching challenge invite to \($0) is already waiting for a response."
                        } ??
                        "A matching challenge invite is already waiting for a response.",
                    norwegian:
                        waitingName.map {
                            "En tilsvarende challenge til \($0) venter allerede på svar."
                        } ??
                        "En tilsvarende challenge venter allerede på svar."
                )
            return
        }

        let challengeID = changeProposalFor?.id ?? UUID()
        var uploadedCoverURL: String? = changeProposalFor?.rules.coverImageURL

        if let selectedCoverImageData {
            // Never upload a proposed image to the live challenge's path:
            // proposed artwork remains separate until creator approval.
            let coverUploadID = changeProposalFor == nil ? challengeID : UUID()
            guard let imageURL =
                    await social.uploadChallengeCover(
                        challengeID: coverUploadID,
                        jpegData: selectedCoverImageData
                    )
            else {
                creatingChallenge = false
                createError =
                    social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "The challenge image could not be uploaded.",
                        norwegian: "Challenge-bildet kunne ikke lastes opp."
                    )
                return
            }

            uploadedCoverURL = imageURL
        }

        let creator = changeProposalFor?.participants.first(where: {
            $0.state == .creator
        }) ?? ChallengeParticipant(
            userID: session.profile.userID,
            username: session.profile.username,
            displayName: session.profile.displayName,
            state: .creator
        )

        let routeSnapshot: ChallengeRouteSnapshot? = usesSpecificRoute
            ? (selectedRoute.map {
                ChallengeRouteSnapshot(
                    routeID: $0.id,
                    title: $0.title,
                    distanceKilometers: $0.distanceKilometers,
                    coordinates: $0.coordinates
                )
            } ?? changeProposalFor?.rules.route)
            : nil

        let meetup: ChallengeMeetup?
        if meetupEnabled,
           let meetupCoordinate {
            meetup = ChallengeMeetup(
                placeName: meetupPlaceName.isEmpty
                    ? "Meetup point"
                    : meetupPlaceName,
                latitude: meetupCoordinate.latitude,
                longitude: meetupCoordinate.longitude,
                scheduledAt: meetupAt,
                checkInRadiusMeters: 150
            )
        } else {
            meetup = nil
        }

        let rules = ATHLTHChallengeRules(
            scoring: effectiveScoring,
            // Strength sets/reps/loads cannot be independently verified by
            // a watch. Keep their origin labels without a policy selector.
            verificationPolicy:
                sport == .strength
                    ? .manualAllowed
                    : .verifiedRequired,
            targetDistanceMeters:
                scoring == .fastestDistance &&
                !usesSpecificRoute &&
                (sport != .running || runningFocus == .standard)
                    ? targetDistanceKm * 1_000
                    : nil,
            targetDurationSeconds: scoring == .farthestInTime &&
                (sport != .running || runningFocus == .standard)
                ? targetDurationMinutes * 60
                : nil,
            timeBasis: timeBasis,
            route: routeSnapshot,
            gpsRequired:
                sport == .running && runningFocus == .hills
                    ? true : (sport == .running && runningFocus == .intervals
                        ? intervalRunVenue == .outdoor
                        : (usesSpecificRoute ? true : gpsRequired)),
            minimumRouteMatchPercent:
                usesSpecificRoute
                    ? routeMatchPercent
                    : nil,
            distanceTolerancePercent:
                (sport == .running ||
                 sport == .walking) &&
                scoring == .fastestDistance &&
                !usesSpecificRoute
                    ? distanceTolerancePercent
                    : nil,
            startFinishToleranceMeters:
                (sport == .running ||
                 sport == .walking) &&
                usesSpecificRoute
                    ? startFinishToleranceMeters
                    : nil,
            routeDirection:
                (sport == .running ||
                 sport == .walking) &&
                usesSpecificRoute
                    ? routeDirection
                    : nil,
            attemptPolicy:
                (sport == .running ||
                 sport == .walking)
                    ? (allowMultipleAttempts
                        ? attemptPolicy
                        : .first)
                    : nil,
            maximumAttempts:
                (sport == .running ||
                 sport == .walking)
                    ? (allowMultipleAttempts
                        ? (attemptLimit == 0
                            ? nil
                            : attemptLimit)
                        : 1)
                    : nil,
            allowTreadmill:
                sport == .running &&
                !usesSpecificRoute
                    ? (runningFocus == .intervals
                        ? intervalRunVenue != .outdoor : allowTreadmill)
                    : nil,
            allowTargetGhost:
                sport == .running &&
                usesSpecificRoute
                    ? allowTargetGhost
                    : nil,
            allowLiveGhost:
                sport == .running
                    ? allowLiveGhost
                    : nil,
            exerciseName: sport == .strength && scoring != .workoutVolume
                ? exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil,
            fixedWeightKilograms: sport == .strength &&
                scoring == .mostReps &&
                requiredWeightEnabled
                ? requiredWeightKg
                : nil,
            heartRateZone:
                sport == .heartRate
                    ? heartRateZone
                    : nil,
            heartRateAggregation:
                sport == .heartRate
                    ? heartRateAggregation
                    : nil,
            summary: resolvedSummary,
            coverArtworkName:
                selectedCoverImageData == nil
                    ? selectedCoverArtworkName
                    : nil,
            coverImageURL: uploadedCoverURL,
            runningFocus: sport == .running && runningFocus != .standard
                ? runningFocus : nil,
            runningComparison: sport == .running && runningFocus != .standard
                ? (runningFocus == .intervals &&
                   !(runningComparison == .completedRepeats &&
                     selectedRunningTemplate?.type == .custom &&
                     selectedRunningTemplate?.isBuiltIn == false)
                    ? .mostWorkDistance : runningComparison)
                : nil,
            runningTemplateID: sport == .running && runningFocus != .standard
                ? runningTemplateID : nil,
            runningMinimumRepetitions: sport == .running &&
                runningFocus == .hills
                ? runningMinimumRepetitions : nil,
            hillMinimumClimbMeters: sport == .running &&
                runningFocus == .hills
                ? hillMinimumClimbMeters : nil,
            runningTemplateSnapshot: sport == .running &&
                runningFocus != .standard
                ? selectedRunningTemplate.map {
                    ATHLTHChallengeRunningTemplateTransfer.portable($0)
                } : nil,
            runningVenueRaw: sport == .running &&
                runningFocus == .intervals ? intervalRunVenue.rawValue : nil,
            startsAt: startsAt,
            endsAt: hasEnd ? endsAt : nil,
            allowMultipleAttempts: allowMultipleAttempts,
            lockRulesAtStart: true,
            meetup: meetup,
            trainTogetherModeRaw: meetupEnabled
                ? ChallengeTrainTogetherMode.physical.rawValue
                : nil
        )

        let challenge = ATHLTHChallenge(
            id: challengeID,
            creatorID: changeProposalFor?.creatorID ?? session.profile.userID,
            title: resolvedTitle,
            sport: sport,
            participants: [creator] + invitees,
            rules: rules,
            visibility: .privateOnly
        )

        if let original = changeProposalFor {
            await sendChangeProposal(original: original, suggested: challenge)
            creatingChallenge = false
            return
        }

        challenges.add(challenge)

        let synced =
            await social.syncChallenge(challenge)

        creatingChallenge = false

        guard synced else {
            challenges.remove(challenge.id)

            if selectedCoverImageData != nil {
                await social.removeChallengeCover(
                    challengeID: challenge.id
                )
            }

            createError =
                social.errorMessage ??
                ATHLTHLocalization.choose(
                    english: "This athlete may not be accepting challenge requests.",
                    norwegian: "Denne brukeren tar kanskje ikke imot challenge-forespørsler."
                )
            return
        }

        await shareChallengeInMessages(
            challenge
        )

        // Never auto-post the challenge or its rules to Community.
        completedOrCancelledDraft = true
        removeCreationDraft()
        dismiss()
    }

    @MainActor
    private func sendChangeProposal(
        original: ATHLTHChallenge,
        suggested: ATHLTHChallenge
    ) async {
        guard !original.rulesAreLocked &&
                original.status != .completed &&
                original.status != .cancelled &&
                original.creatorID != session.profile.userID &&
                original.participants.contains(where: {
                    $0.userID == session.profile.userID &&
                    ($0.state == .invited || $0.state == .accepted)
                }) else {
            createError = ATHLTHLocalization.choose(
                english: "This challenge can no longer be changed.",
                norwegian: "Denne utfordringen kan ikke endres lenger."
            )
            return
        }

        let proposal = ChallengeChangeProposal(
            id: UUID(),
            challengerID: session.profile.userID,
            original: original,
            proposed: suggested,
            submittedAt: Date()
        )
        guard proposal.hasChanges else {
            createError = ATHLTHLocalization.choose(
                english: "Change at least one detail before sending.",
                norwegian: "Endre minst én detalj før du sender."
            )
            return
        }
        do {
            let conversationID = try await messaging.openConversation(
                with: original.creatorID
            )
            let draft = try MessageShareDraft(
                kind: .challenge,
                title: suggested.title,
                subtitle: ATHLTHLocalization.choose(
                    english: "Proposed changes awaiting approval",
                    norwegian: "Endringsforslag venter på godkjenning"
                ),
                snapshot: proposal,
                sourceObjectID: original.id,
                sourceOwnerID: original.creatorID,
                shareVersion: 2
            )
            let sent = await messaging.send(
                to: original.creatorID,
                conversationID: conversationID,
                body: ATHLTHLocalization.choose(
                    english: "I proposed changes to the challenge. Review the red changes.",
                    norwegian: "Jeg foreslår endringer i utfordringen. Se endringene merket med rødt."
                ),
                attachment: draft
            )
            guard sent else {
                createError = messaging.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not send the proposal.",
                        norwegian: "Kunne ikke sende forslaget."
                    )
                return
            }
            dismiss()
        } catch {
            createError = error.localizedDescription
        }
    }

    @MainActor
    private func shareChallengeInMessages(
        _ challenge: ATHLTHChallenge
    ) async {
        guard
            let draft = try? MessageShareDraft(
                kind: .challenge,
                title: challenge.title,
                subtitle:
                    "\(challenge.sport.title) · \(challenge.rules.scoring.title)",
                snapshot: challenge,
                sourceObjectID: challenge.id,
                sourceOwnerID: challenge.creatorID
            )
        else {
            return
        }

        let mutualIDs =
            Set(
                social.mutualFollows
                    .map(\.userID)
            )

        for participant in challenge.participants {
            guard
                participant.state == .invited,
                let recipientID = participant.userID,
                mutualIDs.contains(recipientID)
            else {
                continue
            }

            do {
                let conversationID =
                    try await messaging
                        .openConversation(
                            with: recipientID
                        )

                guard
                    let conversation =
                        messaging.conversation(
                            with: recipientID
                        ),
                    conversation.id == conversationID,
                    conversation.requestStatus == .accepted
                else {
                    continue
                }

                _ = await messaging.send(
                    to: recipientID,
                    conversationID: conversationID,
                    body: nil,
                    attachment: draft
                )
            } catch {
                // The backend challenge invite remains authoritative.
                // Messaging is an additional presentation channel only.
                continue
            }
        }
    }

    private var runningAttemptSummary: String {
        guard sport == .running else {
            return allowMultipleAttempts
                ? "Multiple · best counts"
                : "One"
        }

        guard allowMultipleAttempts else {
            return "One · first counts"
        }

        let limitText =
            attemptLimit == 0
                ? "Unlimited"
                : "Max \(attemptLimit)"

        return "\(limitText) · \(attemptPolicy.shortTitle)"
    }

    private var distanceToleranceDescription: String {
        let target = targetDistanceKm
        let tolerance =
            target * distanceTolerancePercent / 100
        let lower = max(target - tolerance, 0)
        let upper = target + tolerance

        return String(
            format:
                "A %.1f km challenge accepts approximately %.2f–%.2f km.",
            target,
            lower,
            upper
        )
    }

    private func resetRunningAdvancedRules() {
        timeBasis = .elapsed
        distanceTolerancePercent = 2
        routeMatchPercent = 90
        startFinishToleranceMeters = 100
        routeDirection = .sameDirection
        allowMultipleAttempts = true
        attemptPolicy = .best
        attemptLimit = 0
        allowTreadmill = false
        allowTargetGhost = true
        allowLiveGhost = true

        if usesSpecificRoute {
            gpsRequired = true
        } else {
            gpsRequired = true
        }
    }

    private var maximumHeartRateBPM: Int? {
        session.onboardingProfile?.maximumHeartRateBPM
    }

    private func heartRateZonePercentText(
        _ zone: Int
    ) -> String {
        switch zone {
        case 1: return "50–60%"
        case 2: return "60–70%"
        case 3: return "70–80%"
        case 4: return "80–90%"
        default: return "90%+"
        }
    }

    private func heartRateZoneBPMText(
        zone: Int,
        maxHR: Int
    ) -> String {
        let lowerFactor: Double
        let upperFactor: Double

        switch zone {
        case 1:
            lowerFactor = 0.50
            upperFactor = 0.60
        case 2:
            lowerFactor = 0.60
            upperFactor = 0.70
        case 3:
            lowerFactor = 0.70
            upperFactor = 0.80
        case 4:
            lowerFactor = 0.80
            upperFactor = 0.90
        default:
            lowerFactor = 0.90
            upperFactor = 1.00
        }

        let lower = Int(
            ceil(Double(maxHR) * lowerFactor)
        )
        let upper = Int(
            floor(Double(maxHR) * upperFactor)
        )

        return "\(lower)–\(upper) bpm"
    }

    private var allowedRouteDeviationPercent: Double {
        max(0, 100 - routeMatchPercent)
    }

    private var allowedRouteDeviationBinding:
        Binding<Double> {
        Binding(
            get: {
                allowedRouteDeviationPercent
            },
            set: { newValue in
                routeMatchPercent =
                    max(80, min(98, 100 - newValue))
            }
        )
    }

    private func routeRequirementButton(
        title: String,
        subtitle: String,
        icon: String,
        selected: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.title3)

                Text(title)
                    .font(.subheadline.weight(.bold))

                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(
                        selected
                            ? Color.white.opacity(0.80)
                            : .secondary
                    )
            }
            .foregroundStyle(
                selected ? .white : .primary
            )
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(
                selected
                    ? ATHLTHTheme.accent
                    : Color(
                        .secondarySystemGroupedBackground
                    ),
                in: RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
            )
            .opacity(disabled ? 0.42 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func challengeRegion(
        for route: TrainingRoute
    ) -> MKCoordinateRegion {
        let coordinates =
            route.coordinates.map(\.coordinate)

        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(
                    latitude: 59.91,
                    longitude: 10.75
                ),
                span: MKCoordinateSpan(
                    latitudeDelta: 0.08,
                    longitudeDelta: 0.08
                )
            )
        }

        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)

        let minLatitude =
            latitudes.min() ?? first.latitude
        let maxLatitude =
            latitudes.max() ?? first.latitude
        let minLongitude =
            longitudes.min() ?? first.longitude
        let maxLongitude =
            longitudes.max() ?? first.longitude

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude:
                    (minLatitude + maxLatitude) / 2,
                longitude:
                    (minLongitude + maxLongitude) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max(
                    (maxLatitude - minLatitude) * 1.35,
                    0.01
                ),
                longitudeDelta: max(
                    (maxLongitude - minLongitude) * 1.35,
                    0.01
                )
            )
        )
    }

    private func sportButton(
        _ option: ATHLTHChallengeSport
    ) -> some View {
        let selected = sport == option

        return Button {
            sport = option
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 10) {
                    Image(systemName: option.systemImage)
                        .font(.system(size: 24, weight: .semibold))

                    Text(option.title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .foregroundStyle(
                    selected
                        ? Color.white
                        : clubForest
                )
                .frame(maxWidth: .infinity)
                .frame(height: 112)
                .background(
                    selected
                        ? AnyShapeStyle(
                            LinearGradient(
                                colors: [
                                    clubForest,
                                    clubEmerald
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        : AnyShapeStyle(
                            Color.white.opacity(0.96)
                        ),
                    in: RoundedRectangle(
                        cornerRadius: 22,
                        style: .continuous
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 22,
                        style: .continuous
                    )
                    .stroke(
                        selected
                            ? clubEmerald.opacity(0.58)
                            : Color.primary.opacity(0.07),
                        lineWidth: selected ? 1.1 : 0.8
                    )
                }

                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(clubForest)
                        .frame(width: 26, height: 26)
                        .background(
                            Color.white.opacity(0.94),
                            in: Circle()
                        )
                        .padding(9)
                }
            }
            .shadow(
                color: Color.black.opacity(
                    selected ? 0.07 : 0.025
                ),
                radius: 10,
                y: 4
            )
        }
        .buttonStyle(.plain)
    }

    private func numberField(
        title: String,
        suffix: String,
        value: Binding<Double>
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(
                "0",
                value: value,
                format: .number.precision(.fractionLength(0...3))
            )
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .frame(width: 100)

            Text(suffix)
                .foregroundStyle(.secondary)
        }
        .padding()
        .challengeCard()
    }

    private func participantRow(
        name: String,
        username: String,
        state: String
    ) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(ATHLTHTheme.accent.opacity(0.10))
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: "person.fill")
                        .foregroundStyle(ATHLTHTheme.accent)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                if !username.isEmpty && name != "@\(username)" {
                    Text("@\(username)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text(state)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding()
        .challengeCard()
    }

    private func scoringSubtitle(_ scoring: ATHLTHChallengeScoring) -> String {
        switch scoring {
        case .fastestDistance:
            return ATHLTHLocalization.choose(
                english: "Fastest qualifying time wins. Choose your course setup in the next step.",
                norwegian: "Raskeste godkjente tid vinner. Velg løypeoppsett i neste steg."
            )
        case .farthestInTime:
            return ATHLTHLocalization.choose(
                english: "Choose a time window. Furthest verified distance wins.",
                norwegian: "Registrer aktivitet innenfor en tidsperiode. Lengste godkjente distanse vinner."
            )
        case .mostDistance:
            return ATHLTHLocalization.choose(
                english: "Every qualifying run adds to the total.",
                norwegian: "Hver godkjente løpetur legges til totalen. Lengst samlet distanse vinner."
            )
        case .fastestRoute:
            return ATHLTHLocalization.choose(
                english: "Fastest qualifying time on a specific route.",
                norwegian: "Raskeste godkjente tid på en bestemt rute vinner."
            )
        case .heaviestWeight:
            return ATHLTHLocalization.choose(
                english: "Highest qualifying completed set wins.",
                norwegian: "Tyngste godkjente fullførte sett vinner."
            )
        case .mostReps:
            return ATHLTHLocalization.choose(
                english: "Most reps, optionally at a required weight.",
                norwegian: "Flest repetisjoner vinner, eventuelt med et valgt minimum av vekt."
            )
        case .exerciseVolume:
            return ATHLTHLocalization.choose(
                english: "Highest reps × weight volume for one exercise.",
                norwegian: "Høyest repetisjoner × vekt for én øvelse vinner."
            )
        case .workoutVolume:
            return ATHLTHLocalization.choose(
                english: "Highest total volume in one strength workout.",
                norwegian: "Høyest totalvolum i én styrkeøkt vinner."
            )
        case .heartRateZoneTime:
            return ATHLTHLocalization.choose(
                english: "Compete on verified time spent in a personal heart-rate zone.",
                norwegian: "Konkurrer på verifisert tid i en personlig pulssone."
            )
        }
    }

    private func scoringIcon(
        _ scoring: ATHLTHChallengeScoring
    ) -> String {
        switch scoring {
        case .fastestDistance, .fastestRoute:
            return "trophy.fill"
        case .farthestInTime:
            return "clock.fill"
        case .mostDistance:
            return "point.topleft.down.to.point.bottomright.curvepath"
        case .heaviestWeight:
            return "dumbbell.fill"
        case .mostReps:
            return "repeat"
        case .exerciseVolume, .workoutVolume:
            return "chart.bar.fill"
        case .heartRateZoneTime:
            return "heart.fill"
        }
    }

    private func reviewRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

private struct ChallengeRouteSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore

    @Binding var selectedRouteID: UUID?

    var body: some View {
        List {
            if session.savedRoutes.isEmpty {
                ContentUnavailableView(
                    "No saved routes",
                    systemImage: "map",
                    description: Text(
                        "Create a route first, then return here to use it in the challenge."
                    )
                )
            } else {
                Section("My Routes") {
                    ForEach(session.savedRoutes) { route in
                        Button {
                            selectedRouteID = route.id
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "map.fill")
                                    .foregroundStyle(
                                        ATHLTHTheme.accent
                                    )
                                    .frame(width: 34)

                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    Text(route.title)
                                        .font(
                                            .subheadline
                                                .weight(.semibold)
                                        )
                                        .foregroundStyle(.primary)

                                    HStack(spacing: 8) {
                                        Text(
                                            String(
                                                format:
                                                    "%.1f km",
                                                route
                                                    .distanceKilometers
                                            )
                                        )

                                        if let elevation =
                                            route
                                                .elevationGainMeters {
                                            Text(
                                                "· \(Int(elevation.rounded())) m ↑"
                                            )
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(
                                    systemName:
                                        selectedRouteID ==
                                            route.id
                                            ? "checkmark.circle.fill"
                                            : "circle"
                                )
                                .foregroundStyle(
                                    selectedRouteID ==
                                        route.id
                                        ? ATHLTHTheme.accent
                                        : .secondary
                                )
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section {
                NavigationLink {
                    RunRouteBuilderView()
                } label: {
                    Label(
                        "Create New Route",
                        systemImage: "plus.circle.fill"
                    )
                }
            }
        }
        .navigationTitle("Choose Route")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MeetupLocationSearchResult:
    Identifiable {
    let id = UUID()
    let name: String
    let address: String
    let coordinate:
        CLLocationCoordinate2D
}

@MainActor
private final class MeetupLocationSearchStore:
    ObservableObject {
    @Published var query = ""
    @Published private(set) var results:
        [MeetupLocationSearchResult] = []
    @Published private(set) var isSearching =
        false

    private var searchTask:
        Task<Void, Never>?

    deinit {
        searchTask?.cancel()
    }

    func scheduleSearch(
        _ text: String
    ) {
        searchTask?.cancel()

        let trimmed =
            text.trimmingCharacters(
                in:
                    .whitespacesAndNewlines
            )

        guard trimmed.count >= 2 else {
            results = []
            isSearching = false
            return
        }

        searchTask = Task {
            try? await Task.sleep(
                nanoseconds:
                    320_000_000
            )

            guard !Task.isCancelled else {
                return
            }

            await search(trimmed)
        }
    }

    func clear() {
        searchTask?.cancel()
        query = ""
        results = []
        isSearching = false
    }

    private func search(
        _ query: String
    ) async {
        isSearching = true
        defer {
            isSearching = false
        }

        let request =
            MKLocalSearch.Request()
        request.naturalLanguageQuery =
            query

        do {
            let response =
                try await MKLocalSearch(
                    request: request
                )
                .start()

            guard !Task.isCancelled else {
                return
            }

            results =
                response.mapItems
                    .prefix(6)
                    .map { item in
                        let placemark =
                            item.placemark
                        let name =
                            item.name?
                                .trimmingCharacters(
                                    in:
                                        .whitespacesAndNewlines
                                )
                        let address =
                            placemark.title?
                                .trimmingCharacters(
                                    in:
                                        .whitespacesAndNewlines
                                )

                        return MeetupLocationSearchResult(
                            name:
                                (name?.isEmpty ==
                                    false)
                                    ? name!
                                    : (
                                        address?
                                            .isEmpty ==
                                            false
                                            ? address!
                                            : ATHLTHLocalization.choose(
                                                english:
                                                    "Meetup point",
                                                norwegian:
                                                    "Møtested"
                                            )
                                    ),
                            address:
                                address ?? "",
                            coordinate:
                                placemark.coordinate
                        )
                    }
        } catch {
            guard !Task.isCancelled else {
                return
            }

            results = []
        }
    }
}

struct MeetupLocationPicker: View {
    @Binding var coordinate:
        CLLocationCoordinate2D?
    @Binding var position:
        MapCameraPosition
    var onCoordinateSelected:
        ((CLLocationCoordinate2D) -> Void)? =
        nil

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                if let coordinate {
                    Marker(
                        ATHLTHLocalization.choose(
                            english: "Meet here",
                            norwegian: "Møtes her"
                        ),
                        coordinate:
                            coordinate
                    )
                    .tint(
                        ATHLTHTheme
                            .premiumGold
                    )
                }
            }
            .frame(
                maxWidth: .infinity
            )
            .frame(height: 178)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
                .stroke(
                    ATHLTHTheme
                        .border,
                    lineWidth: 0.8
                )
            }
            .overlay(
                alignment:
                    .topLeading
            ) {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Tap to fine-tune",
                        norwegian:
                            "Trykk for å finjustere"
                    ),
                    systemImage:
                        "hand.tap.fill"
                )
                .font(
                    .caption2
                        .weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .padding(
                    .horizontal,
                    10
                )
                .padding(
                    .vertical,
                    7
                )
                .background(
                    .ultraThinMaterial,
                    in: Capsule()
                )
                .padding(10)
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                if let location =
                    proxy.convert(
                        point,
                        from: .local
                    ) {
                    coordinate = location
                    onCoordinateSelected?(
                        location
                    )
                }
            }
        }
        .frame(
            maxWidth: .infinity
        )
    }
}

private struct ChallengeReviewCard: View {
    let title: String
    let summary: String?
    let sport: ATHLTHChallengeSport
    let scoring: ATHLTHChallengeScoring
    let verification: ChallengeVerificationPolicy
    let coverArtworkName: String?
    let customImageData: Data?
    let startsAt: Date
    let endsAt: Date?
    let participantCount: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let customImageData,
                   let image = UIImage(data: customImageData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ChallengeCoverArtworkView(
                        sport: sport,
                        artworkName: coverArtworkName,
                        remoteURL: nil
                    )
                }
            }
            .athlthBoundedFill()
            .frame(maxWidth: .infinity)
            .clipped()

            LinearGradient(
                colors: [.clear, .clear, .black.opacity(0.48)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 6) {
                Label("ATHLTH CHALLENGE", systemImage: sport.systemImage)
                    .font(.caption2.bold())
                    .tracking(1.2)

                Text(title)
                    .font(.title2.bold())
                    .lineLimit(2)

                if let summary, !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(2)
                }

                Text("\(scoring.title) · \(verification.title)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.76))

                HStack(spacing: 12) {
                    Label(
                        startsAt.formatted(
                            date: .abbreviated,
                            time: .omitted
                        ),
                        systemImage: "calendar"
                    )

                    if let endsAt {
                        Text("–")
                        Text(
                            endsAt.formatted(
                                date: .abbreviated,
                                time: .omitted
                            )
                        )
                    }

                    Spacer()

                    Label(
                        "\(participantCount)",
                        systemImage: "person.2.fill"
                    )
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.84))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.24), radius: 4, y: 2)
            .padding()
        }
        .frame(height: 205)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct ChallengeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var challenges: ChallengeStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var runningWorkoutLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var realtime:
        ATHLTHRealtimeSocialStore
    @StateObject private var locationStore = ChallengeLocationStore()

    let challengeID: UUID

    @State private var showingManualStrengthAttempt = false
    @State private var showingCancel = false
    @State private var deletingChallenge = false
    @State private var challengeDeleteError: String?
    @State private var showingChallengeTargetGhost = false
    @State private var showingChangeProposalEditor = false
    @State private var showingChallengeWorkoutInvite = false
    @State private var showingChallengeCancellation = false
    @State private var cancellingChallenge = false
    @State private var challengeCancellationError: String?
    @State private var savedChallengeTemplateID: UUID?
    @State private var treadmillReviewAttempt: ChallengeAttempt?

    private var challenge: ATHLTHChallenge? {
        challenges.challenge(id: challengeID)
    }

    private var currentParticipant: ChallengeParticipant? {
        challenge?.participants.first {
            $0.userID == session.profile.userID
        }
    }

    private var invitedWorkoutPartnerID: UUID? {
        guard let challenge,
              challenge.participants.contains(where: {
                  $0.userID == session.profile.userID &&
                  ($0.state == .creator || $0.state == .accepted ||
                   $0.state == .invited)
              }) else { return nil }
        // Direct 1:1 Train Together only; group challenges keep their
        // existing participant management and privacy protections.
        let others = challenge.participants.compactMap { participant -> UUID? in
            guard participant.userID != session.profile.userID,
                  participant.state != .declined,
                  participant.state != .withdrawn
            else { return nil }
            return participant.userID
        }
        return others.count == 1 ? others[0] : nil
    }

    var body: some View {
        Group {
            if let challenge {
                ScrollView {
                    LazyVStack(spacing: 18) {
                        detailHero(challenge)
                        if challenge.status == .cancelled ||
                           challenge.participants.contains(where: {
                               $0.state == .declined || $0.state == .accepted
                           }) {
                            invitationStatusCard(challenge)
                        }

                        if currentParticipant?.state == .invited &&
                           challenge.status != .cancelled &&
                           challenge.status != .completed {
                            invitationResponseCard(challenge)
                        } else if currentParticipant == nil &&
                                    challenge.visibility == .publicProfile &&
                                    challenge.creatorID != session.profile.userID &&
                                    challenge.status != .completed &&
                                    challenge.status != .cancelled {
                            publicJoinCard(challenge)
                        }

                        if challenge.sport == .heartRate &&
                            session.onboardingProfile?.maximumHeartRateBPM == nil {
                            heartRateProfileRequiredCard
                        }

                        if challenge.scoringStartDate != nil &&
                           challenge.status != .cancelled &&
                           !challenge.expiredWithoutOpponent() {
                            leaderboardCard(challenge)
                        } else if challenge.status != .cancelled {
                            awaitingOpponentCard
                        }
                        rulesCard(challenge)

                        if let sourceTemplate =
                            challenge.rules.runningTemplateSnapshot,
                            challenge.rules.runningFocus != nil {
                            ATHLTHPlanSurface {
                                VStack(alignment: .leading, spacing: 10) {
                                    Label(
                                        sourceTemplate.title,
                                        systemImage: "repeat"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ChallengePlanTheme.ink)
                                    Text(ATHLTHLocalization.choose(
                                        english: "Everyone needs this same structured running workout. Only work intervals are scored.",
                                        norwegian: "Alle må bruke samme løpeøkt. Bare arbeidsdrag teller i resultatet."
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                    if challenge.scoringStartDate == nil {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Waiting for your opponent to accept. Competition workouts cannot be counted yet.",
                                                norwegian: "Venter på at motstanderen godkjenner. Ingen økter kan registreres som konkurranseresultat ennå."
                                            ),
                                            systemImage: "lock.shield"
                                        )
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    } else {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "The invitation is accepted. Prepare pace and incline individually before starting.",
                                                norwegian: "Invitasjonen er godtatt. Velg tempo og stigning individuelt før start."
                                            ),
                                            systemImage: "checkmark.shield"
                                        )
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(ChallengePlanTheme.gold)
                                    }

                                    NavigationLink {
                                        RunningWorkoutDetailView(
                                            workout: runningWorkoutLibrary.allTemplates.first {
                                                $0.id == sourceTemplate.id
                                            } ?? sourceTemplate,
                                            selectionTitle: nil,
                                            onSelect: nil,
                                            onStart: nil
                                        )
                                    } label: {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Set up personal pace and incline",
                                                norwegian: "Tilpass tempo og stigning"
                                            ),
                                            systemImage: "slider.horizontal.3"
                                        )
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(ChallengePlanTheme.gold)

                                    if runningWorkoutLibrary.allTemplates.contains(where: {
                                        $0.id == sourceTemplate.id
                                    }) || savedChallengeTemplateID == sourceTemplate.id {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Workout ready",
                                                norwegian: "Økten er tilgjengelig"
                                            ),
                                            systemImage: "checkmark.circle.fill"
                                        )
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ChallengePlanTheme.gold)
                                    } else {
                                        Button {
                                            var saved = sourceTemplate
                                            saved.isBuiltIn = false
                                            saved.sharedSourceOwnerID = challenge.creatorID
                                            saved.sharedSourceWorkoutID = sourceTemplate.id
                                            runningWorkoutLibrary.save(saved)
                                            savedChallengeTemplateID = sourceTemplate.id
                                        } label: {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "Add workout to My Workouts",
                                                    norwegian: "Legg økten til Mine økter"
                                                ),
                                                systemImage: "plus.circle"
                                            )
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(ChallengePlanTheme.gold)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        if challenge.creatorID != session.profile.userID,
                           (currentParticipant?.state == .invited ||
                            currentParticipant?.state == .accepted),
                           !challenge.rulesAreLocked &&
                           challenge.status != .completed &&
                           challenge.status != .cancelled {
                            Button {
                                showingChangeProposalEditor = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Propose changes to the challenge",
                                        norwegian: "Foreslå endringer i utfordringen"
                                    ),
                                    systemImage: "square.and.pencil"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                            }
                            .buttonStyle(.bordered)
                            .tint(ChallengePlanTheme.gold)
                        }

                        if challenge.sport == .running,
                           challenge.status == .active,
                           (
                               currentParticipant?.state == .creator ||
                               currentParticipant?.state == .accepted
                           ),
                           challenge.rules.targetGhostAllowed ||
                           challenge.rules.liveGhostAllowed {
                            challengeGhostRaceCard(
                                challenge
                            )
                        }

                        if let meetup = challenge.rules.meetup {
                            meetupCard(challenge, meetup: meetup)
                        }

                        if let trainingMode = challenge.rules.trainTogetherMode,
                           let partnerID = invitedWorkoutPartnerID,
                           challenge.status != .cancelled,
                           challenge.status != .completed {
                            ATHLTHPlanSurface {
                                VStack(alignment: .leading, spacing: 10) {
                                    Label(
                                        ATHLTHLocalization.choose(
                                            english: "Private Train Together",
                                            norwegian: "Tren sammen – privat"
                                        ),
                                        systemImage: "person.2.wave.2"
                                    )
                                    .font(.headline)
                                    Text(trainingMode == .physical
                                        ? ATHLTHLocalization.choose(
                                            english: "Plan the workout and invite the other athlete to meet in person.",
                                            norwegian: "Planlegg økten og inviter den andre til å møtes fysisk."
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "Invite the other athlete to complete the same workout.",
                                            norwegian: "Inviter den andre til å gjennomføre samme treningsøkt."
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHTheme.mutedText)

                                    Button {
                                        showingChallengeWorkoutInvite = true
                                    } label: {
                                        Label(
                                            ATHLTHLocalization.choose(
                                                english: "Invite to workout",
                                                norwegian: "Inviter til treningsøkt"
                                            ),
                                            systemImage: "paperplane.fill"
                                        )
                                        .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(ChallengePlanTheme.gold)
                                    .disabled(!social.isMutualFollow(partnerID))
                                }
                            }
                        }

                        participantsCard(challenge)
                        attemptsCard(challenge)

                        // Completion-based sharing is an explicit opt-in.
                        // No invitation or in-progress challenge can be posted.
                        if let myCompletedAttempt = challenge.attempts
                            .filter({
                                $0.userID == session.profile.userID &&
                                challenge.countsAttempt($0)
                            })
                            .sorted(by: { $0.submittedAt > $1.submittedAt })
                            .first {
                            ChallengeResultSharingCard(
                                challenge: challenge,
                                attempt: myCompletedAttempt
                            )
                        }

                        if challenge.sport == .strength,
                           challenge.rules.verificationPolicy.allowsManual,
                           challenge.status == .active {
                            Button {
                                showingManualStrengthAttempt = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Submit Manual Strength Result",
                                        norwegian: "Registrer styrkeresultat"
                                    ),
                                    systemImage: "hand.tap.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTheme.premiumGold)
                            .controlSize(.large)
                        }

                        if challenge.creatorID == session.profile.userID &&
                           challenge.status != .completed &&
                           challenge.status != .cancelled {
                            Button(role: .destructive) {
                                showingChallengeCancellation = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Cancel challenge",
                                        norwegian: "Avlys utfordring"
                                    ),
                                    systemImage: "xmark.circle.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .disabled(cancellingChallenge)

                            Button(role: .destructive) {
                                challengeDeleteError = nil
                                showingCancel = true
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Delete Challenge",
                                        norwegian: "Slett utfordring"
                                    ),
                                    systemImage: "trash"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                    }
                    .padding()
                    .padding(.bottom, 36)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .background(ChallengePlanTheme.canvas.ignoresSafeArea())
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Challenge", norwegian: "Utfordring"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .task {
                    challenges.refreshStatuses()

                    if challenge.sport == .running {
                        await realtime
                            .refreshVisibleLiveSessions(
                                force: true
                            )
                    }

                    if challenge.sport == .heartRate,
                       let maxHR =
                        session.onboardingProfile?.maximumHeartRateBPM {
                        await challenges.syncHeartRateHealthWorkouts(
                            health: health,
                            userID: session.profile.userID,
                            displayName: session.profile.displayName,
                            maximumHeartRateBPM: maxHR
                        )
                    }
                }
                .onChange(
                    of: session.onboardingProfile?.maximumHeartRateBPM
                ) { _, maxHR in
                    guard challenge.sport == .heartRate,
                          let maxHR
                    else {
                        return
                    }

                    Task {
                        await challenges.syncHeartRateHealthWorkouts(
                            health: health,
                            userID: session.profile.userID,
                            displayName: session.profile.displayName,
                            maximumHeartRateBPM: maxHR
                        )
                    }
                }
                .sheet(
                    isPresented:
                        $showingChallengeTargetGhost
                ) {
                    if let route =
                        targetGhostRoute(
                            challenge
                        ) {
                        NavigationStack {
                            TargetGhostSetupView(
                                route: route,
                                challengeTitle:
                                    challenge.title
                            )
                        }
                    }
                }
                .confirmationDialog(
                    ATHLTHLocalization.choose(
                        english: "Cancel the challenge for everyone?",
                        norwegian: "Avlyse utfordringen for alle?"
                    ),
                    isPresented: $showingChallengeCancellation,
                    titleVisibility: .visible
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel challenge", norwegian: "Avlys utfordring"
                        ),
                        role: .destructive
                    ) {
                        cancelChallenge(challenge)
                    }
                    Button(ATHLTHLocalization.choose(
                        english: "Keep challenge", norwegian: "Behold utfordringen"
                    ), role: .cancel) {}
                }
                .alert(
                    ATHLTHLocalization.choose(
                        english: "Cancellation failed",
                        norwegian: "Kunne ikke avlyse"
                    ),
                    isPresented: Binding(
                        get: { challengeCancellationError != nil },
                        set: { if !$0 { challengeCancellationError = nil } }
                    )
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(challengeCancellationError ?? "")
                }
                .sheet(isPresented: $showingChangeProposalEditor) {
                    ChallengeCreationView(changeProposalFor: challenge)
                }
                .sheet(isPresented: $showingChallengeWorkoutInvite) {
                    if let partnerID = invitedWorkoutPartnerID {
                        let meeting = challenge.rules.meetup
                        SessionEditorView(
                            standaloneDate: meeting?.scheduledAt ??
                                challenge.rules.startsAt,
                            partnerID: partnerID,
                            physicalMeetup:
                                challenge.rules.trainTogetherMode != .sameWorkout,
                            initialWorkoutStart: meeting?.scheduledAt ??
                                challenge.rules.startsAt,
                            initialMeetingPoint: meeting.map {
                                PlannedWorkoutMeetingPoint(
                                    name: $0.placeName,
                                    address: $0.placeName,
                                    latitude: $0.latitude,
                                    longitude: $0.longitude
                                )
                            }
                        )
                    }
                }
                .sheet(isPresented: $showingManualStrengthAttempt) {
                    if let currentParticipant {
                        ManualStrengthAttemptView(
                            challengeID: challenge.id,
                            participant: currentParticipant
                        )
                    }
                }
                .sheet(item: $treadmillReviewAttempt) { attempt in
                    ATHLTHChallengeTreadmillReviewView(attempt: attempt) {
                        await social.refreshChallenges(challengeStore: challenges)
                    }
                }
                .sheet(
                    isPresented:
                        $showingCancel
                ) {
                    challengeDeletionSheet(
                        challenge
                    )
                    .presentationDetents([
                        .height(330)
                    ])
                    .presentationDragIndicator(
                        .visible
                    )
                    .interactiveDismissDisabled(
                        deletingChallenge
                    )
                }
            } else {
                ContentUnavailableView(
                    "Challenge unavailable",
                    systemImage: "person.2.slash"
                )
            }
        }
    }

    private func challengeDeletionSheet(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(
                        Color.red.opacity(0.10)
                    )
                    .frame(
                        width: 58,
                        height: 58
                    )

                Image(
                    systemName: "trash.fill"
                )
                .font(
                    .system(
                        size: 24,
                        weight: .semibold
                    )
                )
                .foregroundStyle(.red)
            }

            VStack(spacing: 7) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Delete this challenge?",
                        norwegian:
                            "Slette denne utfordringen?"
                    )
                )
                .font(
                    .title3.weight(.bold)
                )
                .multilineTextAlignment(
                    .center
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "The challenge is removed for everyone, including invitations and recorded attempts. This cannot be undone.",
                        norwegian:
                            "Utfordringen fjernes for alle, inkludert invitasjoner og registrerte forsøk. Dette kan ikke angres."
                    )
                )
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .multilineTextAlignment(
                    .center
                )
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )
            }

            if let challengeDeleteError {
                Text(challengeDeleteError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(
                        .center
                    )
            }

            HStack(spacing: 10) {
                Button {
                    showingCancel = false
                } label: {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Keep",
                            norwegian: "Behold"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 46)
                }
                .buttonStyle(.bordered)
                .disabled(
                    deletingChallenge
                )

                Button(role: .destructive) {
                    deleteChallenge(
                        challenge
                    )
                } label: {
                    HStack(spacing: 7) {
                        if deletingChallenge {
                            ProgressView()
                                .controlSize(.small)
                        }

                        Text(
                            deletingChallenge
                                ? ATHLTHLocalization.choose(
                                    english: "Deleting…",
                                    norwegian: "Sletter…"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Delete",
                                    norwegian: "Slett"
                                )
                        )
                    }
                    .font(
                        .subheadline
                            .weight(.bold)
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 46)
                }
                .buttonStyle(
                    .borderedProminent
                )
                .tint(.red)
                .disabled(
                    deletingChallenge
                )
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 20)
        .background(
            ATHLTHTheme.canvasTop
                .ignoresSafeArea()
        )
    }

    private func cancelChallenge(_ challenge: ATHLTHChallenge) {
        guard !cancellingChallenge,
              challenge.creatorID == session.profile.userID,
              challenge.status != .cancelled
        else { return }
        cancellingChallenge = true
        Task { @MainActor in
            defer { cancellingChallenge = false }
            guard await social.cancelChallenge(challengeID: challenge.id) else {
                challengeCancellationError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Please try again.", norwegian: "Prøv igjen."
                    )
                return
            }
            var cancelled = challenge
            cancelled.status = .cancelled
            challenges.update(cancelled)
            // Direct messages also notify invited athletes in the background.
            // Backend challenge state remains authoritative if a DM cannot send.
            let invitedUserIDs = Set(challenge.participants.compactMap {
                $0.userID == session.profile.userID ? nil : $0.userID
            })
            for recipientID in invitedUserIDs {
                guard social.mutualFollows.contains(where: {
                    $0.userID == recipientID
                }) else { continue }
                if let conversation = try? await messaging.openConversation(
                    with: recipientID
                ) {
                    _ = await messaging.send(
                        to: recipientID,
                        conversationID: conversation,
                        body: ATHLTHLocalization.choose(
                            english: "The challenge \(challenge.title) has been cancelled.",
                            norwegian: "Utfordringen \(challenge.title) er avlyst."
                        ),
                        attachment: nil
                    )
                }
            }
            await social.refreshChallenges(challengeStore: challenges)
        }
    }

    private func invitationStatusCard(_ challenge: ATHLTHChallenge) -> some View {
        let recipient = challenge.participants.first {
            $0.userID == (challenge.creatorID == session.profile.userID
                ? challenge.participants.first(where: {
                    $0.userID != session.profile.userID
                })?.userID
                : session.profile.userID)
        }
        let title: String
        let icon: String
        let highlight: Color
        if challenge.status == .cancelled {
            title = ATHLTHLocalization.choose(
                english: "Challenge cancelled", norwegian: "Utfordringen er avlyst"
            )
            icon = "xmark.octagon.fill"
            highlight = .red
        } else if recipient?.state == .accepted {
            title = ATHLTHLocalization.choose(
                english: "Challenge accepted", norwegian: "Utfordringen er godtatt"
            )
            icon = "checkmark.circle.fill"
            highlight = ChallengePlanTheme.gold
        } else if recipient?.state == .declined {
            title = ATHLTHLocalization.choose(
                english: "Challenge declined", norwegian: "Utfordringen er avslått"
            )
            icon = "xmark.circle.fill"
            highlight = .red
        } else {
            title = ""
            icon = "circle"
            highlight = ChallengePlanTheme.gold
        }

        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
            Text(title)
                .font(.subheadline.weight(.bold))
            Spacer()
        }
        .foregroundStyle(highlight)
        .padding(14)
        .background(
            highlight.opacity(0.07),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .opacity(title.isEmpty ? 0 : 1)
        .frame(height: title.isEmpty ? 0 : nil)
        .accessibilityHidden(title.isEmpty)
    }

    private func deleteChallenge(
        _ challenge: ATHLTHChallenge
    ) {
        guard !deletingChallenge
        else {
            return
        }

        deletingChallenge = true
        challengeDeleteError = nil

        Task { @MainActor in
            let deleted =
                await social
                    .deleteChallenge(
                        challengeID:
                            challenge.id
                    )

            if deleted {
                challenges.remove(
                    challenge.id
                )
                deletingChallenge =
                    false
                showingCancel =
                    false
                dismiss()
            } else {
                deletingChallenge =
                    false
                challengeDeleteError =
                    social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english:
                            "The challenge could not be deleted. Try again.",
                        norwegian:
                            "Utfordringen kunne ikke slettes. Prøv igjen."
                    )
            }
        }
    }

    private var heartRateProfileRequiredCard:
        some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "Set your maximum heart rate",
                            norwegian:
                                "Angi makspuls"
                        ),
                    trailing: nil
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "This challenge uses personal heart-rate zones. Your max HR stays private and is used only to calculate your own zone boundaries.",
                        norwegian:
                            "Denne challengen bruker personlige pulssoner. Makspulsen din forblir privat og brukes kun til å beregne dine egne soner."
                    )
                )
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )

                NavigationLink {
                    PersonalHealthProfileView()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Open Health Profile",
                            norwegian:
                                "Åpne helseprofil"
                        ),
                        systemImage:
                            "heart.text.square.fill"
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                }
                .buttonStyle(
                    .borderedProminent
                )
                .tint(
                    ChallengePlanTheme.gold
                )
                .controlSize(.large)
            }
        }
    }

    private func publicJoinCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "Open challenge",
                            norwegian:
                                "Åpen challenge"
                        ),
                    trailing: nil
                )

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "This public challenge is open to ATHLTH users. Join to enter the leaderboard and submit qualifying results.",
                    norwegian:
                        "Denne offentlige challengen er åpen for ATHLTH-brukere. Bli med for å komme på resultatlisten og registrere tellende resultater."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Button {
                Task {
                    let joined =
                        await social
                            .joinPublicChallenge(
                                challenge.id
                            )

                    if joined {
                        // Joining changes challenge membership, not the
                        // entire social feed or workout-session directory.
                        await social.refreshChallenges(
                            challengeStore: challenges
                        )
                    }
                }
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Join challenge",
                        norwegian: "Bli med"
                    ),
                    systemImage:
                        "person.crop.circle.badge.plus"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(
                ChallengePlanTheme.gold
            )
            .controlSize(.large)
            }
        }
    }

    private func invitationResponseCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 16
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english: "You’ve been challenged",
                            norwegian: "Du har blitt utfordret"
                        ),
                    trailing: nil
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Accept to join the leaderboard. If you decline, you are removed from this challenge.",
                        norwegian:
                            "Godta for å bli med på leaderboardet. Hvis du avslår, fjernes du fra denne challengen."
                    )
                )
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )

                HStack(spacing: 10) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Decline",
                            norwegian: "Avslå"
                        )
                    ) {
                        respondToInvitation(
                            challenge,
                            accept: false
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)

                    Button(
                        ATHLTHLocalization.choose(
                            english: "Accept Challenge",
                            norwegian: "Godta challenge"
                        )
                    ) {
                        respondToInvitation(
                            challenge,
                            accept: true
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.premiumGold)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func respondToInvitation(
        _ challenge: ATHLTHChallenge,
        accept: Bool
    ) {
        guard let participant =
                currentParticipant,
              participant.state == .invited
        else {
            return
        }

        challenges.setParticipantState(
            challengeID: challenge.id,
            participantID: participant.id,
            state:
                accept
                    ? .accepted
                    : .declined
        )

        guard let updated =
                challenges.challenge(
                    id: challenge.id
                )
        else {
            return
        }

        Task {
            let synced =
                await social.syncChallenge(
                    updated
                )

            if !synced {
                challenges.setParticipantState(
                    challengeID: challenge.id,
                    participantID:
                        participant.id,
                    state: .invited
                )
            } else {
                await social.markChallengeInviteRead(
                    challengeID: challenge.id
                )
            }
        }
    }

    private func detailHero(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 16
            ) {
                HStack(
                    alignment: .top,
                    spacing: 16
                ) {
                    VStack(
                        alignment: .leading,
                        spacing: 7
                    ) {
                        Text("ATHLTH CHALLENGE")
                            .font(
                                .caption2
                                    .weight(.bold)
                            )
                            .tracking(2)
                            .foregroundStyle(ChallengePlanTheme.gold)

                        Text(challenge.title)
                            .font(.system(size: 30, weight: .regular, design: .serif))
                            .foregroundStyle(ChallengePlanTheme.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.82)
                    }

                    Spacer(minLength: 8)

                    Image(
                        systemName:
                            challenge.sport
                                .systemImage
                    )
                    .font(
                        .system(
                            size: 29,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(.white)
                    .frame(
                        width: 66,
                        height: 66
                    )
                    .background(ChallengePlanTheme.ink, in: Circle())
                }

                Text(
                    challengeHeroSubtitle(
                        challenge
                    )
                )
                .font(.subheadline)
                .foregroundStyle(ChallengePlanTheme.secondary)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )

                HStack(spacing: 8) {
                    challengeHeroChip(
                        title:
                            heroInviteChipTitle(
                                challenge
                            ),
                        icon: "envelope.fill",
                        emphasized:
                            currentParticipant?
                                .state ==
                            .invited
                    )

                    if challenge.scoringStartDate != nil &&
                       challenge.status != .cancelled &&
                       !challenge.expiredWithoutOpponent() {
                        challengeHeroChip(
                            title: ATHLTHLocalization.choose(
                                english: "Leaderboard", norwegian: "Resultater"
                            ),
                            icon: "chart.bar.fill",
                            emphasized: false
                        )
                    }

                    challengeHeroChip(
                        title:
                            ATHLTHLocalization.choose(
                                english: "Rules",
                                norwegian: "Regler"
                            ),
                        icon:
                            "list.bullet.rectangle.fill",
                        emphasized: false
                    )
                }

                HStack(spacing: 7) {
                    Label(
                        timeText(challenge),
                        systemImage:
                            "clock.fill"
                    )
                    .lineLimit(1)

                    Spacer()

                    if challenge
                        .rulesAreLocked {
                        Label(
                            ATHLTHLocalization
                                .choose(
                                    english:
                                        "Locked",
                                    norwegian:
                                        "Låst"
                                ),
                            systemImage:
                                "lock.fill"
                        )
                    }
                }
                .font(
                    .caption2
                        .weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
            }
        }
    }

    private func challengeHeroSubtitle(
        _ challenge: ATHLTHChallenge
    ) -> String {
        if let summary =
                challenge.rules.summary?
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    ),
           !summary.isEmpty {
            return summary
        }

        if challenge.sport == .running,
           let distance =
                challenge.rules
                    .targetDistanceMeters {
            return ATHLTHLocalization.format(
                english:
                    "Compete with other athletes and see who completes %.2f km fastest.",
                norwegian:
                    "Konkurrer med andre og se hvem som løper %.2f km raskest.",
                distance / 1_000
            )
        }

        return ATHLTHLocalization.format(
            english:
                "Compete with other athletes in %@.",
            norwegian:
                "Konkurrer med andre i %@.",
            challenge.rules
                .scoring.title
        )
    }

    private func heroInviteChipTitle(
        _ challenge: ATHLTHChallenge
    ) -> String {
        if currentParticipant?.state ==
            .invited {
            return ATHLTHLocalization.choose(
                english: "Invitation",
                norwegian: "Invitasjon"
            )
        }

        if challenge.creatorID ==
            session.profile.userID {
            return ATHLTHLocalization.choose(
                english: "Created",
                norwegian: "Opprettet"
            )
        }

        return ATHLTHLocalization.choose(
            english: "Challenge",
            norwegian: "Challenge"
        )
    }

    private func challengeHeroChip(
        title: String,
        icon: String,
        emphasized: Bool
    ) -> some View {
        Label(
            title,
            systemImage: icon
        )
        .font(
            .caption
                .weight(.semibold)
        )
        .foregroundStyle(
            emphasized
                ? Color.white
                : ATHLTHTheme
                    .primaryText
        )
        .lineLimit(1)
        .minimumScaleFactor(0.80)
        .frame(
            maxWidth: .infinity
        )
        .padding(
            .horizontal,
            9
        )
        .padding(
            .vertical,
            10
        )
        .background(
            emphasized
                ? ChallengePlanTheme.gold
                : ATHLTHTheme
                    .cardWarm
                    .opacity(0.72),
            in: Capsule()
        )
    }

    private var awaitingOpponentCard: some View {
        ATHLTHPlanSurface {
            Label(
                ATHLTHLocalization.choose(
                    english: "Waiting for the other athlete to accept",
                    norwegian: "Venter på at motparten skal godta"
                ),
                systemImage: "person.crop.circle.badge.clock"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.primaryText)

            Text(ATHLTHLocalization.choose(
                english: "The leaderboard stays hidden until a challenger accepts. "
                    + "If nobody joins before the deadline, the challenge is cancelled without results.",
                norwegian: "Resultatlisten vises først når noen har godtatt. "
                    + "Hvis ingen blir med før fristen, avlyses utfordringen uten resultat."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private func leaderboardCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        let board =
            challenges.leaderboard(
                for: challenge.id
            )

        return ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                challengeSectionHeader(
                    title: "Leaderboard",
                    trailing:
                        ATHLTHLocalization.counted(
                            board.count,
                            englishSingular:
                                "participant",
                            englishPlural:
                                "participants",
                            norwegianSingular:
                                "deltaker",
                            norwegianPlural:
                                "deltakere"
                        )
                )

                if board.isEmpty {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "No participants yet.",
                            norwegian:
                                "Ingen deltakere enda."
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                    .padding(
                        .vertical,
                        8
                    )
                } else {
                    VStack(spacing: 9) {
                        ForEach(board) { entry in
                            HStack(spacing: 12) {
                                Text(
                                    entry.rank.map {
                                        "\($0)"
                                    } ?? "—"
                                )
                                .font(
                                    .subheadline
                                        .weight(.semibold)
                                        .monospacedDigit()
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                                .frame(width: 24)

                                Circle()
                                    .fill(
                                        ATHLTHTheme
                                            .cardWarm
                                    )
                                    .frame(
                                        width: 44,
                                        height: 44
                                    )
                                    .overlay {
                                        Text(
                                            challengeInitials(
                                                entry.participant
                                                    .displayName
                                            )
                                        )
                                        .font(
                                            .caption
                                                .weight(.semibold)
                                        )
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .primaryText
                                        )
                                    }

                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    Text(
                                        entry.participant
                                            .displayName
                                    )
                                    .font(
                                        .subheadline
                                            .weight(.semibold)
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .primaryText
                                    )
                                    .lineLimit(1)

                                    if let attempt =
                                            entry.bestAttempt {
                                        HStack(spacing: 5) {
                                            Label(
                                                attempt
                                                    .verification
                                                    .title,
                                                systemImage:
                                                    attempt
                                                        .verification
                                                        .systemImage
                                            )

                                            if entry.attemptCount >
                                                1 {
                                                Text(
                                                    "· " +
                                                    ATHLTHLocalization
                                                        .counted(
                                                            entry.attemptCount,
                                                            englishSingular:
                                                                "attempt",
                                                            englishPlural:
                                                                "attempts",
                                                            norwegianSingular:
                                                                "forsøk",
                                                            norwegianPlural:
                                                                "forsøk"
                                                        )
                                                )
                                            }
                                        }
                                        .font(.caption2)
                                        .foregroundStyle(
                                            attempt
                                                .verification ==
                                                .manual
                                                ? Color.orange
                                                : ChallengePlanTheme.gold
                                        )
                                    } else {
                                        Text(
                                            ATHLTHLocalization
                                                .choose(
                                                    english:
                                                        "No result yet",
                                                    norwegian:
                                                        "Ingen resultat enda"
                                                )
                                        )
                                        .font(.caption)
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .mutedText
                                        )
                                    }
                                }

                                Spacer()

                                Text(
                                    leaderboardValue(
                                        entry,
                                        challenge:
                                            challenge
                                    )
                                )
                                .font(
                                    .subheadline
                                        .weight(.semibold)
                                        .monospacedDigit()
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                            }
                            .padding(
                                .horizontal,
                                12
                            )
                            .padding(
                                .vertical,
                                11
                            )
                            .background(
                                Color.white
                                    .opacity(0.58),
                                in:
                                    RoundedRectangle(
                                        cornerRadius:
                                            18,
                                        style:
                                            .continuous
                                    )
                            )
                            .overlay {
                                RoundedRectangle(
                                    cornerRadius: 18,
                                    style:
                                        .continuous
                                )
                                .stroke(
                                    Color.primary
                                        .opacity(0.05),
                                    lineWidth:
                                        0.7
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private func challengeInitials(
        _ name: String
    ) -> String {
        let parts =
            name
                .split(separator: " ")
                .prefix(2)

        let initials =
            parts.compactMap {
                $0.first
            }

        if initials.isEmpty {
            return "A"
        }

        return String(initials)
            .uppercased()
    }

    private func challengeGhostRaceCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        let liveSessions =
            liveGhostSessions(
                for: challenge
            )

        return ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                HStack(spacing: 12) {
                    Image(
                        systemName:
                            "figure.run.circle.fill"
                    )
                    .font(.title2)
                    .foregroundStyle(
                        ChallengePlanTheme.gold
                    )
                    .frame(
                        width: 44,
                        height: 44
                    )
                    .background(
                        ATHLTHTheme.cardWarm,
                        in: RoundedRectangle(
                            cornerRadius: 13,
                            style: .continuous
                        )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 3
                    ) {
                        Text("Ghost Race")
                            .font(.headline)

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Race the clock, chase someone live or start a friend Ghost.",
                                norwegian:
                                    "Løp mot klokken, jag noen live eller start en Friend Ghost."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                        .fixedSize(
                            horizontal: false,
                            vertical: true
                        )
                    }

                    Spacer()

                    NavigationLink {
                        GhostRaceHubView()
                    } label: {
                        Image(
                            systemName:
                                "chevron.right"
                        )
                        .font(
                            .caption.bold()
                        )
                        .foregroundStyle(
                            .secondary
                        )
                    }
                }

                HStack(spacing: 8) {
                    ghostCapabilityPill(
                        title:
                            "Target",
                        icon:
                            "timer",
                        active:
                            challenge.rules
                                .targetGhostAllowed &&
                            challenge.rules.route != nil
                    )

                    ghostCapabilityPill(
                        title:
                            "Live Ghost",
                        icon:
                            "dot.radiowaves.left.and.right",
                        active:
                            challenge.rules
                                .liveGhostAllowed
                    )

                    ghostCapabilityPill(
                        title:
                            ATHLTHLocalization.choose(
                                english: "Friend",
                                norwegian: "Venn"
                            ),
                        icon:
                            "person.2.fill",
                        active: true
                    )
                }

                if challenge.rules
                    .liveGhostAllowed {
                    if liveSessions.isEmpty {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(
                                    ATHLTHTheme
                                        .mutedText
                                        .opacity(0.18)
                                )
                                .frame(
                                    width: 8,
                                    height: 8
                                )

                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "No challenge participant is running live right now. This updates when someone starts a visible run.",
                                    norwegian:
                                        "Ingen deltakere i challengen løper live akkurat nå. Dette oppdateres når noen starter en synlig løpeøkt."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                            .fixedSize(
                                horizontal: false,
                                vertical: true
                            )
                        }
                    } else {
                        VStack(
                            alignment: .leading,
                            spacing: 8
                        ) {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "LIVE NOW",
                                    norwegian:
                                        "LIVE NÅ"
                                )
                            )
                            .font(
                                .caption2
                                    .weight(.bold)
                            )
                            .tracking(1.2)
                            .foregroundStyle(
                                ChallengePlanTheme.gold
                            )

                            ForEach(
                                liveSessions.prefix(3)
                            ) { liveSession in
                                NavigationLink {
                                    GhostRaceHubView()
                                } label: {
                                    HStack(
                                        spacing: 11
                                    ) {
                                        Circle()
                                            .fill(
                                                ChallengePlanTheme.gold
                                            )
                                            .frame(
                                                width: 9,
                                                height: 9
                                            )
                                            .overlay {
                                                Circle()
                                                    .stroke(
                                                        Color.white,
                                                        lineWidth: 2
                                                    )
                                                    .scaleEffect(1.55)
                                            }

                                        VStack(
                                            alignment: .leading,
                                            spacing: 2
                                        ) {
                                            Text(
                                                liveGhostParticipantName(
                                                    liveSession,
                                                    challenge:
                                                        challenge
                                                )
                                            )
                                            .font(
                                                .subheadline
                                                    .weight(.semibold)
                                            )
                                            .foregroundStyle(
                                                ATHLTHTheme
                                                    .primaryText
                                            )

                                            Text(
                                                ATHLTHLocalization.choose(
                                                    english:
                                                        "Running now · use as Live Ghost",
                                                    norwegian:
                                                        "Løper nå · bruk som Live Ghost"
                                                )
                                            )
                                            .font(.caption2)
                                            .foregroundStyle(
                                                ATHLTHTheme
                                                    .mutedText
                                            )
                                        }

                                        Spacer()

                                        Image(
                                            systemName:
                                                "chevron.right"
                                        )
                                        .font(
                                            .caption.bold()
                                        )
                                        .foregroundStyle(
                                            .secondary
                                        )
                                    }
                                    .padding(
                                        .horizontal,
                                        12
                                    )
                                    .frame(
                                        minHeight: 54
                                    )
                                    .background(
                                        ATHLTHTheme.cardWarm
                                            .opacity(0.58),
                                        in: RoundedRectangle(
                                            cornerRadius: 15,
                                            style: .continuous
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(
                                    TapGesture()
                                        .onEnded {
                                            realtime
                                                .selectLiveGhost(
                                                    liveSession
                                                )
                                        }
                                )
                            }
                        }
                    }
                } else {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Live Ghost is disabled by the challenge owner.",
                            norwegian:
                                "Live Ghost er deaktivert av challenge-eieren."
                        ),
                        systemImage:
                            "lock.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                }

                if challenge.rules.route != nil,
                   challenge.rules
                    .targetGhostAllowed {
                    Button {
                        showingChallengeTargetGhost =
                            true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Set Target Ghost",
                                norwegian:
                                    "Sett Target Ghost"
                            ),
                            systemImage:
                                "timer.circle.fill"
                        )
                        .font(
                            .subheadline
                                .weight(.semibold)
                        )
                        .frame(
                            maxWidth: .infinity
                        )
                        .frame(height: 46)
                    }
                    .buttonStyle(
                        .borderedProminent
                    )
                    .tint(
                        ChallengePlanTheme.gold
                    )
                    .disabled(
                        settings
                            .trainingDeviceProvider !=
                            .appleWatch ||
                        !watchConnection
                            .isReady
                    )
                }

                NavigationLink {
                    GhostFriendRaceHubView()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english:
                                "Race a friend with Ghost",
                            norwegian:
                                "Løp Ghost mot en venn"
                        ),
                        systemImage:
                            "person.2.wave.2.fill"
                    )
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 44)
                }
                .buttonStyle(.bordered)
                .tint(
                    ChallengePlanTheme.gold
                )
            }
        }
    }

    private func liveGhostSessions(
        for challenge:
            ATHLTHChallenge
    ) -> [ATHLTHLiveWorkoutSession] {
        guard challenge.rules
                .liveGhostAllowed
        else {
            return []
        }

        let participantIDs =
            Set(
                challenge
                    .participants
                    .filter {
                        $0.state == .creator ||
                        $0.state == .accepted
                    }
                    .compactMap(\.userID)
            )

        return realtime
            .visibleLiveSessions
            .filter {
                $0.activity == "running" &&
                $0.ownerID !=
                    session.profile.userID &&
                participantIDs.contains(
                    $0.ownerID
                )
            }
            .sorted {
                $0.startedAt >
                    $1.startedAt
            }
    }

    private func liveGhostParticipantName(
        _ liveSession:
            ATHLTHLiveWorkoutSession,
        challenge:
            ATHLTHChallenge
    ) -> String {
        challenge
            .participants
            .first {
                $0.userID ==
                    liveSession.ownerID
            }?
            .displayName ??
        ATHLTHLocalization.choose(
            english: "Challenge runner",
            norwegian: "Challenge-deltaker"
        )
    }

    private func ghostCapabilityPill(
        title: String,
        icon: String,
        active: Bool
    ) -> some View {
        Label(
            title,
            systemImage: icon
        )
        .font(
            .system(
                size: 10,
                weight: .semibold
            )
        )
        .foregroundStyle(
            active
                ? ChallengePlanTheme.gold
                : ATHLTHTheme
                    .mutedText
        )
        .frame(
            maxWidth: .infinity
        )
        .frame(height: 32)
        .background(
            active
                ? ATHLTHTheme.cardWarm
                    .opacity(0.72)
                : Color.primary
                    .opacity(0.035),
            in: Capsule()
        )
    }

    private func targetGhostCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(
                        systemName:
                            "timer.circle.fill"
                    )
                    .font(.title2)
                    .foregroundStyle(
                        ATHLTHTheme.premiumGold
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 3
                    ) {
                        Text("Target Ghost")
                            .font(.headline)

                        Text(
                            "Set your own finish time and follow a synthetic pacer around the challenge route."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()
                }

                Button {
                    showingChallengeTargetGhost = true
                } label: {
                    Label(
                        "Set target time",
                        systemImage:
                            "figure.run"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.premiumGold)
                .disabled(
                    settings.trainingDeviceProvider !=
                        .appleWatch ||
                    !watchConnection.isReady
                )
            }
        }
    }

    private func targetGhostRoute(
        _ challenge: ATHLTHChallenge
    ) -> TrainingRoute? {
        guard let snapshot =
                challenge.rules.route,
              snapshot.coordinates.count >= 2
        else {
            return nil
        }

        return TrainingRoute(
            id:
                snapshot.routeID ??
                challenge.id,
            ownerID:
                challenge.creatorID,
            title:
                snapshot.title,
            visibility:
                challenge.visibility,
            coordinates:
                snapshot.coordinates,
            distanceKilometers:
                snapshot.distanceKilometers,
            elevationGainMeters: nil,
            importedFilename: nil,
            createdAt:
                challenge.createdAt,
            startName:
                "Challenge start",
            endName:
                "Challenge finish",
            expectedTravelTimeSeconds:
                nil,
            routeSource:
                "challenge_target_ghost",
            sharedSourceOwnerID:
                challenge.creatorID,
            sharedSourceRouteID:
                snapshot.routeID
        )
    }

    private func rulesCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 0
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Rules",
                            norwegian: "Regler"
                        ),
                    trailing:
                        challenge.rulesAreLocked
                            ? ATHLTHLocalization.choose(
                                english: "Locked",
                                norwegian: "Låst"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Locks at start",
                                norwegian: "Låses ved start"
                            ),
                    trailingIcon:
                        challenge.rulesAreLocked
                            ? "lock.fill"
                            : "lock.open.fill"
                )
                .padding(.bottom, 8)

            ruleRow("Scoring", challenge.rules.scoring.title)
            if challenge.sport != .strength ||
                challenge.rules.verificationPolicy != .manualAllowed {
                // Existing strength challenges with older verification policies
                // still disclose their original restrictions.
                ruleRow("Verification", challenge.rules.verificationPolicy.title)
            }

            if let target = challenge.rules.targetDistanceMeters {
                ruleRow("Distance", String(format: "%.2f km", target / 1_000))
            }

            if let duration = challenge.rules.targetDurationSeconds {
                ruleRow("Time", challengeDuration(duration))
            }

            if let route = challenge.rules.route {
                ruleRow("Route", route.title)
                ruleRow(
                    "Match required",
                    "\(Int(challenge.rules.minimumRouteMatchPercent ?? 90))%"
                )

                if let tolerance =
                    challenge.rules.startFinishToleranceMeters {
                    ruleRow(
                        "Start/finish",
                        "Within \(Int(tolerance)) m"
                    )
                }

                if let direction =
                    challenge.rules.routeDirection {
                    ruleRow(
                        "Direction",
                        direction.title
                    )
                }

                ruleRow(
                    "Target ghost",
                    challenge.rules.targetGhostAllowed
                        ? "Allowed"
                        : "Disabled by creator"
                )
                ruleRow(
                    "Live Ghost",
                    challenge.rules.liveGhostAllowed
                        ? "Allowed"
                        : "Disabled by creator"
                )
            } else if challenge.sport == .running ||
                      challenge.sport == .walking {
                ruleRow(
                    "Course",
                    challenge.sport == .walking
                        ? ATHLTHLocalization.choose(
                            english: "Walk Anywhere",
                            norwegian: "Gå hvor som helst"
                        )
                        : "Run Anywhere"
                )
                ruleRow(
                    "Live Ghost",
                    challenge.rules.liveGhostAllowed
                        ? "Allowed"
                        : "Disabled by creator"
                )

                if let tolerance =
                    challenge.rules.distanceTolerancePercent,
                   challenge.rules.scoring == .fastestDistance {
                    ruleRow(
                        "Distance tolerance",
                        "±\(tolerance.formatted(.number.precision(.fractionLength(0...1))))%"
                    )
                }

                if let allowTreadmill =
                    challenge.rules.allowTreadmill {
                    ruleRow(
                        "Treadmill",
                        allowTreadmill
                            ? "Allowed"
                            : "Not allowed"
                    )
                }
            }

            if challenge.sport == .running ||
                challenge.sport == .walking {
                ruleRow(
                    "Timing",
                    challenge.rules.timeBasis.title
                )
                ruleRow(
                    "GPS",
                    challenge.rules.gpsRequired
                        ? "Required"
                        : "Optional"
                )

                let attemptPolicy =
                    challenge.rules.attemptPolicy ??
                    .best
                let maxAttempts =
                    challenge.rules.maximumAttempts

                if challenge.rules.allowMultipleAttempts {
                    ruleRow(
                        "Attempt policy",
                        attemptPolicy.title
                    )
                    ruleRow(
                        "Attempt limit",
                        maxAttempts.map(String.init)
                            ?? "Unlimited"
                    )
                } else {
                    ruleRow("Attempts", "One")
                }
            }

            if challenge.sport == .heartRate {
                let zone = min(
                    max(challenge.rules.heartRateZone ?? 5, 1),
                    5
                )
                ruleRow("Zone", "Zone \(zone)")
                ruleRow(
                    "Zone range",
                    challengeHeartRateZonePercentText(zone)
                )
                ruleRow(
                    "Leaderboard",
                    (
                        challenge.rules.heartRateAggregation ??
                        .totalChallenge
                    ).title
                )
                ruleRow(
                    "Heart-rate source",
                    "Verified Apple Health"
                )
            }

            if let exercise = challenge.rules.exerciseName {
                ruleRow("Exercise", exercise)
            }

            if let required = challenge.rules.fixedWeightKilograms {
                ruleRow("Required weight", String(format: "%.1f kg", required))
            }

            ruleRow("Starts", challenge.rules.startsAt.formatted(date: .abbreviated, time: .shortened))

            if let endsAt = challenge.rules.endsAt {
                ruleRow("Ends", endsAt.formatted(date: .abbreviated, time: .shortened))
            }
            }
        }
    }

    private func meetupCard(
        _ challenge: ATHLTHChallenge,
        meetup: ChallengeMeetup
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "Meet & Train",
                            norwegian:
                                "Møt & tren"
                        ),
                    trailing:
                        meetup.scheduledAt
                            .formatted(
                                date:
                                    .abbreviated,
                                time:
                                    .shortened
                            ),
                    trailingIcon:
                        "calendar"
                )

            Text(meetup.placeName)
                .font(.title3.weight(.semibold))

            Map(
                initialPosition: .region(
                    MKCoordinateRegion(
                        center: CLLocationCoordinate2D(
                            latitude: meetup.latitude,
                            longitude: meetup.longitude
                        ),
                        span: MKCoordinateSpan(
                            latitudeDelta: 0.012,
                            longitudeDelta: 0.012
                        )
                    )
                )
            ) {
                Marker(
                    meetup.placeName,
                    coordinate: CLLocationCoordinate2D(
                        latitude: meetup.latitude,
                        longitude: meetup.longitude
                    )
                )
                .tint(ATHLTHTheme.accent)
            }
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            if let participant = currentParticipant {
                let checkIn = challenge.checkIns.first {
                    $0.participantID == participant.id
                }

                if let checkIn {
                    Label(
                        checkIn.verifiedNearMeetup
                            ? "Checked in · location verified"
                            : "Checked in",
                        systemImage: checkIn.verifiedNearMeetup
                            ? "checkmark.seal.fill"
                            : "checkmark.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accent)
                } else {
                    Button {
                        Task {
                            let location = await locationStore.requestCurrentLocation()
                            challenges.checkIn(
                                challengeID: challenge.id,
                                participantID: participant.id,
                                currentLocation: location
                            )
                        }
                    } label: {
                        HStack {
                            if locationStore.isLocating {
                                ProgressView()
                                    .tint(.white)
                            }
                            Label(
                                locationStore.isLocating ? "Checking location…" : "I'm here",
                                systemImage: "mappin.circle.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHTheme.accent)
                    .disabled(locationStore.isLocating)
                }
            }

            if let error = locationStore.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }

            Text("Check-in is explicit. ATHLTH requests a one-time location only when you press “I'm here”; it does not continuously expose your live location to other participants.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func participantsCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Participants",
                            norwegian: "Deltakere"
                        ),
                    trailing:
                        "\(challenge.participants.count)"
                )

                ForEach(
                    challenge.participants
                ) { participant in
                    HStack(spacing: 12) {
                        Circle()
                            .fill(
                                ATHLTHTheme
                                    .cardWarm
                            )
                            .frame(
                                width: 40,
                                height: 40
                            )
                            .overlay {
                                Text(
                                    challengeInitials(
                                        participant
                                            .displayName
                                    )
                                )
                                .font(
                                    .caption
                                        .weight(.semibold)
                                )
                            }

                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            Text(
                                participant
                                    .displayName
                            )
                            .font(
                                .subheadline
                                    .weight(.semibold)
                            )

                            if let username =
                                    participant
                                        .username {
                                Text(
                                    "@\(username)"
                                )
                                .font(.caption2)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                            }
                        }

                        Spacer()

                        Text(
                            participantState(
                                participant.state
                            )
                        )
                        .font(
                            .caption2
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            participant.state ==
                                .accepted ||
                            participant.state ==
                                .creator
                                ? ChallengePlanTheme.gold
                                : ATHLTHTheme
                                    .mutedText
                        )
                        .padding(
                            .horizontal,
                            8
                        )
                        .padding(
                            .vertical,
                            5
                        )
                        .background(
                            (
                                participant.state ==
                                    .accepted ||
                                participant.state ==
                                    .creator
                                    ? ChallengePlanTheme.gold
                                    : Color.secondary
                            )
                            .opacity(0.08),
                            in: Capsule()
                        )
                    }
                    .padding(
                        .horizontal,
                        12
                    )
                    .padding(
                        .vertical,
                        10
                    )
                    .background(
                        Color.white
                            .opacity(0.55),
                        in:
                            RoundedRectangle(
                                cornerRadius: 17,
                                style:
                                    .continuous
                            )
                    )
                }
            }
        }
    }

    private func attemptsCard(
        _ challenge: ATHLTHChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            VStack(
                alignment: .leading,
                spacing: 10
            ) {
                challengeSectionHeader(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Attempts",
                            norwegian: "Forsøk"
                        ),
                    trailing:
                        challenge.attempts.filter { challenge.showsAttempt($0) }.isEmpty
                            ? nil
                            : "\(challenge.attempts.filter { challenge.showsAttempt($0) }.count)"
                )

            if challenge.attempts.filter({ challenge.showsAttempt($0) }).isEmpty {
                Text("No attempts yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(challenge.attempts.filter { challenge.showsAttempt($0) }.sorted { $0.submittedAt > $1.submittedAt }.prefix(10)) { attempt in
                    HStack(alignment: .top, spacing: 10) {
                        Image(
                            systemName: attempt.isEligible
                                ? attempt.verification.systemImage
                                : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(
                            attempt.isEligible
                                ? (attempt.verification == .manual ? .orange : ATHLTHTheme.accent)
                                : .orange
                        )
                        .frame(width: 24)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(attempt.participantName)
                                    .font(.subheadline.weight(.semibold))
                                Text("·")
                                    .foregroundStyle(.secondary)
                                Text(attempt.verification.title)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(
                                        attempt.verification == .manual
                                            ? .orange
                                            : ATHLTHTheme.accent
                                    )
                            }

                            Text(attempt.detail)
                                .font(.caption)

                            if ATHLTHChallengeTreadmillReviewPolicy.mayReview(
                                attempt,
                                challenge: challenge,
                                currentUserID: session.profile.userID
                            ) {
                                Button {
                                    treadmillReviewAttempt = attempt
                                } label: {
                                    Label(
                                        ATHLTHLocalization.choose(
                                            english: "Review treadmill distance",
                                            norwegian: "Gjennomgå tredemølledistanse"
                                        ),
                                        systemImage: "pencil.line"
                                    )
                                    .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(ChallengePlanTheme.gold)
                                .padding(.top, 5)
                            }

                            if let reason = attempt.ineligibilityReason {
                                Text(reason)
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }

                            if let match = attempt.routeMatchPercent {
                                Text("Route match \(match, specifier: "%.0f")%")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Text(attempt.submittedAt, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Divider().opacity(0.45)
                }
            }
            }
        }
    }

    private func leaderboardValue(
        _ entry: ChallengeLeaderboardEntry,
        challenge: ATHLTHChallenge
    ) -> String {
        guard let score = entry.score else { return "—" }

        switch challenge.rules.scoring {
        case .fastestDistance, .fastestRoute:
            return challengeDuration(score)
        case .farthestInTime, .mostDistance:
            return String(format: "%.2f km", score / 1_000)
        case .heaviestWeight:
            return String(format: "%.1f kg", score)
        case .mostReps:
            return "\(Int(score.rounded())) reps"
        case .exerciseVolume, .workoutVolume:
            return String(format: "%.0f kg", score)
        case .heartRateZoneTime:
            return challengeDuration(score)
        }
    }

    private func challengeHeartRateZonePercentText(
        _ zone: Int
    ) -> String {
        switch zone {
        case 1: return "50–60% of personal max HR"
        case 2: return "60–70% of personal max HR"
        case 3: return "70–80% of personal max HR"
        case 4: return "80–90% of personal max HR"
        default: return "90%+ of personal max HR"
        }
    }

    private func challengeSectionHeader(
        title: String,
        trailing: String?,
        trailingIcon: String? = nil
    ) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(
                cornerRadius: 2,
                style: .continuous
            )
            .fill(ChallengePlanTheme.gold)
            .frame(
                width: 4,
                height: 30
            )

            Text(title)
                .font(.system(size: 23, weight: .regular, design: .serif))
                .foregroundStyle(ChallengePlanTheme.ink)

            Spacer()

            if let trailing {
                if let trailingIcon {
                    Label(
                        trailing,
                        systemImage:
                            trailingIcon
                    )
                    .font(
                        .caption
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                } else {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                }
            }
        }
    }

    private func ruleRow(
        _ title: String,
        _ value: String
    ) -> some View {
        HStack(
            alignment: .firstTextBaseline,
            spacing: 14
        ) {
            Text(title)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )

            Spacer(minLength: 18)

            Text(value)
                .font(
                    .subheadline
                        .weight(.medium)
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .multilineTextAlignment(
                    .trailing
                )
        }
        .font(.subheadline)
        .padding(
            .vertical,
            9
        )
        .overlay(
            alignment: .bottom
        ) {
            Rectangle()
                .fill(
                    Color.primary
                        .opacity(0.055)
                )
                .frame(height: 0.7)
        }
    }

    private func timeText(_ challenge: ATHLTHChallenge) -> String {
        if challenge.scoringStartDate == nil &&
           challenge.status != .cancelled &&
           challenge.status != .completed {
            return ATHLTHLocalization.choose(
                english: "Waiting for acceptance",
                norwegian: "Venter på aksept"
            )
        }
        if challenge.status == .active, let end = challenge.rules.endsAt {
            return end.formatted(.relative(presentation: .named))
        }

        if challenge.status == .upcoming || challenge.status == .invited {
            return "Starts " + challenge.rules.startsAt.formatted(date: .abbreviated, time: .shortened)
        }

        return challenge.status.rawValue.capitalized
    }

    private func participantState(_ state: ChallengeParticipantState) -> String {
        switch state {
        case .creator: return "Creator"
        case .invited: return "Invited"
        case .accepted: return "Accepted"
        case .declined: return "Declined"
        case .withdrawn:
            return ATHLTHLocalization.choose(
                english: "Withdrawn",
                norwegian: "Trukket tilbake"
            )
        }
    }
}

struct ManualStrengthAttemptView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var challenges: ChallengeStore

    let challengeID: UUID
    let participant: ChallengeParticipant

    @State private var weightKg = 0.0
    @State private var reps = 0
    @State private var volumeKg = 0.0
    @State private var note = ""
    @State private var error: String?

    private var challenge: ATHLTHChallenge? {
        challenges.challenge(id: challengeID)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let challenge {
                    Section("Result") {
                        switch challenge.rules.scoring {
                        case .heaviestWeight:
                            numericField(
                                title: "Weight",
                                suffix: "kg",
                                value: $weightKg
                            )
                            Stepper(
                                "Reps: \(reps)",
                                value: $reps,
                                in: 0...200
                            )

                        case .mostReps:
                            if let fixed = challenge.rules.fixedWeightKilograms {
                                LabeledContent("Required weight") {
                                    Text("\(fixed, specifier: "%.1f") kg")
                                }
                            } else {
                                numericField(
                                    title: "Weight",
                                    suffix: "kg",
                                    value: $weightKg
                                )
                            }

                            Stepper(
                                "Reps: \(reps)",
                                value: $reps,
                                in: 0...500
                            )

                        case .exerciseVolume, .workoutVolume:
                            numericField(
                                title: "Total volume",
                                suffix: "kg",
                                value: $volumeKg
                            )

                        default:
                            EmptyView()
                        }
                    }

                    Section("Manual verification") {
                        Label("Manual result", systemImage: "hand.tap.fill")
                            .foregroundStyle(.orange)

                        Text("This attempt will be visible in the leaderboard with a Manual label.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        TextField("Note or context (optional)", text: $note, axis: .vertical)
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Submit Result")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        submit()
                    }
                }
            }
        }
    }

    private func numericField(
        title: String,
        suffix: String,
        value: Binding<Double>
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(
                "0",
                value: value,
                format: .number.precision(.fractionLength(0...2))
            )
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .frame(width: 100)
            Text(suffix)
                .foregroundStyle(.secondary)
        }
    }

    private var effectiveWeight: Double? {
        guard let challenge else {
            return weightKg > 0 ? weightKg : nil
        }

        if challenge.rules.scoring == .mostReps,
           let fixed = challenge.rules.fixedWeightKilograms {
            return fixed
        }

        return weightKg > 0 ? weightKg : nil
    }

    private func submit() {
        do {
            try challenges.submitManualStrengthAttempt(
                challengeID: challengeID,
                participantID: participant.id,
                participantName: participant.displayName,
                weightKilograms: effectiveWeight,
                reps: reps > 0 ? reps : nil,
                volumeKilograms: volumeKg > 0 ? volumeKg : nil,
                note: note
            )
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private func challengeDuration(_ value: TimeInterval) -> String {
    let seconds = max(Int(value.rounded()), 0)
    let hours = seconds / 3_600
    let minutes = (seconds % 3_600) / 60
    let remaining = seconds % 60

    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, remaining)
    }

    return String(format: "%d:%02d", minutes, remaining)
}

private extension View {
    func challengeCard() -> some View {
        self
            .background(
                LinearGradient(
                    colors: [Color.white, ChallengePlanTheme.soft.opacity(0.55)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: ChallengePlanTheme.radius,
                                     style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: ChallengePlanTheme.radius,
                                 style: .continuous)
                    .stroke(ChallengePlanTheme.line, lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.035), radius: 9, y: 4)
    }

    func challengeHint() -> some View {
        self
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ATHLTHTheme.accent.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 14)
            )
    }
}

private extension Double {
    var cleanChallengeNumber: String {
        if abs(self - rounded()) < 0.001 {
            return String(Int(rounded()))
        }
        return String(format: "%.1f", self)
    }
}
