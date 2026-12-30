import SwiftUI

struct TrainTogetherFeedItem: Identifiable {
    let post: TrainTogetherPost
    let relation: TrainTogetherRelation
    let roster: TrainTogetherRoster?
    let requestState: TrainTogetherRequestState?
    let isInvited: Bool

    var id: UUID { post.id }

    var hostLine: String {
        if relation != .friend, let friend = roster?.friends.first {
            return ATHLTHLocalization.format(english: "%@ · %@ is in", norwegian: "%@ · %@ er med",
                                             post.creatorDisplayName, friend.name)
        }
        if relation == .everyone, let mutual = roster?.hostMutualCount, mutual > 0 {
            return mutual == 1
                ? ATHLTHLocalization.format(english: "%@ · 1 mutual friend", norwegian: "%@ · 1 felles venn",
                                            post.creatorDisplayName)
                : ATHLTHLocalization.format(english: "%@ · %d mutual friends", norwegian: "%@ · %d felles venner",
                                            post.creatorDisplayName, mutual)
        }
        return "\(post.creatorDisplayName) · \(post.broadArea)"
    }

    var spotsLine: String {
        if post.isLargeGroup {
            return ATHLTHLocalization.format(english: "%d of %d", norwegian: "%d av %d",
                                             post.acceptedGuests, post.maxGuests)
        }
        if post.spotsLeft == 0 {
            return ATHLTHLocalization.choose(english: "Full", norwegian: "Fullt")
        }
        return post.spotsLeft == 1
            ? ATHLTHLocalization.choose(english: "1 spot", norwegian: "1 plass")
            : ATHLTHLocalization.format(english: "%d spots", norwegian: "%d plasser", post.spotsLeft)
    }
}

struct TrainTogetherJoinFeed: View {
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    let items: [TrainTogetherFeedItem]
    let showsMap: Bool
    let onJoin: (TrainTogetherPost) -> Void
    let onRespond: () -> Void
    let onCreate: () -> Void
    let onRetry: () -> Void

    private struct Day: Identifiable {
        let id: Date
        var items: [TrainTogetherFeedItem]
    }

