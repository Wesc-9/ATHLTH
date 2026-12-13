import SwiftUI

/// A presentation-only agenda. The source records and their existing detail
/// screens stay authoritative; no migration or workout history rewrite needed.
struct ATHLTHCommunityAgendaEntry: Identifiable {
    enum Destination {
        case event(UUID)
        case clubEvent(group: CommunityGroupRecord, event: CommunityGroupEventRecord)
        case clubChallenge(group: CommunityGroupRecord, challenge: CommunityGroupChallengeRecord)
        case challenge(UUID)
        case trainTogether(UUID)
    }

    let id: String
    let title: String
    let context: String
    let scheduledAt: Date
    let icon: String
    let isOngoing: Bool
    let destination: Destination

    @ViewBuilder
    var destinationView: some View {
        switch destination {
        case .event(let eventID):
            CommunityEventDetailView(eventID: eventID)
        case .clubEvent(let group, let event):
            CommunityGroupEventDetailView(group: group, event: event)
        case .clubChallenge(let group, let challenge):
            CommunityGroupChallengeDetailView(group: group, challenge: challenge)
        case .challenge(let challengeID):
            ChallengeDetailView(challengeID: challengeID)
        case .trainTogether(let postID):
            TrainTogetherPostDetailView(postID: postID)
        }
    }
}

enum ATHLTHCommunityAgendaPolicy {
    static func includesClubEvent(
        startsAt: Date,
        status: String,
        creatorID: UUID,
        userID: UUID,
        rsvp: String?,
        now: Date
    ) -> Bool {
        guard (startsAt >= now || status == "live"),
              status != "cancelled", status != "draft",
              status != "completed" else { return false }
        return creatorID == userID ||
            rsvp == "going" || rsvp == "maybe" || rsvp == "waitlist"
    }

    /// Membership context and participant state determine visibility;
    /// a Club challenge is never implicitly joined to an athlete who has
    /// not opted in when joinRequired is enabled.
    static func includesClubChallenge(
        startsAt: Date,
        endsAt: Date,
        status: String,
        creatorID: UUID,
        userID: UUID,
        joinRequired: Bool,
        participationStatus: String?,
        now: Date
    ) -> Bool {
        guard endsAt >= now,
              status != "cancelled",
              status != "completed",
              status != "draft" else { return false }
        guard joinRequired else { return true }
        return creatorID == userID || participationStatus == "joined"
    }

    static func includesTrainTogetherPost(
        _ post: TrainTogetherPost,
        requests: [TrainTogetherRequest],
        userID: UUID,
        now: Date
    ) -> Bool {
        guard post.scheduledStart >= now,
              post.status != .cancelled,
              post.status != .completed else { return false }
        if post.creatorID == userID { return true }
        return requests.contains {
            $0.postID == post.id &&
            $0.requesterID == userID &&
            $0.state == .accepted
        }
    }

