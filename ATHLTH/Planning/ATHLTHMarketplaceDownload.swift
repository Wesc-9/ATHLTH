import Foundation
import Observation
import Supabase
import SwiftUI

/// Downloads marketplace content straight from the list. What arrives is an
/// independent private copy in Mine, exactly as from the item's own page.
@MainActor
@Observable
final class ATHLTHMarketplaceDownloads {
    enum Phase: Equatable { case own, ready, working, saved }

    struct Notice: Equatable {
        let id = UUID()
        let text: String
        let failed: Bool
    }

    private struct PublicationSource: Decodable {
        let id: UUID
        let source_id: UUID
    }
    private struct ApprovedRevision: Decodable { let revision: Int }
    private enum Problem: Error { case unavailable }

    var notice: Notice?
    private(set) var working: Set<String> = []
    /// A publication has its own id. Copies remember the plan or workout it came from.
    private var publicationSources: [UUID: UUID] = [:]

    func phase(of item: ATHLTHMarketplaceListing, session: AppSessionStore, library: ExerciseLibraryStore) -> Phase {
        if item.ownerID == session.profile.userID { return .own }
        if working.contains(item.id) { return .working }
        return isSaved(item, session: session, library: library) ? .saved : .ready
    }

    private func isSaved(_ item: ATHLTHMarketplaceListing, session: AppSessionStore,
                         library: ExerciseLibraryStore) -> Bool {
        switch item.sourceType {
        case "exercise":
            return library.customExercises.contains { $0.exercise.sharedSourceExerciseID == item.itemID }
        case "community_route":
            return session.libraryRoutes.contains { $0.sharedSourceRouteID == item.itemID }
        case "social_plan":
            return hasPlan(item.itemID, from: item.ownerID, session: session)
        default:
            guard let source = publicationSources[item.itemID] else { return false }
            return item.kind == .plan
                ? hasPlan(source, from: item.ownerID, session: session)
                : hasWorkout(source, from: item.ownerID, session: session)
        }
    }

    private func hasPlan(_ id: UUID, from owner: UUID, session: AppSessionStore) -> Bool {
        session.planTemplates.contains { $0.sharedSourceOwnerID == owner && $0.sharedSourcePlanID == id }
    }

    private func hasWorkout(_ id: UUID, from owner: UUID, session: AppSessionStore) -> Bool {
        session.savedWorkoutTemplates.contains { $0.sharedSourceOwnerID == owner && $0.sharedSourceSessionID == id }
    }

    /// Without this the list only forgets the checkmark; a second download
    /// still finds the copy and never makes another one.
    func loadSources(for items: [ATHLTHMarketplaceListing]) async {
        let ids = items.filter { $0.sourceType == "publication" && publicationSources[$0.itemID] == nil }.map(\.itemID)
        guard !ids.isEmpty else { return }
        let rows: [PublicationSource]? = try? await SupabaseEnvironment.client
            .from("athlth_library_publications").select("id,source_id")
            .in("id", values: ids.map(\.uuidString)).execute().value
        for row in rows ?? [] { publicationSources[row.id] = row.source_id }
    }