    var body: some View {
        let featured = items.first { $0.post.isLargeGroup }
        VStack(alignment: .leading, spacing: 14) {
            if showsMap {
                TrainTogetherAreaMapView(posts: items.map(\.post).filter { $0.resolvedParticipationMode == .physical })
                    .environmentObject(marketplace)
            } else if items.isEmpty {
                TrainTogetherFeedPlaceholder(
                    isLoading: marketplace.isLoading,
                    failed: marketplace.refreshErrorMessage != nil,
                    hasLoaded: marketplace.hasLoaded,
                    onRetry: onRetry
                )
            } else {
                if let featured {
                    NavigationLink {
                        TrainTogetherPostDetailView(postID: featured.post.id)
                            .environmentObject(marketplace)
                    } label: {
                        TrainTogetherFeaturedCard(item: featured)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(days(excluding: featured?.id)) { day in
                    Text(TrainTogetherDayLabel.title(for: day.id).localizedUppercase)
                        .font(.caption.weight(.bold))
                        .kerning(0.8)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.items) { item in
                        TrainTogetherFeedRow(item: item, onJoin: onJoin, onRespond: onRespond)
                    }
                }
            }

            Button(action: onCreate) {
                Label(ATHLTHLocalization.choose(english: "Set up a workout", norwegian: "Sett opp en økt"),
                      systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(ATHLTHTrainTogetherDesign.accent, in: .rect(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .accessibilityIdentifier("athlth-train-together-create")
        }
    }

    private func days(excluding featuredID: UUID?) -> [Day] {
        var result: [Day] = []
        for item in items where item.id != featuredID {
            let day = Calendar.current.startOfDay(for: item.post.scheduledStart)
            if result.last?.id == day {
                result[result.count - 1].items.append(item)
            } else {
                result.append(Day(id: day, items: [item]))
            }
        }
        return result
    }
}

struct TrainTogetherFeaturedCard: View {
    let item: TrainTogetherFeedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow.localizedUppercase)
                .font(.caption2.weight(.heavy))
                .kerning(1)
                .foregroundStyle(Color.white.opacity(0.85))
            Spacer(minLength: 20)
            TrainTogetherTypeTag(type: item.post.activityType)
            Text(item.post.title)
                .font(.system(.title, design: .serif, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
            HStack(spacing: 10) {
                Text(details)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                Spacer(minLength: 4)
                Text(ATHLTHLocalization.choose(english: "View", norwegian: "Se"))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 38)
                    .background(Color.white, in: Capsule())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
        .background { TrainTogetherPhotoBackdrop(image: "ATHLTHTrackRace") }
        .clipShape(.rect(cornerRadius: 24))
        .contentShape(.rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    private var eyebrow: String {
        let audience: String
        switch item.post.resolvedVisibility {
        case .everyone: audience = ATHLTHLocalization.choose(english: "Open to everyone", norwegian: "Åpen for alle")
        case .friends: audience = ATHLTHLocalization.choose(english: "Friends", norwegian: "For venner")
        case .club: audience = ATHLTHLocalization.choose(english: "Club", norwegian: "For klubben")
        case .extended: audience = ATHLTHLocalization.choose(english: "Friends of friends", norwegian: "Venner av venner")
        }
        return "\(audience) · \(TrainTogetherDayLabel.title(for: item.post.scheduledStart))"
    }

    private var details: String {
        var parts = [
            item.post.scheduledStart.formatted(date: .omitted, time: .shortened),
            item.spotsLine
        ]
        if let count = item.roster?.friendCount, count > 0 {
            parts.append(count == 1
                         ? ATHLTHLocalization.choose(english: "1 friend", norwegian: "1 venn")
                         : ATHLTHLocalization.format(english: "%d friends", norwegian: "%d venner", count))
        }
        return parts.joined(separator: " · ")
    }
}

struct TrainTogetherFeedRow: View {
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore

    let item: TrainTogetherFeedItem
    let onJoin: (TrainTogetherPost) -> Void
    let onRespond: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            NavigationLink {
                TrainTogetherPostDetailView(postID: item.post.id)
                    .environmentObject(marketplace)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.post.scheduledStart.formatted(date: .omitted, time: .shortened))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                        if let minutes = item.post.durationMinutes {
                            Text("\(minutes) min")
                                .font(.caption2)
                                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        }
                    }
                    .frame(minWidth: 46, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.post.title)
                            .font(.system(.body, design: .serif, weight: .semibold))
                            .lineLimit(2)
                        Text(item.hostLine)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                            .lineLimit(2)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) { tags }
                            VStack(alignment: .leading, spacing: 5) { tags }
                        }
                        .padding(.top, 2)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 6) {
                Text(item.spotsLine)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                action
            }
        }
        .padding(14)
        .athlthTrainTogetherCard(radius: 18, subtle: true)
    }

    @ViewBuilder
    private var tags: some View {
        TrainTogetherTypeTag(type: item.post.activityType)
        TrainTogetherRelationTag(relation: item.relation)
    }

    @ViewBuilder
    private var action: some View {
        if item.requestState == .accepted {
            TrainTogetherStateBadge(title: ATHLTHLocalization.choose(english: "In ✓", norwegian: "Med ✓"))
        } else if item.requestState == .pending {
            TrainTogetherStateBadge(title: ATHLTHLocalization.choose(english: "Sent ✓", norwegian: "Sendt ✓"))
        } else if item.isInvited {
            TrainTogetherPillButton(title: ATHLTHLocalization.choose(english: "Reply", norwegian: "Svar"),
                                    action: onRespond)
        } else if item.post.spotsLeft > 0 {
            TrainTogetherPillButton(
                title: item.post.resolvedJoinPolicy == .open
                    ? ATHLTHLocalization.choose(english: "Join", norwegian: "Bli med")
                    : ATHLTHLocalization.choose(english: "Ask", norwegian: "Spør")
            ) {
                onJoin(item.post)
            }
            .disabled(marketplace.isWorking)
        }
    }
}

struct TrainTogetherPillButton: View {
    let title: String
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(prominent ? Color.white : ATHLTHTrainTogetherDesign.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .background(prominent ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.surface,
                            in: Capsule())
                .overlay {
                    Capsule().strokeBorder(ATHLTHTrainTogetherDesign.accent.opacity(prominent ? 0 : 0.5), lineWidth: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct TrainTogetherStateBadge: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(ATHLTHTrainTogetherDesign.accentSoft, in: Capsule())
    }
}

struct TrainTogetherFeedPlaceholder: View {
    let isLoading: Bool
    let failed: Bool
    let hasLoaded: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if isLoading {
                ProgressView(ATHLTHLocalization.choose(english: "Finding workouts…", norwegian: "Finner økter…"))
            } else if failed || !hasLoaded {
                Image(systemName: failed ? "wifi.exclamationmark" : "arrow.clockwise")
                    .font(.title2)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .accessibilityHidden(true)
                Text(failed
                     ? ATHLTHLocalization.choose(english: "Could not update workouts",
                                                 norwegian: "Kunne ikke oppdatere øktene")
                     : ATHLTHLocalization.choose(english: "Workouts have not loaded yet",
                                                 norwegian: "Øktene er ikke lastet inn ennå"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                TrainTogetherPillButton(
                    title: ATHLTHLocalization.choose(english: "Try again", norwegian: "Prøv igjen"),
                    action: onRetry
                )
            } else {
                Image(systemName: "person.2")
                    .font(.title2)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .accessibilityHidden(true)
                Text(ATHLTHLocalization.choose(english: "No workouts here yet",
                                               norwegian: "Ingen økter her ennå"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                Text(ATHLTHLocalization.choose(english: "Set up the first one, or choose another filter.",
                                               norwegian: "Sett opp den første, eller velg et annet filter."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .athlthTrainTogetherCard(radius: 22, subtle: true)
    }
}
