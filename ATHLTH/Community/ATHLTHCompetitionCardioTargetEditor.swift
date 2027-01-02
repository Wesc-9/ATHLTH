import SwiftUI

/// A running or walking target chosen by the user. The server stores it as an
/// ordinary activity template, so it can be sent like the preset targets.
struct ATHLTHCompetitionCardioTarget: Equatable {
    enum Metric: String, CaseIterable, Identifiable {
        case duration, distance
        var id: Self { self }
    }

    var activity: ATHLTHTournamentActivity
    var treadmill: Bool
    var metric: Metric
    /// Seconds for a time limit, meters for a distance.
    var value: Int

    static let defaultSeconds = 1_800
    static let secondsRange = 30...36_000
    static let metersRange = 50...100_000
    static let sprintMeters = [60, 100, 200, 400]

    var isSprint: Bool {
        activity == .running && !treadmill && metric == .distance && value <= 400
    }

    var isValid: Bool {
        (activity == .running || activity == .walking) &&
            (metric == .duration ? Self.secondsRange : Self.metersRange).contains(value)
    }

    var choice: ATHLTHCardioChoice { treadmill ? .treadmill : .ordinary }

    /// The card names the measure. The library exercise only supplies the picture.
    var competitionTitle: String {
        if isSprint { return "Sprint" }
        switch metric {
        case .duration:
            return ATHLTHLocalization.choose(english: "Longest distance", norwegian: "Lengste distanse")
        case .distance:
            return ATHLTHLocalization.choose(english: "Fastest time", norwegian: "Raskeste tid")
        }
    }

    /// The target itself: "30 min", "5 km" or "100 m".
    var competitionValueText: String {
        switch metric {
        case .duration:
            if value > 0 && value % 60 == 0 {
                return "\(value / 60) min"
            }
            return "\(value)" + ATHLTHLocalization.choose(english: " sec", norwegian: " sek")
        case .distance:
            if value >= 1_000 && value % 1_000 == 0 {
                return "\(value / 1_000) km"
            }
            if value >= 1_000 {
                let kilometers = Double(value) / 1_000
                return kilometers.formatted(.number.precision(.fractionLength(0...2))) + " km"
            }
            return "\(value) m"
        }
    }

    /// Reads a target back from a preset or a stored custom template.
    init?(_ detail: ATHLTHTournamentExerciseSearchResult) {
        guard detail.isActivityTemplate,
              detail.activity == .running || detail.activity == .walking,
              let metric = Metric(rawValue: detail.metric),
              let number = detail.targetValue, number.isFinite, (1...500_000).contains(number) else { return nil }
        self.init(activity: detail.activity,
                  treadmill: detail.slug?.contains("-treadmill-") == true,
                  metric: metric, value: Int(number.rounded()))
    }

    init(activity: ATHLTHTournamentActivity, treadmill: Bool,
         metric: Metric = .duration, value: Int = Self.defaultSeconds) {
        self.activity = activity
        self.treadmill = treadmill
        self.metric = metric
        self.value = value
    }
}

struct ATHLTHCompetitionCardioEdit: Identifiable {
    /// The exercise in the list that the new target replaces.
    let id: UUID
    let target: ATHLTHCompetitionCardioTarget
}

/// Attaches the target editor and its error message to the competition setup.
struct ATHLTHCompetitionCardioEditing: ViewModifier {
    @Binding var edit: ATHLTHCompetitionCardioEdit?
    @Binding var error: String?
    let onSave: (UUID, ATHLTHCompetitionCardioTarget) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $edit) { item in
                ATHLTHCompetitionCardioTargetEditor(target: item.target) { onSave(item.id, $0) }
                    .presentationDetents([.medium])
            }
            .alert(ATHLTHLocalization.choose(english: "Could not add the exercise", norwegian: "Kunne ikke legge til øvelsen"),
                   isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
    }
}

private struct ATHLTHCompetitionCardioTargetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let target: ATHLTHCompetitionCardioTarget
    let onSave: (ATHLTHCompetitionCardioTarget) -> Void

    @State private var metric: ATHLTHCompetitionCardioTarget.Metric
    @State private var minutes: Int
    @State private var kilometers: Double

    init(target: ATHLTHCompetitionCardioTarget, onSave: @escaping (ATHLTHCompetitionCardioTarget) -> Void) {
        self.target = target
        self.onSave = onSave
        _metric = State(initialValue: target.metric)
        _minutes = State(initialValue: target.metric == .duration ? max(1, target.value / 60) : 30)
        _kilometers = State(initialValue: target.metric == .distance ? Double(target.value) / 1_000 : 5)
    }

    private var result: ATHLTHCompetitionCardioTarget {
        var value = target
        value.metric = metric
        if metric == .duration {
            value.value = minutes > 0 && minutes <= 600 ? minutes * 60 : 0
        } else {
            value.value = kilometers.isFinite && kilometers > 0 && kilometers <= 100
                ? Int((kilometers * 1_000).rounded()) : 0
        }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(ATHLTHLocalization.choose(english: "Winner", norwegian: "Vinner"), selection: $metric) {
                    Text(ATHLTHLocalization.choose(english: "Longest distance", norwegian: "Lengst distanse"))
                        .tag(ATHLTHCompetitionCardioTarget.Metric.duration)
                    Text(ATHLTHLocalization.choose(english: "Fastest time", norwegian: "Raskest tid"))
                        .tag(ATHLTHCompetitionCardioTarget.Metric.distance)
                }
                .pickerStyle(.segmented)
                if metric == .duration {
                    LabeledContent(ATHLTHLocalization.choose(english: "Minutes", norwegian: "Minutter")) {
                        TextField("30", value: $minutes, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } else {
                    LabeledContent(ATHLTHLocalization.choose(english: "Kilometers", norwegian: "Kilometer")) {
                        TextField("5", value: $kilometers, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .navigationTitle(target.choice.title(walking: target.activity == .walking))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                        onSave(result)
                        dismiss()
                    }
                    .disabled(!result.isValid)
                }
            }
        }
    }
}
