import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A user-initiated, in-memory PDF. No HealthKit details are written to a
/// temporary app file until the system export destination is chosen.
struct ATHLTHStudioReportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents
        else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum ATHLTHStudioReportRenderer {
    static func make(
        workouts: [WorkoutSummary], days: Int,
        includeDetails: Bool, includeEnergy: Bool,
        now: Date = .now
    ) -> Data {
        let from = Calendar.current.date(
            byAdding: .day, value: -max(1, min(365, days)), to: now
        ) ?? .distantPast
        let rows = workouts.filter {
            $0.startDate >= from && $0.startDate <= now &&
            $0.duration.isFinite && $0.duration >= 0
        }.sorted { $0.startDate > $1.startDate }

        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        // The report follows the chosen theme and language, like the app.
        let ink = UIColor(ATHLTHStudioStyle.ink)
        let gold = UIColor(ATHLTHStudioStyle.gold)
        let muted = UIColor(ATHLTHTheme.mutedText)
        let canvas = UIColor(ATHLTHStudioStyle.canvas)
        func tr(_ english: String, _ norwegian: String) -> String {
            ATHLTHLocalization.choose(english: english, norwegian: norwegian)
        }

        let minutes = rows.reduce(0.0) { $0 + $1.duration / 60 }
        let distance = rows.reduce(0.0) {
            $0 + max(0, $1.distanceKilometers ?? 0)
        }
        let running = rows.filter { $0.activity == .running }
        let strength = rows.filter { $0.activity == .strength }
        let bestPace = running.compactMap { row -> Double? in
            guard let km = row.distanceKilometers, km >= 1,
                  row.duration > 0 else { return nil }
            let pace = row.duration / km
            return (120...3_600).contains(pace) ? pace : nil
        }.min()

        return renderer.pdfData { context in
            func put(_ value: String, _ x: CGFloat, _ y: CGFloat,
                     width: CGFloat = 500, size: CGFloat = 11,
                     color: UIColor? = nil, bold: Bool = false) {
                let foreground = color ?? ink
                let font = bold
                    ? UIFont.systemFont(ofSize: size, weight: .semibold)
                    : UIFont.systemFont(ofSize: size)
                (value as NSString).draw(
                    in: CGRect(x: x, y: y, width: width, height: size * 2.3),
                    withAttributes: [
                        .font: font,
                        .foregroundColor: foreground
                    ]
                )
            }

            func header(_ pageNumber: Int) {
                context.beginPage()
                canvas.setFill()
                UIRectFill(page)
                put("ATHLTH", 36, 26, size: 15, color: gold, bold: true)
                put("YOUR BODY. YOUR DATA. YOUR PROGRESS.", 132, 31,
                    width: 350, size: 9, color: muted)
                gold.setFill()
                UIRectFill(CGRect(x: 36, y: 55, width: 523, height: 2))
                put(tr("PERSONAL TRAINING REPORT", "PERSONLIG TRENINGSRAPPORT"), 36, 72,
                    size: 23, bold: true)
                put("\(from.athlthText(date: .abbreviated, time: .omitted)) — " +
                    now.athlthText(date: .abbreviated, time: .omitted),
                    36, 110, size: 11, color: muted)
                put(tr("Page \(pageNumber)", "Side \(pageNumber)"), 492, 31, width: 70, size: 9, color: muted)
                put(tr("Generated locally from available recorded workouts. Missing Health permission or data may affect coverage.",
                       "Laget på enheten fra tilgjengelige registrerte økter. Manglende tilgang til Helse eller manglende data kan påvirke innholdet."),
                    36, 796, width: 525, size: 8, color: muted)
            }

            header(1)
            put(tr("WORKOUT SUMMARY", "OPPSUMMERING"), 36, 153, size: 12, color: gold, bold: true)
            put(tr("Recorded workouts", "Registrerte økter"), 36, 184, size: 11, color: muted)
            put("\(rows.count)", 195, 180, size: 16, bold: true)
            put(tr("Training time", "Treningstid"), 36, 218, size: 11, color: muted)
            put((ATHLTHMetricText.decimal(minutes / 60, digits: 1) + " " + ATHLTHMetricText.hourUnit), 195, 214,
                size: 16, bold: true)
            put(tr("Distance", "Distanse"), 36, 252, size: 11, color: muted)
            put(ATHLTHMetricText.kilometers(distance, digits: 2), 195, 248,
                size: 16, bold: true)
            put(tr("Running / strength", "Løping / styrke"), 36, 286, size: 11, color: muted)
            put("\(running.count) / \(strength.count)", 195, 282,
                size: 16, bold: true)

            put(tr("PERIOD HIGHLIGHTS", "HØYDEPUNKTER I PERIODEN"), 36, 332, size: 12, color: gold, bold: true)
            if let bestPace {
                let rounded = Int(bestPace.rounded())
                put(tr("Best recorded run average pace in this period:",
                       "Beste registrerte snittempo på en løpetur i perioden:"),
                    36, 362, size: 10, color: muted)
                put(String(format: "%d:%02d min/km",
                           rounded / 60, rounded % 60), 36, 384,
                    size: 16, bold: true)
            } else {
                put(tr("Insufficient running data for a valid pace comparison.",
                       "For lite løpedata til å sammenligne tempo."),
                    36, 364, width: 500, size: 10, color: muted)
            }
            put(tr("These are observations for the selected dates, not lifetime personal records, clinical recovery results or injury forecasts.",
                   "Dette er observasjoner for valgt periode, ikke personlige rekorder, medisinske vurderinger eller varsler om skade."),
                36, 430, width: 518, size: 10, color: muted)

            guard includeDetails else {
                put(tr("Workout-by-workout details were excluded by your selection.",
                       "Du valgte å ikke ta med detaljer om hver økt."),
                    36, 478, width: 520, size: 10, color: muted)
                return
            }

            // Put data rows on separate pages. Never allow a page boundary to
            // cut a health entry in half. Only explicitly selected columns
            // are exported.
            let pageSize = 22
            for offset in stride(from: 0, to: rows.count, by: pageSize) {
                header(2 + offset / pageSize)
                put(tr("RECORDED SESSIONS", "REGISTRERTE ØKTER"), 36, 153, size: 13, color: gold, bold: true)
                put(tr("Date", "Dato"), 36, 189, size: 10, bold: true)
                put(tr("Activity", "Aktivitet"), 145, 189, size: 10, bold: true)
                put(tr("Time", "Tid"), 302, 189, size: 10, bold: true)
                put(tr("Distance", "Distanse"), 375, 189, size: 10, bold: true)
                if includeEnergy {
                    put(tr("Energy", "Energi"), 467, 189, size: 10, bold: true)
                }
                for (index, row) in rows.dropFirst(offset).prefix(pageSize).enumerated() {
                    let y = CGFloat(217 + index * 24)
                    if index.isMultiple(of: 2) {
                        UIColor.white.withAlphaComponent(0.65).setFill()
                        UIRectFill(CGRect(x: 34, y: y - 3, width: 526, height: 23))
                    }
                    put(row.startDate.athlthText(date: .abbreviated,
                                                time: .omitted),
                        36, y, width: 105, size: 9)
                    put(HomeCompletedWorkoutPresentation.title(for: row.activity), 145, y, width: 150, size: 9)
                    put("\(Int(row.duration / 60)) min",
                        302, y, width: 70, size: 9)
                    put(row.distanceKilometers.map {
                        ATHLTHMetricText.kilometers($0, digits: 2)
                    } ?? "—", 375, y, width: 86, size: 9)
                    if includeEnergy {
                        put(row.activeEnergyKilocalories.map {
                            String(format: "%.0f kcal", $0)
                        } ?? "—", 467, y, width: 90, size: 9)
                    }
                }
            }
        }
    }
}

