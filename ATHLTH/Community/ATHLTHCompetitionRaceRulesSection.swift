import SwiftUI

/// How results are recorded. What the competition is about is the list of
/// exercises, the same for a duel, shared competition, league and cup.
struct ATHLTHCompetitionRaceRulesSection: View {
    @Binding var settings: ATHLTHTournamentCompetitionSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Registrering og utstyr")
                .font(.system(size: 21, weight: .regular, design: .serif))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
            Text("Påkrevd registreringsenhet")
                .font(.subheadline.weight(.semibold))
            Picker("Registreringsenhet", selection: $settings.race.recordingDevice) {
                ForEach(ATHLTHCompetitionRecordingDevice.allCases) { device in
                    Text(device.title).tag(device)
                }
            }
            .pickerStyle(.menu)
            if !settings.race.recordingDevice.allowsResultSubmission {
                Label("Dette enhetskravet kan lagres i en mal, men ikke publiseres. ATHLTH kan ennå ikke verifisere opptaksenheten for konkurranser.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            TextField("Tillatt/påkrevd utstyr (valgfritt)",
                      text: $settings.race.equipmentRules, axis: .vertical)
                .lineLimit(1...3)
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))

            Toggle("Tillat frivillig deling av liveposisjon",
                   isOn: $settings.race.allowOptInLiveLocation)
                .tint(ATHLTHArenaV3Style.gold)
                .font(.subheadline)
            Text("Ingen posisjon deles automatisk. Hver deltaker må selv aktivere deling og gi stedstillatelse; delingen avsluttes når økten avsluttes.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .font(.subheadline)
        .foregroundStyle(ATHLTHArenaV3Style.ink)
        .tint(ATHLTHArenaV3Style.gold)
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }
}