    func download(_ item: ATHLTHMarketplaceListing, session: AppSessionStore,
                  library: ExerciseLibraryStore, social: SocialStore) async {
        guard session.signedIn, phase(of: item, session: session, library: library) == .ready else { return }
        let owner = session.profile.userID
        let client = SupabaseEnvironment.client
        func allowed() -> Bool {
            session.signedIn && session.profile.userID == owner && !social.isMarketplaceCreatorBlocked(item.ownerID)
        }
        working.insert(item.id)
        defer { working.remove(item.id) }
        do {
            // The list can be old: what was withdrawn or made private stays out.
            let listed: [ATHLTHMarketplaceListing] = try await client
                .rpc("search_athlth_library_marketplace_v6",
                     params: ATHLTHMarketplaceLookup(p_item: item.itemID, p_source: item.sourceType)).execute().value
            guard allowed() else { return }
            guard let latest = listed.first, latest.id == item.id, latest.ownerID == item.ownerID else {
                throw Problem.unavailable
            }
            var revision: Int?
            switch item.sourceType {
            case "exercise":
                let value: ATHLTHMarketplaceExercise = try await client.from("exercise_marketplace").select()
                    .eq("id", value: item.itemID.uuidString).single().execute().value
                let version = value.reviewVersion ?? latest.reviewVersion
                let _: ApprovedRevision = try await client.from("athlth_marketplace_review_versions").select("revision")
                    .eq("source_type", value: "exercise").eq("item_id", value: item.itemID.uuidString)
                    .eq("revision", value: version).eq("status", value: "approved").single().execute().value
                guard allowed() else { return }
                guard library.importSharedExercise(
                    value.snapshot, ownerID: owner, sourceExerciseID: value.id,
                    sharedByUsername: value.creatorUsername, originalCreatorID: value.creatorID,
                    originalCreatorUsername: value.creatorUsername, originalExerciseID: value.id,
                    marketplaceVersion: version) != nil else { throw Problem.unavailable }
                revision = version
            case "community_route":
                let record: CommunityRouteRecord = try await client.from("community_routes").select()
                    .eq("id", value: item.itemID.uuidString).single().execute().value
                guard allowed() else { return }
                let route = record.trainingRoute
                session.saveSharedRoute(route, sourceOwnerID: route.ownerID, sourceRouteID: route.id)
            case "social_plan":
                let value: ATHLTHMarketplaceSocialPlan = try await client.from("social_training_plans").select("plan")
                    .eq("id", value: item.itemID.uuidString).single().execute().value
                guard allowed() else { return }
                session.saveSharedPlan(value.plan, sourceOwnerID: item.ownerID, sourcePlanID: value.plan.id)
            case "publication":
                let value: ATHLTHMarketplacePayload = try await client.from("athlth_library_publications")
                    .select("payload,revision").eq("id", value: item.itemID.uuidString).single().execute().value
                guard allowed() else { return }
                let data = Data(value.payload.utf8)
                if item.kind == .plan {
                    let plan = try JSONDecoder().decode(TrainingPlan.self, from: data)
                    publicationSources[item.itemID] = plan.id
                    if !hasPlan(plan.id, from: item.ownerID, session: session) {
                        session.saveSharedPlan(plan, sourceOwnerID: item.ownerID, sourcePlanID: plan.id)
                    }
                } else {
                    let workout = try JSONDecoder().decode(PlannedSession.self, from: data)
                    publicationSources[item.itemID] = workout.id
                    if !hasWorkout(workout.id, from: item.ownerID, session: session) {
                        session.saveSharedWorkout(workout, sourceOwnerID: item.ownerID, sourceSessionID: workout.id)
                    }
                }
                AccountLocalStorage.write(value.revision, name: "marketplace-import-revision-" + item.itemID.uuidString,
                                          userID: owner)
                revision = value.revision
            default:
                throw Problem.unavailable
            }
            notice = Notice(text: Self.savedText(item.kind), failed: false)
            // Only the creator's download count. The copy is already saved.
            _ = try? await client.rpc("record_athlth_marketplace_interaction_v2",
                params: ATHLTHMarketplaceInteractionParams(p_source: item.sourceType, p_id: item.itemID,
                    p_rating: nil, p_download: true, p_revision: revision)).execute()
            guard session.profile.userID == owner else { return }
            NotificationCenter.default.post(name: .athlthMarketplaceInteractionDidChange, object: owner,
                                            userInfo: ["listingID": item.id])
        } catch {
            guard allowed() else { return }
            notice = Notice(text: error is Problem
                ? ATHLTHLocalization.choose(english: "This is no longer available", norwegian: "Dette er ikke lenger tilgjengelig")
                : ATHLTHLocalization.choose(english: "Couldn't download. Try again.", norwegian: "Fikk ikke lastet ned. Prøv igjen."),
                failed: true)
        }
    }

    static func savedText(_ kind: ATHLTHMarketplaceKind) -> String {
        switch kind {
        case .plan: ATHLTHLocalization.choose(english: "Added to My Plans", norwegian: "Lagt i Mine planer")
        case .exercise: ATHLTHLocalization.choose(english: "Added to My Exercises", norwegian: "Lagt i Mine øvelser")
        case .route: ATHLTHLocalization.choose(english: "Added to My Routes", norwegian: "Lagt i Mine ruter")
        case .all, .workout, .recovery:
            ATHLTHLocalization.choose(english: "Added to My Workouts", norwegian: "Lagt i Mine økter")
        }
    }
}

/// The button beside a marketplace item, where Favorites has its star.
struct ATHLTHMarketplaceDownloadButton: View {
    let phase: ATHLTHMarketplaceDownloads.Phase
    let title: String
    let action: () -> Void

    private var label: String {
        switch phase {
        case .own: ATHLTHLocalization.choose(english: "Your own", norwegian: "Din egen")
        case .ready: ATHLTHLocalization.choose(english: "Download \(title)", norwegian: "Last ned \(title)")
        case .working: ATHLTHLocalization.choose(english: "Downloading", norwegian: "Laster ned")
        case .saved: ATHLTHLocalization.choose(english: "Already in Mine", norwegian: "Ligger i Mine")
        }
    }

    var body: some View {
        Button(action: action) {
            if phase == .working {
                ProgressView().frame(width: 38, height: 44)
            } else {
                ATHLTHLibraryCircleLabel(
                    symbol: phase == .ready ? "arrow.down.to.line" : "checkmark",
                    color: phase == .ready ? ATHLTHTheme.accent : ATHLTHTheme.vitality)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .allowsHitTesting(phase == .ready)
        .sensoryFeedback(.success, trigger: phase) { old, new in old == .working && new == .saved }
        .accessibilityLabel(label)
        .accessibilityRemoveTraits(phase == .ready ? [] : .isButton)
        .accessibilityIdentifier("athlth-marketplace-download")
    }
}

/// A short confirmation that disappears by itself.
struct ATHLTHMarketplaceNotice: View {
    let notice: ATHLTHMarketplaceDownloads.Notice

    var body: some View {
        Label(notice.text, systemImage: notice.failed ? "exclamationmark.circle" : "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(ATHLTHTheme.accentDeep, in: Capsule())
            .padding(.top, 8)
            .allowsHitTesting(false)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}
