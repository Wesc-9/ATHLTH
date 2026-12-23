import SwiftUI

/// Rules are chosen before invitations become ready. The compact controls
/// intentionally avoid large cards and keep every choice readable on iPhone.
struct ATHLTHTournamentRuleConfigurationSection: View {
    @Binding var activities: Set<ATHLTHTournamentActivity>
    @Binding var authority: ATHLTHTournamentRulesAuthority
    @Binding var cadenceDays: Int
    @Binding var completionHours: Int
    /// New competition scheduling is shown in the unified Start & Progress
    /// section; avoid displaying a conflicting legacy "new exercise" timer.
    var showsLegacyRoundTiming = true
    /// The creator shows disciplines and decision rights in separate tabs.
    enum Part { case all, activities, authority }
    var part: Part = .all

    private let columns = [GridItem(.flexible(), spacing: 9),
                           GridItem(.flexible(), spacing: 9)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if part != .authority {
            Text(part == .all ? ATHLTHLocalization.choose(english: "Disciplines and rules", norwegian: "Grener og regler")
                 : ATHLTHLocalization.choose(english: "Disciplines", norwegian: "Grener"))
                .font(.system(size: 24, weight: .regular, design: .serif))
                .foregroundStyle(ATHLTHArenaV3Style.ink)

            Text("Velg én eller flere grener. Deltakerne kan bare foreslå øvelser fra de valgte grenene.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)

            LazyVGrid(columns: columns, spacing: 9) {
                ForEach(ATHLTHTournamentActivity.allCases) { activity in
                    let available = activity.isAvailableForCreation
                    Button {
                        guard available || activities.contains(activity) else { return }
                        if activities.contains(activity) {
                            activities.remove(activity)
                        } else {
                            activities.insert(activity)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: activity.symbol)
                                .font(.system(size: 17, weight: .light))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(width: 24)
                            Text(activity.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .foregroundStyle(ATHLTHArenaV3Style.ink)
                            Spacer(minLength: 1)
                            Image(systemName: !available ? "lock" : activities.contains(activity)
                                  ? "checkmark.circle.fill" : "circle")
                                .font(.caption)
                                .foregroundStyle(activities.contains(activity)
                                                 ? ATHLTHArenaV3Style.gold
                                                 : ATHLTHArenaV3Style.secondary)
                        }
                        .padding(.horizontal, 11)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(ATHLTHArenaV3Style.panel())
                    }
                    .buttonStyle(.plain)
                    .disabled(!available && !activities.contains(activity))
                    .opacity(available ? 1 : 0.42)
                    .accessibilityValue(
                        !available ? (activities.contains(activity) ? ATHLTHLocalization.choose(english: "Not available – tap to remove", norwegian: "Ikke tilgjengelig – trykk for å fjerne") : ATHLTHLocalization.choose(english: "Coming later", norwegian: "Kommer senere")) : activities.contains(activity) ? ATHLTHLocalization.choose(english: "Selected", norwegian: "Valgt") : ATHLTHLocalization.choose(english: "Not selected", norwegian: "Ikke valgt")
                    )
                }
            }

            Text("Sykling, svømming og tur kommer senere.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)

            if !activities.isEmpty {
                Label(ATHLTHLocalization.choose(english: "Selected discipline: ", norwegian: "Valgt gren: ") + ATHLTHTournamentActivity.allCases
                    .filter { activities.contains($0) }.map(\.title).joined(separator: ATHLTHLocalization.choose(english: " and ", norwegian: " og ")),
                    systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if activities.isEmpty {
                Label("Velg minst én tillatt aktivitet.",
                      systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            }

            if part != .activities {
            Text("Hvem bestemmer reglene?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .padding(.top, 4)

            ForEach(ATHLTHTournamentRulesAuthority.allCases) { option in
                Button {
                    authority = option
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: option == .owner
                              ? "person.crop.circle" : "person.3")
                            .font(.title3.weight(.ultraLight))
                            .frame(width: 30)
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHArenaV3Style.ink)
                            Text(option.subtitle)
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        Spacer(minLength: 1)
                        Image(systemName: authority == option
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHArenaV3Style.panel())
                }
                .buttonStyle(.plain)
            }

            }

            if showsLegacyRoundTiming {
            VStack(spacing: 13) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ny øvelse")
                            .font(.subheadline.weight(.semibold))
                        Text("Hvor ofte en ny øvelse åpner")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    Spacer(minLength: 1)
                    Picker("Intervall", selection: $cadenceDays) {
                        ForEach(ATHLTHTournamentCadence.options, id: \.self) { days in
                            Text(ATHLTHTournamentCadence.title(for: days))
                                .tag(days)
                        }
                    }
                    .labelsHidden()
                    .tint(ATHLTHArenaV3Style.gold)
                }

                Divider().opacity(0.5)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Gjennomføringsfrist")
                            .font(.subheadline.weight(.semibold))
                        Text("Tid fra øvelsen blir tilgjengelig")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    Spacer(minLength: 1)
                    Picker("Frist", selection: $completionHours) {
                        ForEach(ATHLTHTournamentCadence.completionHours,
                                id: \.self) { hours in
                            Text(ATHLTHTournamentCadence.window(hours))
                                .tag(hours)
                        }
                    }
                    .labelsHidden()
                    .tint(ATHLTHArenaV3Style.gold)
                }
            }
            .font(.subheadline)
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())

            if completionHours > cadenceDays * 24 {
                Label("Øvelser kan overlappe. Flere frister kan derfor være aktive samtidig.",
                      systemImage: "calendar.badge.clock")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            }
            if part != .activities && authority == .group {
                Text("Arrangørens valg er et første forslag. Deltakerne kan sende alternativer, og et flertall må godkjenne reglene før øvelsene velges og lobbyen kan bli klar.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