/// Health data are never included in a PDF without an explicit export action.
struct ATHLTHStudioReportExportView: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @State private var recordingProjection = ATHLTHRecordedWorkoutProjection()
    @Environment(\.dismiss) private var dismiss
    @State private var periodDays = 90
    @State private var includeDetails = false
    @State private var includeEnergy = false
    @State private var exportedFile: ATHLTHStudioReportDocument?
    @State private var showingExporter = false
    @State private var exportError: String?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(tr("Report period", "Rapportperiode"),
                           selection: $periodDays) {
                        Text(tr("28 days", "28 dager")).tag(28)
                        Text(tr("90 days", "90 dager")).tag(90)
                        Text(tr("1 year", "1 år")).tag(365)
                    }
                    Toggle(tr("Include individual workouts",
                              "Inkluder enkeltøkter"), isOn: $includeDetails)
                    Toggle(tr("Include active energy", "Inkluder aktiv energi"),
                           isOn: $includeEnergy)
                        .disabled(!includeDetails)
                } header: {
                    Text(tr("Choose what to share", "Velg hva du vil dele"))
                }
                Section {
                    Text(tr(
                        "The report is prepared on your device after you press Export. It contains only the selected training data. It is not uploaded by ATHLTH Studio.",
                        "Rapporten opprettes på enheten når du trykker Eksporter. Den inneholder bare de valgte treningsdataene og lastes ikke opp av ATHLTH Studio."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    Text(tr(
                        "The report includes completed ATHLTH and Apple Health workouts available on this device. Missing access or synchronization may mean some recordings are absent.",
                        "Rapporten inkluderer gjennomførte ATHLTH- og Apple Health-økter tilgjengelig på denne enheten. Manglende tilgang eller synkronisering kan bety at noen økter mangler."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Section {
                    Button {
                        let data = ATHLTHStudioReportRenderer.make(
                            workouts: recordingProjection.recordings(session: session, health: health, strength: strength, phone: phone), days: periodDays,
                            includeDetails: includeDetails,
                            includeEnergy: includeEnergy
                        )
                        exportedFile = ATHLTHStudioReportDocument(data: data)
                        showingExporter = true
                    } label: {
                        Label(tr("Export training report as PDF",
                                 "Eksporter treningsrapport som PDF"),
                              systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("athlth-ipad-report-export")
                }
            }
            .navigationTitle(tr("Training report", "Treningsrapport"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        .onChange(of: session.profile.userID) { _, _ in
            showingExporter = false
            exportedFile = nil
            exportError = nil
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportedFile,
            contentType: .pdf,
            defaultFilename: "ATHLTH_Training_Report"
        ) { result in
            if case let .failure(error) = result {
                exportError = error.localizedDescription
            }
            exportedFile = nil
        }
        .alert(
            tr("Could not export report", "Kunne ikke eksportere rapporten"),
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
    }
}
