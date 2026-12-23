import SwiftUI

/// "Continue" shortcut at the top of the drawer. It only opens a workout or
/// draft that already exists; it never starts, stops or changes a recording.
/// Live stores publish often, so this small row observes them by itself and
/// keeps the rest of the drawer still.
struct ATHLTHSideMenuResumeRow: View {
    enum Target: Equatable {
        case strength, mirrored, phone, status, draft
    }

    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    let accountID: UUID?
    let onReturnToStrength: () -> Void
    let onOpenWorkoutStatus: () -> Void
    let onContinueDraft: () -> Void
    let onDismiss: () -> Void

    @State private var hasDraft = false

    private var target: Target? {
        guard let accountID else { return nil }
        if ATHLTHUniversalWorkoutAdmission.isOccupied(
            phone: phoneWorkout, strength: strengthWorkout,
            remoteWatchActive: watchConnection.hasActiveWatchWorkout
        ) {
            if strengthWorkout.activeWorkout != nil {
                // Recovered recordings are resolved on the Train screen.
                return strengthWorkout.recordingAccountID == accountID &&
                    !strengthWorkout.hasRecoveredActiveWorkout ? .strength : .status
            }
            if workoutMirroring.canOpenLiveWorkout(owner: accountID) { return .mirrored }
            if phoneWorkout.active != nil, phoneWorkout.recordingAccountID == accountID,
               !phoneWorkout.hasRecoveredActiveWorkout { return .phone }
            return .status
        }
        return hasDraft ? .draft : nil
    }

    var body: some View {
        Group {
            if let target {
                Button { open(target) } label: { label(for: target) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-side-menu-resume")
            }
        }
        .task(id: accountID) {
            hasDraft = accountID.map { ATHLTHStandaloneWorkoutDraftStore.hasDraft(for: $0) } ?? false
        }
    }

    private func label(for target: Target) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon(for: target))
                .font(.body)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title(for: target))
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .opacity(0.55)
                .accessibilityHidden(true)
        }
        .foregroundStyle(ATHLTHSidebarPalette.ink)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(ATHLTHSidebarPalette.gold.opacity(0.35), lineWidth: 1)
        }
        .contentShape(Rectangle())
    }

    private func icon(for target: Target) -> String {
        switch target {
        case .strength: return "dumbbell.fill"
        case .mirrored: return "applewatch"
        case .phone: return "play.circle.fill"
        case .status: return "stopwatch"
        case .draft: return "clock.arrow.circlepath"
        }
    }

    private func title(for target: Target) -> String {
        switch target {
        case .strength, .mirrored, .phone:
            return ATHLTHLocalization.choose(english: "Continue workout", norwegian: "Fortsett økt")
        case .status:
            return ATHLTHLocalization.choose(english: "View workout status", norwegian: "Se øktstatus")
        case .draft:
            return ATHLTHLocalization.choose(english: "Continue draft", norwegian: "Fortsett utkast")
        }
    }

    private func open(_ target: Target) {
        onDismiss()
        switch target {
        case .strength: onReturnToStrength()
        case .mirrored: workoutMirroring.presentWorkout()
        case .phone: phoneWorkout.presentWorkout()
        case .status: onOpenWorkoutStatus()
        case .draft: onContinueDraft()
        }
    }
}
