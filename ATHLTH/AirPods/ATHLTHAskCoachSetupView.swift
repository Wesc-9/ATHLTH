import AppIntents
import SwiftUI

/// How to reach the coach from the AirPods. Apple decides what the buttons
/// do, so the way in is Siri on a long press.
struct ATHLTHAskCoachSetupView: View {
    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        ATHLTHSettingsScreen(title: tr("Ask your coach", "Spør coachen"),
            subtitle: tr("From your AirPods, with the phone in your pocket", "Fra AirPods, med telefonen i lomma")) {
            ATHLTHSettingsGroup(title: tr("Set up once", "Sett opp én gang")) {
                PremiumSettingsCard {
                    step(1, tr("Let a long press start Siri", "La et langt trykk starte Siri"),
                         tr("With your AirPods in: Settings → your AirPods → Controls & Gestures → Press and Hold. Choose left or right, and then Siri. The other one can still control noise.",
                            "Ha AirPods i ørene. Åpne Innstillinger på iPhone, velg AirPods og finn valgene for å trykke og holde. Velg venstre eller høyre, og så Siri. Den andre kan fortsatt styre støykontroll."))
                    Divider().padding(.leading, 62)
                    step(2, tr("Make your own phrase", "Lag din egen setning"),
                         tr("Open Shortcuts, make a new shortcut with «Ask your coach» from ATHLTH, and name it what you want to say, such as «Ask the coach».",
                            "Åpne Snarveier, lag en ny snarvei med «Spør coachen» fra ATHLTH, og gi den navnet du vil si, for eksempel «Spør coachen»."))
                    ShortcutsLink()
                        .shortcutsLinkStyle(.automatic)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 18)
                }
            }
            ATHLTHSettingsGroup(title: tr("In your workout", "I økten")) {
                PremiumSettingsCard {
                    step(1, tr("Hold the AirPod", "Hold inne på AirPod-en"), tr("Wait for the sound from Siri.", "Vent på lyden fra Siri."))
                    Divider().padding(.leading, 62)
                    step(2, tr("Say your phrase", "Si setningen din"), tr("«Ask the coach»", "«Spør coachen»"))
                    Divider().padding(.leading, 62)
                    step(3, tr("Ask", "Still spørsmålet"), tr("You hear the answer. The workout continues.", "Du hører svaret. Økten fortsetter."))
                }
            }
            ATHLTHSettingsGroup(title: tr("What the presses do", "Hva trykkene gjør")) {
                PremiumSettingsCard {
                    press(tr("One press", "Ett trykk"), tr("Play and pause", "Spill av og pause"))
                    Divider().padding(.leading, 18)
                    press(tr("Two presses", "To trykk"), tr("Next song", "Neste sang"))
                    Divider().padding(.leading, 18)
                    press(tr("Three presses", "Tre trykk"), tr("Previous song", "Forrige sang"))
                    Divider().padding(.leading, 18)
                    press(tr("Press and hold", "Trykk og hold"), tr("Noise control or Siri", "Støykontroll eller Siri"))
                }
                Text(tr("Apple only lets you choose what press and hold does. This applies to AirPods with a stem.",
                        "Apple lar deg bare velge hva trykk og hold skal gjøre. Dette gjelder AirPods med stilk."))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 16)
            }
            Text(tr("Siri turns your voice into text. ATHLTH makes the answer on your phone, without using workout data, heart rate or location.",
                    "Siri gjør stemmen din om til tekst. ATHLTH lager svaret på telefonen, uten å bruke øktdata, puls eller posisjon."))
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText).padding(.horizontal, 16)
        }
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(String(number))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 30, height: 30)
                .background(ATHLTHTheme.accentSoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    private func press(_ gesture: String, _ result: String) -> some View {
        HStack {
            Text(gesture).foregroundStyle(ATHLTHTheme.primaryText)
            Spacer(minLength: 12)
            Text(result).foregroundStyle(ATHLTHTheme.mutedText).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.horizontal, 18)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}
