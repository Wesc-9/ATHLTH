import SwiftUI

struct CommunityGroupChallengeEditView: View {
    @Environment(\.dismiss) private var dismiss

    @StateObject private var advanced =
        CommunityGroupAdvancedStore()

    let group: CommunityGroupRecord
    let challenge: CommunityGroupChallengeRecord
    let existingHostIDs: Set<UUID>
    let onSaved: () -> Void

    @State private var title: String
    @State private var summary: String
    @State private var metric:
        CommunityGroupChallengeMetric
    @State private var target: String
    @State private var startsAt: Date
    @State private var endsAt: Date
    @State private var activityDraft:
        CommunityGroupActivityDraft
    @State private var options:
        CommunityGroupChallengeAdvancedOptions
    @State private var cohostIDs: Set<UUID>
    @State private var saving = false
    @State private var saveError: String?

    init(
        group: CommunityGroupRecord,
        challenge: CommunityGroupChallengeRecord,
        existingHostIDs: Set<UUID>,
        onSaved: @escaping () -> Void
    ) {
        self.group = group
        self.challenge = challenge
        self.existingHostIDs = existingHostIDs
        self.onSaved = onSaved

        _title = State(initialValue: challenge.title)
        _summary = State(initialValue: challenge.summary)
        _metric = State(initialValue: challenge.metric)
        _target = State(
            initialValue: String(
                format: "%.2f",
                challenge.targetValue
            )
        )
        _startsAt = State(
            initialValue: challenge.startsAt
        )
        _endsAt = State(
            initialValue: challenge.endsAt
        )
        _activityDraft = State(
            initialValue:
                CommunityGroupActivityDraft.existing(
                    challenge
                        .activityConfiguration
                )
        )

        var initialOptions =
            CommunityGroupChallengeAdvancedOptions()
        initialOptions.organizerKind =
            challenge.organizerKind
        initialOptions.status =
            CommunityGroupContentStatus(
                rawValue: challenge.status
            ) ?? .upcoming
        initialOptions.scoringMode =
            challenge.scoringMode
        initialOptions.attemptLimit =
            challenge.attemptLimit
        initialOptions.routeVerificationEnabled =
            challenge.routeVerificationEnabled
        initialOptions.routeToleranceMeters =
            challenge.routeToleranceMeters
        initialOptions.joinRequired =
            challenge.joinRequired

        _options = State(
            initialValue: initialOptions
        )
        _cohostIDs = State(
            initialValue: existingHostIDs
        )
    }

    private var rulesLocked: Bool {
        !ATHLTHCommunityChallengeEditingPolicy.canEdit(
            status: challenge.resolvedStatus,
            startsAt: challenge.startsAt
        )
    }

    private var targetValue: Double? {
        Double(
            target
                .replacingOccurrences(
                    of: ",",
                    with: "."
                )
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Challenge") {
                    TextField(
                        ATHLTHLocalization.choose(english: "Title", norwegian: "Tittel"),
                        text: $title
                    )

                    TextField(
                        "Description",
                        text: $summary,
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                }

                Group {
                    CommunityGroupActivityEditor(
                        draft: $activityDraft
                    )

                    Section("Goal") {
                        Picker(
                            "Metric",
                            selection: $metric
                        ) {
                            ForEach(
                                CommunityGroupChallengeMetric
                                    .allCases
                            ) {
                                Label(
                                    $0.title,
                                    systemImage:
                                        $0.icon
                                )
                                .tag($0)
                            }
                        }

                        HStack {
                            TextField(
                                "Target",
                                text: $target
                            )
                            .keyboardType(
                                .decimalPad
                            )

                            Text(metric.unit)
                                .foregroundStyle(
                                    .secondary
                                )
                        }

                        Picker(
                            "Scoring",
                            selection:
                                $options.scoringMode
                        ) {
                            ForEach(
                                CommunityGroupScoringMode
                                    .allCases
                            ) {
                                Text($0.title)
                                    .tag($0)
                            }
                        }
                    }

                    Section("Window") {
                        DatePicker(
                            ATHLTHLocalization.choose(english: "Starts", norwegian: "Starter"),
                            selection: $startsAt,
                            displayedComponents: [
                                .date,
                                .hourAndMinute
                            ]
                        )

                        DatePicker(
                            ATHLTHLocalization.choose(english: "Ends", norwegian: "Slutter"),
                            selection: $endsAt,
                            in: startsAt...,
                            displayedComponents: [
                                .date,
                                .hourAndMinute
                            ]
                        )
                    }
                }
                .disabled(rulesLocked)

                CommunityGroupChallengeAdvancedEditor(
                    group: group,
                    rulesLocked: rulesLocked,
                    options: $options,
                    cohostIDs: $cohostIDs,
                    routeSelected:
                        activityDraft.mode ==
                            .route &&
                        (
                            activityDraft
                                .selectedRoute != nil ||
                            activityDraft
                                .selectedRouteSnapshot != nil
                        )
                )

                if rulesLocked {
                    Section {
                        Label(
                            "Activity, target, time window, attempts and verification are locked because this challenge has started. Name, description, organizer, co-hosts and status can still be managed.",
                            systemImage: "lock.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Edit Challenge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button(
                        saving
                            ? "Saving…"
                            : "Save"
                    ) {
                        save()
                    }
                    .disabled(!canSave)
                }
            }
            .alert(
                "Could Not Save Challenge",
                isPresented: Binding(
                    get: {
                        saveError != nil ||
                        advanced.errorMessage != nil
                    },
                    set: {
                        if !$0 {
                            saveError = nil
                            advanced.errorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(
                    saveError ??
                    advanced.errorMessage ??
                    ""
                )
            }
        }
    }

    private var canSave: Bool {
        !title
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .isEmpty &&
        (targetValue ?? 0) > 0 &&
        endsAt > startsAt &&
        activityDraft.validationMessage == nil &&
        !saving
    }

    private func save() {
        guard !rulesLocked else {
            saveError = ATHLTHLocalization.choose(
                english: "The challenge has started. Its rules can no longer be edited.",
                norwegian: "Utfordringen har startet. Reglene kan ikke endres lenger."
            )
            return
        }

        guard let targetValue,
              targetValue > 0
        else {
            saveError =
                ATHLTHLocalization.choose(english: "Choose a valid target.", norwegian: "Velg et gyldig mål.")
            return
        }

        if !rulesLocked,
           let validation =
            activityDraft.validationMessage {
            saveError = validation
            return
        }

        Task {
            saving = true

            let updated =
                await advanced.updateChallenge(
                    challengeID:
                        challenge.id,
                    title: title,
                    summary: summary,
                    metric: metric,
                    targetValue:
                        targetValue,
                    startsAt: startsAt,
                    endsAt: endsAt,
                    activityConfiguration:
                        activityDraft
                            .configuration,
                    options: options
                )

            if updated {
                let hostsSaved =
                    await advanced.setHosts(
                        groupID: group.id,
                        contentType:
                            "challenge",
                        contentID:
                            challenge.id,
                        userIDs:
                            Array(cohostIDs)
                    )

                if hostsSaved {
                    saving = false
                    onSaved()
                    dismiss()
                    return
                }
            }

            saving = false
        }
    }
}
