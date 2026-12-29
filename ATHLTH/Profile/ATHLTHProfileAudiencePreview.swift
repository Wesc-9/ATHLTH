import SwiftUI

extension SocialPrivacySettings {
    /// The same choices with the profile open to the chosen audience, so a
    /// preview shows what they would see. Only used for drawing, never saved.
    func opened(for audience: ATHLTHProfileAudience) -> SocialPrivacySettings {
        guard !audience.allows(profileVisibility) else { return self }
        var opened = self
        opened.profileVisibility = audience == .publicViewer ? "public" : "friends"
        return opened
    }
}

extension SocialFriendProfile {
    /// The owner's own profile, reduced to what the account service gives the
    /// chosen audience. Follows the same rules as the server and never adds.
    func previewed(as audience: ATHLTHProfileAudience, privacy: SocialPrivacySettings) -> SocialFriendProfile {
        let isFriend = audience == .friend
        let canView = ATHLTHVisitedProfilePolicy.canViewDetails(
            visibility: privacy.profileVisibility, isOwner: false, isMutual: isFriend, isBlocked: false)
        let shownCard = SocialProfileCard(
            userID: card.userID, username: card.username, displayName: card.displayName,
            bio: canView ? card.bio : nil, avatarURL: card.avatarURL,
            headerArtworkName: card.headerArtworkName, headerImageURL: card.headerImageURL,
            headerDimStrength: card.headerDimStrength, profileVisibility: privacy.profileVisibility,
            createdAt: card.createdAt, updatedAt: card.updatedAt)
        guard canView else {
            return SocialFriendProfile(card: shownCard, canViewDetails: false, trainingFocus: nil, presence: nil,
                performance: nil, trophies: [], gear: [], workoutMedia: [], recentActivities: [])
        }

        func permits(_ visibility: String, _ enabled: Bool) -> Bool {
            audience.permits(visibility, enabled: enabled, settings: privacy)
        }
        let trophiesShown = permits(privacy.trophyCabinetVisibility, privacy.shareTrophyCabinet)
        let activityShown = permits(privacy.recentActivityVisibility, privacy.shareRecentActivity)
        let focusShown = permits(privacy.trainingFocusVisibility, true)
        let gearShown = permits(privacy.gearVisibility, privacy.shareGear)

        var shown = performance
        shown?.restrictToConsent(privacy)
        if !permits(privacy.performanceStatsVisibility, privacy.shareWorkoutTotals) {
            // The server sends nothing here, not a zero.
            shown?.totalWorkoutCount = nil
            shown?.totalTrainingSeconds = nil
            shown?.totalRunningDistanceMeters = nil
        }

        var projection = sharedProfile
        projection?.allowed.removeAll { section in
            if section == ATHLTHProfileSharedSection.gear.rawValue { return !isFriend || !gearShown }
            if section == ATHLTHProfileSharedSection.photos.rawValue { return !isFriend || !activityShown }
            return !isFriend && section != ATHLTHProfileSharedSection.mostTrained.rawValue
        }
        if let current = projection {
            let kept = current.selection.filter { token in
                ATHLTHShowcaseItem.decode(token).contains { item in
                    switch ATHLTHShowcaseSharing.required(for: item) {
                    case .trophies: return trophiesShown
                    case .running: return permits(privacy.runningPRsVisibility, privacy.shareRunningPRs)
                    case .strength: return permits(privacy.strengthPRsVisibility, privacy.shareStrengthPRs)
                    case .performance: return permits(privacy.performanceStatsVisibility, privacy.sharePerformanceStats)
                    }
                }
            }
            projection?.selection = kept.isEmpty && (!current.selection.isEmpty || !trophiesShown) ? ["showcase:empty"] : kept
        }

        return SocialFriendProfile(
            card: shownCard, canViewDetails: true, trainingFocus: focusShown ? trainingFocus : nil, presence: nil, performance: shown,
            trophies: trophiesShown ? trophies : [], gear: gearShown ? gear : [],
            workoutMedia: activityShown ? workoutMedia : [],
            recentActivities: activityShown ? recentActivities.filter { audience.allows($0.activity.visibility) } : [],
            trainingFocuses: focusShown ? trainingFocuses : [],
            publicClubs: publicClubs, sharedProfile: projection)
    }
}

/// The real visited profile page, shown to its owner as friends or others see it.
struct ATHLTHProfileAudiencePreview: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var audience: ATHLTHProfileAudience

    init(audience: ATHLTHProfileAudience) {
        _audience = State(initialValue: audience == .owner ? .friend : audience)
    }

    var body: some View {
        NavigationStack {
            FriendProfileView(userID: session.profile.userID, preview: audience)
                .id(audience)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                            .tint(.white)
                    }
                }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Label(audience == .friend
                    ? ATHLTHLocalization.choose(english: "This is how friends see your profile", norwegian: "Slik ser venner profilen din")
                    : ATHLTHLocalization.choose(english: "This is how others see your profile", norwegian: "Slik ser andre profilen din"),
                      systemImage: "eye.fill")
                    .font(.footnote.weight(.medium))
                Picker(ATHLTHLocalization.choose(english: "View as", norwegian: "Se som"), selection: $audience) {
                    Text(ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")).tag(ATHLTHProfileAudience.friend)
                    Text(ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")).tag(ATHLTHProfileAudience.publicViewer)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
    }
}