    static func entries(
        events: [CommunityEventItem],
        clubEvents: [CommunityGroupEventRecord],
        clubRSVPs: [CommunityGroupEventRSVPRecord],
        clubs: [CommunityGroupRecord],
        clubChallenges: [CommunityGroupChallengeRecord] = [],
        clubChallengeParticipations: [CommunityGroupChallengeParticipantRecord] = [],
        challenges: [ATHLTHChallenge],
        trainTogetherPosts: [TrainTogetherPost] = [],
        trainTogetherRequests: [TrainTogetherRequest] = [],
        userID: UUID,
        now: Date = Date()
    ) -> [ATHLTHCommunityAgendaEntry] {
        var result: [ATHLTHCommunityAgendaEntry] = []
        result.reserveCapacity(
            events.count + clubEvents.count + challenges.count +
            trainTogetherPosts.count + clubChallenges.count
        )

        for item in events {
            let event = item.event
            guard event.status != "cancelled",
                  event.status != "completed",
                  event.startsAt >= now || event.status == "live" else {
                continue
            }
            result.append(ATHLTHCommunityAgendaEntry(
                id: "event:" + item.id.uuidString,
                title: item.event.title,
                context: ATHLTHLocalization.choose(
                    english: "Event", norwegian: "Arrangement"
                ),
                scheduledAt: max(item.event.startsAt, now),
                icon: "calendar",
                isOngoing: item.event.status == "live",
                destination: .event(item.id)
            ))
        }

        let clubsByID = Dictionary(uniqueKeysWithValues: clubs.map { ($0.id, $0) })
        // Malformed or duplicate server rows should never crash Community.
        var rsvpByEvent: [UUID: String] = [:]
        for rsvp in clubRSVPs where rsvp.userID == userID {
            rsvpByEvent[rsvp.eventID] = rsvp.status
        }
        for event in clubEvents {
            guard let club = clubsByID[event.groupID],
                  includesClubEvent(
                    startsAt: event.startsAt,
                    status: event.status,
                    creatorID: event.creatorID,
                    userID: userID,
                    rsvp: rsvpByEvent[event.id],
                    now: now
                  ) else { continue }

            result.append(ATHLTHCommunityAgendaEntry(
                id: "club-event:" + event.id.uuidString,
                title: event.title,
                context: club.name,
                scheduledAt: max(event.startsAt, now),
                icon: "person.3.fill",
                isOngoing: event.status == "live",
                destination: .clubEvent(group: club, event: event)
            ))
        }

        // Club challenges reuse the same agenda presentation and preserve
        // their own participant and scoring engine.
        var participationByChallenge: [UUID: String] = [:]
        for participant in clubChallengeParticipations where participant.userID == userID {
            participationByChallenge[participant.challengeID] = participant.status
        }
        for challenge in clubChallenges {
            guard let club = clubsByID[challenge.groupID],
                  includesClubChallenge(
                    startsAt: challenge.startsAt,
                    endsAt: challenge.endsAt,
                    status: challenge.status,
                    creatorID: challenge.creatorID,
                    userID: userID,
                    joinRequired: challenge.joinRequired,
                    participationStatus: participationByChallenge[challenge.id],
                    now: now
                  ) else { continue }
            result.append(ATHLTHCommunityAgendaEntry(
                id: "club-challenge:" + challenge.id.uuidString,
                title: challenge.title,
                context: club.name,
                scheduledAt: max(challenge.startsAt, now),
                icon: "trophy",
                isOngoing: challenge.startsAt <= now,
                destination: .clubChallenge(group: club, challenge: challenge)
            ))
        }

        for challenge in challenges {
            guard challenge.status == .active ||
                    challenge.status == .upcoming else { continue }
            if let endsAt = challenge.rules.endsAt, endsAt < now {
                continue
            }
            result.append(ATHLTHCommunityAgendaEntry(
                id: "challenge:" + challenge.id.uuidString,
                title: challenge.title,
                context: ATHLTHLocalization.choose(
                    english: "Joined challenge",
                    norwegian: "Påmeldt utfordring"
                ),
                scheduledAt: max(challenge.rules.startsAt, now),
                icon: "trophy",
                isOngoing: challenge.status == .active,
                destination: .challenge(challenge.id)
            ))
        }

        // Only hosted or accepted sessions appear here. Public listings and
        // pending invitations stay in discovery/inbox instead of the agenda.
        for post in trainTogetherPosts {
            guard includesTrainTogetherPost(
                post,
                requests: trainTogetherRequests,
                userID: userID,
                now: now
            ) else { continue }

            result.append(ATHLTHCommunityAgendaEntry(
                id: "train-together:" + post.id.uuidString,
                title: post.title,
                context: ATHLTHLocalization.choose(
                    english: "Train together", norwegian: "Tren sammen"
                ),
                scheduledAt: post.scheduledStart,
                icon: post.resolvedParticipationMode == .physical
                    ? "figure.run" : "person.2.wave.2",
                isOngoing: false,
                destination: .trainTogether(post.id)
            ))
        }

        // Different domains may share an underlying ID: preserve source identity.
        return result.sorted {
            if $0.scheduledAt != $1.scheduledAt {
                return $0.scheduledAt < $1.scheduledAt
            }
            return $0.id < $1.id
        }
    }
}
