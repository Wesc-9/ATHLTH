import Foundation
import Supabase
import SwiftUI

/// Custom names may repeat across athletes; only shipped ATHLTH/RepDB
/// library titles are reserved. All matching is case/whitespace/diacritic
/// insensitive, including the Norwegian localized name where available.
enum ATHLTHExerciseNamePolicy {
    static func key(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
    }

    @MainActor
    static func collidesWithCatalog(
        _ name: String,
        library: ExerciseLibraryStore
    ) -> Bool {
        let proposed = key(name)
        guard !proposed.isEmpty else { return false }
        return library.allExercises.contains { item in
            guard item.source != .custom else { return false }
            return key(item.canonicalName) == proposed ||
                key(library.localizedExerciseName(item)) == proposed
        }
    }
}

/// A marketplace record is always original-creator-owned. Private copies
/// stay inside the recipient's local exercise library.
struct ATHLTHMarketplaceExercise: Codable, Identifiable, Hashable {
    let id: UUID
    let creatorID: UUID
    let creatorUsername: String
    let exerciseName: String
    let instructions: [String]
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let equipment: [String]
    let createdAt: Date
    var activityCategory: ATHLTHExerciseActivity? = nil
    var reviewVersion: Int? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case creatorID = "creator_id"
        case creatorUsername = "creator_username"
        case exerciseName = "exercise_name"
        case instructions
        case primaryMuscles = "primary_muscles"
        case secondaryMuscles = "secondary_muscles"
        case equipment
        case createdAt = "created_at"
        case activityCategory = "activity_category"
        case reviewVersion = "review_version"
    }

    var snapshot: ExerciseSnapshot {
        ExerciseSnapshot(
            name: exerciseName, instructions: instructions,
            activityCategory: activityCategory,
            primaryMuscles: primaryMuscles, secondaryMuscles: secondaryMuscles,
            equipment: equipment, imageURL: nil
        )
    }

    var authorLabel: String {
        ATHLTHLocalization.choose(
            english: "Created by @\(creatorUsername)",
            norwegian: "Laget av @\(creatorUsername)"
        )
    }
}

private struct ATHLTHMarketplaceExerciseWrite: Encodable {
    let id: UUID
    let creatorID: UUID
    let creatorUsername: String
    let exerciseName: String
    let instructions: [String]
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let equipment: [String]
    let visibility: String
    let activityCategory: String?

    enum CodingKeys: String, CodingKey {
        case id
        case creatorID = "creator_id"
        case creatorUsername = "creator_username"
        case exerciseName = "exercise_name"
        case instructions
        case primaryMuscles = "primary_muscles"
        case secondaryMuscles = "secondary_muscles"
        case equipment, visibility
        case activityCategory = "activity_category"
    }
}

@MainActor
final class ATHLTHExerciseMarketplaceStore: ObservableObject {
    @Published private(set) var listings: [ATHLTHMarketplaceExercise] = []
    @Published private var publicationStatus: [UUID: Bool] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var isWorking = false
    @Published private(set) var hasLoaded = false
    @Published var errorMessage: String?

    private let client = SupabaseEnvironment.client

    func isPublished(_ id: UUID) -> Bool {
        publicationStatus[id] ?? listings.contains(where: { $0.id == id })
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [ATHLTHMarketplaceExercise] = try await client
                .from("exercise_marketplace")
                .select()
                .order("created_at", ascending: false)
                .limit(300)
                .execute()
                .value
            guard !Task.isCancelled else { return }
            listings = fetched
            hasLoaded = true
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            // Do not clear a previously loaded marketplace on network loss.
            errorMessage = error.localizedDescription
        }
    }

    /// Query the exact exercise rather than assuming the newest 300
    /// marketplace rows contain the owner's older publication. A failed
    /// check must never be interpreted as "not public" during revocation.
    func publicationExists(_ id: UUID) async -> Bool? {
        do {
            let entries: [ATHLTHMarketplaceExercise] = try await client
                .from("exercise_marketplace")
                .select()
                .eq("id", value: id.uuidString)
                .limit(1)
                .execute()
                .value
            errorMessage = nil
            publicationStatus[id] = !entries.isEmpty
            return !entries.isEmpty
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Publication is separate from the private "share in plans" permission.
    /// Only the actual original author may publish this exercise record.
    @discardableResult
    func publish(
        _ entry: ExerciseLibraryEntry,
        library: ExerciseLibraryStore,
        ownerID: UUID,
        username: String
    ) async -> Bool {
        guard !isWorking else { return false }
        guard ATHLTHPersonalExerciseSharing.isEligible(
            entry, ownerID: ownerID
        ), entry.exercise.resolvedVisibility.shareable,
           entry.exercise.sharedSourceExerciseID == nil,
           entry.exercise.originalCreatorID == nil ||
                entry.exercise.originalCreatorID == ownerID else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Only the original creator can publish a shared exercise.",
                norwegian: "Bare den opprinnelige skaperen kan publisere en delt øvelse."
            )
            return false
        }
        guard !ATHLTHExerciseNamePolicy.collidesWithCatalog(
            entry.canonicalName, library: library
        ) else {
            errorMessage = ATHLTHLocalization.choose(
                english: "This name already belongs to a library exercise. Choose another name.",
                norwegian: "Navnet finnes allerede i øvelsesbiblioteket. Velg et annet navn."
            )
            return false
        }
        let cleanUsername = username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard !cleanUsername.isEmpty else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Create a username before publishing.",
                norwegian: "Du må ha et brukernavn før du publiserer."
            )
            return false
        }
        // Never upload local pictures, video paths or private metadata.
        let safe = ATHLTHExerciseReferenceResolver.safeImportedSnapshot(
            ExerciseSnapshot(
                name: entry.canonicalName,
                instructions: entry.exercise.instructions,
                primaryMuscles: entry.exercise.primaryMuscles,
                secondaryMuscles: entry.exercise.secondaryMuscles,
                equipment: entry.exercise.equipment,
                imageURL: nil
            ),
            fallbackTitle: entry.canonicalName
        )
        guard let safe else { return false }
        let payload = ATHLTHMarketplaceExerciseWrite(
            id: entry.id,
            creatorID: ownerID,
            creatorUsername: cleanUsername,
            exerciseName: safe.name,
            instructions: safe.instructions,
            primaryMuscles: safe.primaryMuscles,
            secondaryMuscles: safe.secondaryMuscles ?? [],
            equipment: safe.equipment,
            visibility: entry.exercise.resolvedVisibility == .friends ? "friends" : "public",
            activityCategory: entry.exercise.activityCategory?.rawValue
        )
        isWorking = true
        defer { isWorking = false }
        do {
            try await client.from("exercise_marketplace")
                .upsert(payload)
                .execute()
            publicationStatus[entry.id] = true
            await refresh()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func remove(_ id: UUID, ownerID: UUID) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await client.from("exercise_marketplace")
                .delete()
                .eq("id", value: id.uuidString)
                .eq("creator_id", value: ownerID.uuidString)
                .execute()
            publicationStatus[id] = false
            listings.removeAll { $0.id == id }
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

/// Existing exercise-library entry point, now backed by the unified marketplace.
struct ATHLTHExerciseMarketplaceView: View {
    var body: some View {
        ATHLTHUnifiedMarketplaceView(exerciseOnly: true)
    }
}
