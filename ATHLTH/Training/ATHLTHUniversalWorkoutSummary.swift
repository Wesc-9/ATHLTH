import Charts
import CoreLocation
import SwiftUI
import UIKit

/// Common read-only result header. A static map snapshot replaces the artwork
/// when recorded route evidence is available; never embed a live Map in a scroll cell.
struct ATHLTHWorkoutSummaryHero: View {
    let title: String
    let subtitle: String
    let category: String
    let icon: String
    var coordinates: [CLLocationCoordinate2D] = []
    var routeIdentity: String = ""
    @State private var snapshot: UIImage?
    @State private var snapshotKey = ""
    @State private var trace: [CGPoint] = []

    private var key: String {
        var hash = Hasher()
        for coordinate in coordinates {
            hash.combine(coordinate.latitude)
            hash.combine(coordinate.longitude)
        }
        return "summary-v1|\(routeIdentity)|\(hash.finalize())"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { size in
                ZStack {
                    if coordinates.count >= 2 {
                        ATHLTHTrainDesign.canvas
                        if snapshotKey == key, let snapshot {
                            Image(uiImage: snapshot).resizable().scaledToFill()
                        } else if snapshotKey == key {
                            Canvas { context, extent in
                                guard trace.count >= 2 else { return }
                                let path = Path { path in
                                    for (index, point) in trace.enumerated() {
                                        let value = CGPoint(x: 22 + point.x * max(0, extent.width - 44),
                                                            y: 18 + point.y * max(0, extent.height - 36))
                                        if index == 0 { path.move(to: value) } else { path.addLine(to: value) }
                                    }
                                }
                                context.stroke(path, with: .color(ATHLTHPlanDesign.accentInk),
                                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            }
                        }
                    } else {
                        Image("HomeHero").resizable().scaledToFill()
                    }
                }
                .frame(width: size.size.width, height: size.size.height)
                .clipped()
                .accessibilityHidden(true)
            }
            .frame(height: 126)
            VStack(alignment: .leading, spacing: 6) {
                Label(category, systemImage: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(15)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .task(id: key) {
            let requested = key
            snapshot = nil
            trace = ATHLTHOfflineRouteTraceGeometry.normalizedPoints(coordinates)
            snapshotKey = requested
            guard coordinates.count >= 2 else { return }
            let image = await RouteMapSnapshotCache.image(
                for: coordinates, size: CGSize(width: 420, height: 150), requestID: requested)
            guard !Task.isCancelled, snapshotKey == requested else { return }
            snapshot = image
        }
    }
}

/// Compact editorial metrics without a separate coloured box for every number.
struct ATHLTHSummaryMetricsCard: View {
    let metrics: [ATHLTHWorkoutDisplayMetric]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(ATHLTHLocalization.choose(english: "Overview", norwegian: "Øktoversikt"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16),
                                     count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: 14) {
                ForEach(Array(metrics.enumerated()), id: \.offset) { _, metric in
                    VStack(alignment: .leading, spacing: 5) {
                        Label(metric.label, systemImage: metric.icon)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Text(metric.value)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Rectangle().fill(ATHLTHPlanDesign.warmDivider).frame(height: 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
    }
}

/// Precompute once from the full measured timeline, then cap chart points.
/// Segment boundaries are determined before reducing points, never after.
struct ATHLTHSummaryPulseProjection {
    struct Point: Identifiable {
        let id: Int
        let date: Date
        let bpm: Double
        let segment: Int
    }
    let points: [Point]
    let zones: [ATHLTHRunningHeartRateAnalysis.ZoneDuration]
    let zoneTotal: Double
    let average: Double?
    let maximum: Double?

    init(samples: [ATHLTHRunningHeartRatePoint], maximumBPM: Double?) {
        let valid = samples.filter { $0.bpm.isFinite && (30...240).contains($0.bpm) }
            .sorted { $0.date < $1.date }
        var previous: Date?
        var segment = 0
        let raw = valid.enumerated().map { index, point in
            if let previous, point.date.timeIntervalSince(previous) > 90 { segment += 1 }
            previous = point.date
            return Point(id: index, date: point.date, bpm: point.bpm, segment: segment)
        }
        if raw.count > 220 {
            points = (0..<220).map { raw[Int((Double($0) * Double(raw.count - 1) / 219).rounded())] }
        } else {
            points = raw
        }
        let durations = ATHLTHRunningHeartRateAnalysis.zoneDurations(valid, maximumBPM: maximumBPM)
        zones = durations
        zoneTotal = durations.reduce(0) { $0 + $1.seconds }
        average = valid.isEmpty ? nil : valid.reduce(0) { $0 + $1.bpm } / Double(valid.count)
        maximum = valid.map(\.bpm).max()
    }
}

struct ATHLTHSummaryPulseCard: View {
    let projection: ATHLTHSummaryPulseProjection
    let average: Double?
    let maximum: Double?
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("Heart rate", "Puls gjennom økten"), systemImage: "heart")
                .font(.title3.weight(.semibold))
            HStack(spacing: 18) {
                pulseValue(tr("Average", "Snittpuls"), average ?? projection.average)
                Divider().frame(height: 35)
                pulseValue(tr("Peak", "Makspuls"), maximum ?? projection.maximum)
            }
            if projection.points.count >= 2 {
                Chart(projection.points) { point in
                    LineMark(x: .value("Time", point.date), y: .value("BPM", point.bpm),
                             series: .value("Segment", point.segment))
                        .foregroundStyle(Color(red: 0.76, green: 0.27, blue: 0.25))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.hour().minute()) } }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                .frame(height: 142)
                .accessibilityLabel(tr("Measured pulse over time", "Målt puls over tid"))
            }
            if projection.zoneTotal > 0 {
                Divider()
                Text(tr("Time in heart-rate zones", "Tid i pulssoner")).font(.subheadline.weight(.semibold))
                ForEach(projection.zones) { zone in
                    HStack(spacing: 10) {
                        Text("Z\(zone.zone)").font(.caption.weight(.semibold)).frame(width: 26, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(ATHLTHTrainDesign.canvas)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Color(red: 0.76, green: 0.27, blue: 0.25)
                                        .opacity(0.25 + Double(zone.zone) * 0.14))
                                        .frame(width: g.size.width * CGFloat(zone.seconds / projection.zoneTotal))
                                }
                        }.frame(height: 8)
                        Text(ATHLTHWorkoutSummaryEngine.durationText(zone.seconds))
                            .font(.caption.monospacedDigit()).frame(minWidth: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(tr("Estimated zones using your configured maximum; only measured time within Z1–Z5 is counted.",
                        "Soner beregnet med din registrerte makspuls. Kun målt tid innenfor Z1–Z5 telles."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if projection.points.isEmpty {
                Text(tr("No recorded pulse timeline available.", "Ingen registrert pulskurve tilgjengelig."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                Text(tr("Zone times require measured samples and a configured maximum.",
                        "Tid i pulssoner krever målinger og registrert makspuls."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .padding(16)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
    }

    private func pulseValue(_ title: String, _ bpm: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(ATHLTHWorkoutSummaryEngine.pulseText(bpm)).font(.title2.weight(.semibold).monospacedDigit())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ATHLTHSummaryStrengthProjection {
    struct Row: Identifiable {
        let id: UUID
        let title: String
        let effort: Double
        let rest: Double
        let sets: Int
        let reps: Int
        let volume: Double
    }
    let rows: [Row]
    let effort: Double
    let rest: Double
    let scale: Double
    let volumeScale: Double

    init(workout: StrengthWorkoutLog) {
        let projection = StrengthActiveSummaryProjection(workout: workout)
        let entries = Dictionary(grouping: projection.entries, by: { $0.exercise.id })
        let values = workout.exercises.compactMap { exercise -> Row? in
            let recorded = entries[exercise.id] ?? []
            guard !recorded.isEmpty else { return nil }
            let work = recorded.filter { !$0.isRecoveryPhase }
            let duration = work.compactMap { $0.set.actualSetElapsedSeconds ?? $0.set.watchActiveDurationSeconds }
                .filter { $0.isFinite && $0 >= 0 }.reduce(0, +)
            let volume = work.map { $0.set.volumeKilograms }.filter { $0.isFinite && $0 > 0 }.reduce(0, +)
            return Row(id: exercise.id, title: exercise.exercise.displayName, effort: duration,
                       rest: recorded.reduce(0) { $0 + $1.restSeconds }, sets: work.count, reps: work.reduce(0) { $0 + max(0, $1.set.resolvedCompletedReps ?? 0) }, volume: volume)
        }
        rows = values
        effort = values.reduce(0) { $0 + $1.effort }
        rest = values.reduce(0) { $0 + $1.rest }
        scale = max(1, values.map { $0.effort + $0.rest }.max() ?? 0)
        volumeScale = max(1, values.map(\.volume).max() ?? 0)
    }
}

struct ATHLTHSummaryStrengthCard: View {
    let projection: ATHLTHSummaryStrengthProjection
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    var body: some View {
        if !projection.rows.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Exercise analysis", "Øvelsesanalyse")).font(.title3.weight(.semibold))
                if projection.effort + projection.rest > 0 {
                    HStack {
                        Label(ATHLTHWorkoutSummaryEngine.durationText(projection.effort), systemImage: "figure.strengthtraining.traditional")
                        Spacer()
                        Label(ATHLTHWorkoutSummaryEngine.durationText(projection.rest), systemImage: "pause.circle")
                    }.font(.subheadline.weight(.semibold))
                    HStack {
                        Label(tr("Recorded work", "Registrert arbeid"), systemImage: "circle.fill").foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Spacer()
                        Label(tr("Recorded rest", "Registrert pause"), systemImage: "circle.fill").foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }.font(.caption)
                }
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(projection.rows) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(row.title).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(row.sets) " + tr("sets", "sett") + (row.reps > 0 ? " · \(row.reps) reps" : "")).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            if row.effort + row.rest > 0 {
                                GeometryReader { g in
                                    HStack(spacing: 0) {
                                        Rectangle().fill(ATHLTHPlanDesign.accentInk)
                                            .frame(width: g.size.width * CGFloat(row.effort / projection.scale))
                                        Rectangle().fill(ATHLTHPlanDesign.secondaryInk.opacity(0.45))
                                            .frame(width: g.size.width * CGFloat(row.rest / projection.scale))
                                    }
                                }.frame(height: 8).clipShape(Capsule())
                                Text(tr("Work", "Arbeid") + " " + ATHLTHWorkoutSummaryEngine.durationText(row.effort) +
                                     " · " + tr("Rest", "Pause") + " " + ATHLTHWorkoutSummaryEngine.durationText(row.rest))
                                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            if row.volume > 0 {
                                HStack {
                                    Text(tr("Volume", "Volum"))
                                    Spacer()
                                    Text(row.volume.formatted(.number.precision(.fractionLength(0...1))) + " kg")
                                }.font(.caption.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                GeometryReader { g in
                                    Capsule().fill(ATHLTHTrainDesign.canvas).overlay(alignment: .leading) {
                                        Capsule().fill(ATHLTHPlanDesign.accentInk.opacity(0.65)).frame(width: g.size.width * CGFloat(row.volume / projection.volumeScale))
                                    }
                                }.frame(height: 5)
                            }
                        }.accessibilityElement(children: .combine)
                    }
                }
                Text(tr("Only registered set times and rests; unmeasured time is not assigned to an exercise.",
                        "Kun registrerte setttider og pauser. Ukjent tid fordeles ikke på øvelser."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(16)
            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
        }
    }
}

struct ATHLTHSummaryRunCard: View {
    let splits: [ATHLTHRunningResultInsights.KilometerSplit]
    let elevation: [ATHLTHRunningResultInsights.ElevationPoint]
    let healthDistance: Bool
    @State private var showAll = false
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !splits.isEmpty {
                paceCard
            }
            if elevation.count >= 5 {
                elevationCard
            }
        }
    }

    private var paceCard: some View {
        let fastest = splits.map(\.durationSeconds).min() ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Label(tr("Kilometre splits", "Fart per kilometer"), systemImage: "speedometer")
                .font(.title3.weight(.semibold))
            Text(healthDistance ? tr("Measured distance samples", "Målte distansedata fra Apple Health")
                : tr("Verified GPS kilometres", "Kvalitetssikrede GPS-kilometer"))
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            LazyVStack(spacing: 10) {
                ForEach(showAll ? splits : Array(splits.prefix(12))) { split in
                    HStack(spacing: 9) {
                        Text("\(split.kilometer)").font(.caption.monospacedDigit())
                            .frame(width: 25, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(ATHLTHTrainDesign.canvas)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(ATHLTHPlanDesign.accentInk.opacity(split.durationSeconds == fastest ? 1 : 0.60))
                                        .frame(width: g.size.width * CGFloat(min(1, fastest / max(split.durationSeconds, 1))))
                                }
                        }.frame(height: 9)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(ATHLTHWorkoutSummaryEngine.paceText(split.durationSeconds))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                            Text(ATHLTHWorkoutSummaryEngine.speedText(3600 / max(split.durationSeconds, 1)))
                                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }.accessibilityElement(children: .combine)
                }
            }
            if splits.count > 12 {
                Button {
                    showAll.toggle()
                } label: {
                    Text(showAll ? tr("Show fewer", "Vis færre") : tr("Show all kilometres", "Vis alle kilometer"))
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }.buttonStyle(.plain).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
        }
        .padding(16)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
    }

    private var elevationCard: some View {
        let low = elevation.map(\.altitudeMeters).min() ?? 0
        let high = elevation.map(\.altitudeMeters).max() ?? 0
        let gain = zip(elevation, elevation.dropFirst()).reduce(0.0) { result, pair in
            result + max(0, pair.1.altitudeMeters - pair.0.altitudeMeters)
        }
        return VStack(alignment: .leading, spacing: 12) {
            Label(tr("Elevation profile", "Høydeprofil"), systemImage: "mountain.2")
                .font(.title3.weight(.semibold))
            HStack {
                Label("≈ " + gain.formatted(.number.precision(.fractionLength(0))) + ATHLTHLocalization.choose(english: " m", norwegian: " hm"), systemImage: "arrow.up.right")
                Spacer()
                Text("\(Int(low.rounded()))–\(Int(high.rounded())) m")
            }.font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
            Chart(elevation) { point in
                AreaMark(x: .value("km", point.distanceKilometers),
                         yStart: .value("Base", low), yEnd: .value("m", point.altitudeMeters))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk.opacity(0.12))
                LineMark(x: .value("km", point.distanceKilometers), y: .value("m", point.altitudeMeters))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            .chartXAxisLabel("km").chartYAxisLabel("m")
            .frame(height: 135)
            .accessibilityLabel(tr("GPS elevation profile", "GPS-høydeprofil"))
            Text(tr("Ascent estimated from the recorded elevation profile.", "Stigning estimert fra registrert høydeprofil."))
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(16)
            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
    }
}
