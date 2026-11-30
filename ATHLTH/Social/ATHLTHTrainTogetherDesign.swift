import SwiftUI

/// One visual language for Train Together discovery, scheduling, invitations,
/// lobby, live progress, meetup and chat. Presentation-only; no state changes.
enum ATHLTHTrainTogetherDesign {
    static let canvas = ATHLTHPlanDesign.canvas
    static let surface = ATHLTHPlanDesign.surface
    static let stone = ATHLTHTheme.cardWarm
    static let ink = ATHLTHPlanDesign.ink
    static let secondary = ATHLTHPlanDesign.secondaryInk
    static let accent = ATHLTHPlanDesign.accentInk
    static let accentSoft = ATHLTHPlanDesign.selectedSurface
    static let outline = ATHLTHPlanDesign.outline
    static let radius: CGFloat = ATHLTHPlanDesign.cardRadius
    static let touchTarget: CGFloat = ATHLTHPlanDesign.minTapHeight
}

private struct ATHLTHTrainTogetherCardChrome: ViewModifier {
    let radius: CGFloat
    let subtle: Bool

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            ATHLTHTrainTogetherDesign.surface,
                            subtle ? ATHLTHTrainTogetherDesign.surface
                                : ATHLTHTrainTogetherDesign.stone.opacity(0.40)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(ATHLTHTrainTogetherDesign.outline, lineWidth: 0.8)
            }
            .shadow(color: ATHLTHTrainTogetherDesign.accent.opacity(subtle ? 0.025 : 0.055),
                    radius: subtle ? 8 : 14, y: subtle ? 3 : 6)
    }
}

extension View {
    func athlthTrainTogetherCard(
        radius: CGFloat = ATHLTHTrainTogetherDesign.radius,
        subtle: Bool = false
    ) -> some View {
        modifier(ATHLTHTrainTogetherCardChrome(radius: radius, subtle: subtle))
    }
}

struct ATHLTHTrainTogetherSurface<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthTrainTogetherCard()
    }
}

/// A Train Together-only source card; the existing planning workflows are
/// passed straight through as actions. Does not duplicate session models.
struct ATHLTHTrainTogetherWorkoutSourceCard: View {
    let context: String
    let onCreateNew: () -> Void
    let onUsePlanned: () -> Void

    var body: some View {
        ATHLTHTrainTogetherSurface {
            Text(context)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)

            sourceChoice(
                title: ATHLTHLocalization.choose(
                    english: "Build a new workout", norwegian: "Bygg en ny økt"
                ),
                subtitle: ATHLTHLocalization.choose(
                    english: "Plan exercises, intervals and rest.",
                    norwegian: "Sett opp øvelser, intervaller og pauser."
                ),
                icon: "plus.square.on.square",
                action: onCreateNew
            )

            sourceChoice(
                title: ATHLTHLocalization.choose(
                    english: "Use a planned workout", norwegian: "Bruk en planlagt økt"
                ),
                subtitle: ATHLTHLocalization.choose(
                    english: "Choose an existing complete session.",
                    norwegian: "Velg en eksisterende komplett treningsøkt."
                ),
                icon: "calendar.badge.checkmark",
                action: onUsePlanned
            )
        }
    }

    private func sourceChoice(
        title: String,
        subtitle: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .frame(width: 47, height: 47)
                    .background(
                        ATHLTHTrainTogetherDesign.accentSoft,
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .athlthTrainTogetherCard(radius: 17, subtle: true)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ". " + subtitle)
    }
}

struct ATHLTHTrainTogetherSectionTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 23, weight: .semibold, design: .serif))
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


