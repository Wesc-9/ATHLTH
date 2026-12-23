import Charts
import SwiftUI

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
