import Charts
import SwiftUI

enum ProgressTrendMetric: String, CaseIterable, Identifiable {
    case training
    case workouts
    case distance
    case steps
    case sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .training: return ATHLTHLocalization.choose(english: "Training", norwegian: "Trening")
        case .workouts: return ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter")
        case .distance: return ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
        case .steps: return "Steps"
        case .sleep: return ATHLTHLocalization.choose(english: "Sleep", norwegian: "Søvn")
        }
    }

    var icon: String {
        switch self {
        case .training: return "clock.fill"
        case .workouts: return "figure.run"
        case .distance: return "point.topleft.down.to.point.bottomright.curvepath"
        case .steps: return "shoeprints.fill"
        case .sleep: return "moon.fill"
        }
    }
}

enum ProgressMetricDetailKind: String, Identifiable {
    case training
    case distance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .training: return ATHLTHLocalization.choose(english: "Training Time", norwegian: "Treningstid")
        case .distance: return ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
        }
    }

    var icon: String {
        switch self {
        case .training: return "clock.fill"
        case .distance: return "point.topleft.down.to.point.bottomright.curvepath"
        }
    }
}

struct ProgressPersonalRecordsView: View {
    let healthRecords: [HealthPersonalRecord]
    let strengthRecords: [StrengthPersonalRecord]
    let repRecords: [StrengthRepPersonalRecord]

    var body: some View {
        List {
            if !healthRecords.isEmpty {
                Section("Endurance") {
                    ForEach(healthRecords) { record in
                        HStack {
                            Label(
                                record.kind.title,
                                systemImage: record.kind.systemImage
                            )
                            Spacer()
                            Text(record.formattedValue)
                                .fontWeight(.semibold)
                        }
                    }
                }
            }

            if !strengthRecords.isEmpty {
                Section("Strength") {
                    ForEach(strengthRecords) { record in
                        HStack {
                            Label(
                                record.title,
                                systemImage: record.kind.systemImage
                            )
                            Spacer()
                            Text(record.value)
                                .fontWeight(.semibold)
                        }
                    }
                }
            }

            if !repRecords.isEmpty {
                Section(ATHLTHLocalization.choose(english: "Rep Records", norwegian: "Repetisjonsrekorder")) {
                    ForEach(repRecords) { record in
                        HStack {
                            Text(record.exerciseName)
                            Spacer()
                            Text(record.value)
                                .fontWeight(.semibold)
                        }
                    }
                }
            }
        }
        .navigationTitle("Personal Records")
        .navigationBarTitleDisplayMode(.inline)
    }
}