// Shared lobby presentation. Callers supply authoritative state; these views
// never approve rules, accept invitations or start a workout.
struct ATHLTHLobbyScheduleCard: View {
    let date: Date?
    let unscheduledText: String
    let place: String
    var placeDetail: String? = nil
    var placeIcon = "mappin.and.ellipse"
    var pendingDate: Date? = nil

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                symbol("calendar")
                VStack(alignment: .leading, spacing: 4) {
                    eyebrow("WHEN", "NÅR")
                    if let date {
                        Text(date.formatted(date: .abbreviated, time: .omitted)).font(.headline)
                        Text(date.formatted(date: .omitted, time: .shortened))
                            .font(.title2.weight(.semibold).monospacedDigit())
                    } else {
                        Text(unscheduledText).font(.headline)
                    }
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(alignment: .top, spacing: 12) {
                symbol(placeIcon)
                VStack(alignment: .leading, spacing: 4) {
                    eyebrow("WHERE", "HVOR")
                    Text(place).font(.headline)
                    if let placeDetail, !placeDetail.isEmpty {
                        Text(placeDetail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            if let pendingDate {
                Divider()
                Label(ATHLTHLocalization.choose(english: "New time proposed", norwegian: "Nytt tidspunkt foreslått") + " · " + pendingDate.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 21, weight: .medium))
            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            .frame(width: 44, height: 44)
            .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 13))
    }

    private func eyebrow(_ en: String, _ no: String) -> some View {
        Text(ATHLTHLocalization.choose(english: en, norwegian: no))
            .font(.caption2.weight(.semibold)).tracking(1.1).foregroundStyle(.secondary)
    }
}

struct ATHLTHLobbyParticipantTile: View {
    let name: String
    let profile: SocialProfileCard?
    let role: String
    let status: String
    let confirmed: Bool
    var presence: String? = nil

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let profile {
                    SocialAvatar(profile: profile, size: 60)
                } else {
                    Text(String(name.prefix(2)).uppercased())
                        .font(.title2.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .frame(width: 60, height: 60)
                        .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if confirmed {
                    Image(systemName: "checkmark.circle.fill").font(.title3)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent).background(.white, in: Circle())
                }
            }
            Text(name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
            Text(role).font(.caption2).foregroundStyle(.secondary)
            Text(status).font(.caption.weight(.semibold))
                .foregroundStyle(confirmed ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.secondary)
                .multilineTextAlignment(.center)
            if let presence {
                Text(presence).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}


/// Shared presentation state; the feature-specific backend remains authoritative.
enum ATHLTHLobbyPhase: Equatable {
    case waitingAcceptance, waitingApproval, waitingReady, ready, waitingExecution, training, completed, cancelled

    static func resolve(total: Int, accepted: Int, approved: Int, ready: Int,
                        started: Bool, training: Bool, completed: Bool, cancelled: Bool) -> Self {
        if cancelled { return .cancelled }
        if completed { return .completed }
        if training { return .training }
        if started { return .waitingExecution }
        if total < 2 || accepted < total { return .waitingAcceptance }
        if approved < total { return .waitingApproval }
        if ready < total { return .waitingReady }
        return .ready
    }

    var title: String {
        switch self {
        case .waitingAcceptance: return tr("Waiting for acceptance", "Venter på aksept")
        case .waitingApproval: return tr("Waiting for approval", "Venter på godkjenning")
        case .waitingReady: return tr("Waiting for Ready", "Venter på Klar")
        case .ready: return tr("Ready to start", "Klar til oppstart")
        case .waitingExecution: return tr("Waiting for workout", "Venter på utførelse")
        case .training: return tr("Workout in progress", "Pågående trening")
        case .completed: return tr("Completed", "Fullført")
        case .cancelled: return tr("Cancelled", "Avlyst")
        }
    }
    var symbol: String {
        switch self {
        case .waitingAcceptance: return "envelope"
        case .waitingApproval: return "checkmark.shield"
        case .waitingReady: return "clock"
        case .ready: return "flag.checkered"
        case .waitingExecution: return "hourglass"
        case .training: return "figure.run"
        case .completed: return "checkmark.circle.fill"
        case .cancelled: return "xmark.circle"
        }
    }
    func count(total: Int, accepted: Int, approved: Int, ready: Int) -> (Int, String)? {
        switch self {
        case .waitingAcceptance: return (accepted, tr("accepted", "bekreftet"))
        case .waitingApproval: return (approved, tr("approved", "godkjent"))
        case .waitingReady, .ready: return (ready, tr("ready", "klare"))
        default: return nil
        }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

struct ATHLTHLobbyStatusCard: View {
    let phase: ATHLTHLobbyPhase
    let total: Int
    let accepted: Int
    let approved: Int
    let ready: Int
    var detail: String? = nil

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 12) {
            HStack {
                Text(phase.title).font(.headline)
                Spacer()
                Image(systemName: phase.symbol).font(.title2)
                    .foregroundStyle(phase == .cancelled ? Color.red : ATHLTHTrainTogetherDesign.accent)
            }
            if let count = phase.count(total: total, accepted: accepted, approved: approved, ready: ready), total > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(min(max(0, count.0), total))/\(total)")
                        .font(.system(size: 35, weight: .medium, design: .rounded)).monospacedDigit()
                    Text(count.1).font(.subheadline).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(min(max(0, count.0), total)), total: Double(total))
                    .tint(ATHLTHTrainTogetherDesign.accent)
                    .accessibilityLabel(phase.title)
            }
            if let detail, !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .accessibilityIdentifier("athlth-universal-lobby-status")
    }
}
