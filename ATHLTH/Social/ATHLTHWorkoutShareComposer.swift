import SwiftUI
import CoreLocation
import UIKit
import PhotosUI
import ImageIO

/// A read-only, deliberately small export model. Never include GPS coordinates,
/// account identifiers, health samples or private descriptions in a story.
struct ATHLTHWorkoutSharePayload: Equatable {
    enum Field: String, CaseIterable, Identifiable {
        case duration, distance, pace, speed, elevation, bestKilometer, exercises, sets, reps, volume, heaviest, pulse, peakPulse, calories, workoutName, phase, partners
        var id: String { rawValue }
        var title: String {
            switch self {
            case .duration: ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet")
            case .distance: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
            case .pace: ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo")
            case .speed: ATHLTHLocalization.choose(english: "Avg speed", norwegian: "Snittfart")
            case .elevation: ATHLTHLocalization.choose(english: "Elevation gain", norwegian: "Stigning")
            case .bestKilometer: ATHLTHLocalization.choose(english: "Best km", norwegian: "Beste km")
            case .reps: ATHLTHLocalization.choose(english: "Reps", norwegian: "Repetisjoner")
            case .heaviest: ATHLTHLocalization.choose(english: "Heaviest lift", norwegian: "Tyngste løft")
            case .peakPulse: ATHLTHLocalization.choose(english: "Peak HR", norwegian: "Makspuls")
            case .workoutName: ATHLTHLocalization.choose(english: "Workout", norwegian: "Økt")
            case .phase: ATHLTHLocalization.choose(english: "Workout section", norwegian: "Deløkt")
            case .partners: ATHLTHLocalization.choose(english: "Trained with", norwegian: "Trent med")
            case .exercises: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
            case .sets: ATHLTHLocalization.choose(english: "Sets", norwegian: "Sett")
            case .volume: ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum")
            case .pulse: ATHLTHLocalization.choose(english: "Avg HR", norwegian: "Snittpuls")
            case .calories: ATHLTHLocalization.choose(english: "Calories", norwegian: "Kalorier")
            }
        }
        var isOptionalHealthData: Bool { self == .pulse || self == .peakPulse || self == .calories }
        var isContext: Bool { self == .workoutName || self == .phase || self == .partners }
    }

    let workoutID: UUID
    let title: String
    let artwork: String
    let metrics: [Field: String]
    let muscleGroups: [String]
    // Relative path only: no coordinates or location names are exported.
    let routeTrace: [CGPoint]
    let fullRouteTrace: [CGPoint]

    /// Numbers follow the app language; the recorded text always has a point.
    func text(_ field: Field) -> String {
        let value = metrics[field] ?? ""
        guard ATHLTHLocalization.isNorwegian, [.distance, .speed].contains(field) else { return value }
        return value.replacingOccurrences(of: ".", with: ",")
    }

    /// The one number that describes the workout best is shown largest.
    static func ordered(_ fields: Set<Field>) -> [Field] {
        let lead = [Field.distance, .volume, .duration].first(where: fields.contains)
        let rest = Field.allCases.filter { fields.contains($0) && !$0.isContext && $0 != lead }
        return (lead.map { [$0] } ?? []) + rest
    }

    var defaultFields: Set<Field> {
        Set([Field.duration, .distance, .pace, .exercises, .sets, .volume].filter { metrics[$0] != nil }.prefix(4))
    }

    /// Only used for an owned post when the private source recording is
    /// no longer in the local journal. No private values can enter here.
    init(publishedWorkoutID: UUID, title: String, artwork: String, metrics: [Field: String], publishedRoute: [CLLocationCoordinate2D] = []) {
        workoutID = publishedWorkoutID
        self.title = title
        self.artwork = artwork
        self.metrics = metrics.filter { !$0.key.isOptionalHealthData }
        muscleGroups = []
        routeTrace = Self.trace(publishedRoute)
        fullRouteTrace = []
    }

    init(workout: SocialPublishableWorkout, averageHeartRate: Double? = nil, completedSets: Int? = nil,
         route: [CLLocationCoordinate2D] = [], elevationGain: Double? = nil,
         bestKilometer: Double? = nil, phase: String? = nil, partners: [String] = [], maximumHeartRate: Double? = nil) {
        workoutID = workout.id
        let safe = workout.isIndoor == true ? [] : WorkoutRouteSharing.preview(route.filter(CLLocationCoordinate2DIsValid).map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, hideStartAndEnd: true).map(\.coordinate)
        routeTrace = Self.trace(safe)
        fullRouteTrace = workout.isIndoor == true ? [] : Self.trace(route)
        muscleGroups = workout.activity == .strength && !workout.isSports ? (workout.strengthMuscleGroups ?? []) : []
        let tr = ATHLTHLocalization.choose
        if workout.isSports {
            title = workout.sportsActivityTitle
            artwork = "TrainHero"
        } else {
            switch workout.activity {
            case .strength:
                title = tr("Strength", "Styrke")
                artwork = "StrengthQuickHero"
            case .running:
                title = workout.isIndoor == true ? tr("Treadmill running", "Løping på tredemølle") : tr("Running", "Løping")
                artwork = workout.isIndoor == true ? "StrengthFeedGym" : "GoalRunning"
            case .walking:
                title = workout.isIndoor == true ? tr("Treadmill walking", "Gåing på tredemølle") : tr("Walking", "Gåtur")
                artwork = workout.isIndoor == true ? "StrengthFeedGym" : "GoalWalking"
            default:
                title = tr("Workout", "Trening")
                artwork = "TrainHero"
            }
        }
        let summary = ATHLTHWorkoutSummaryEngine(duration: workout.duration,
            distanceMeters: workout.distanceMeters, activeCalories: workout.activeEnergyKilocalories,
            averageHeartRate: ATHLTHWorkoutSummaryEngine.positive(averageHeartRate)
                ?? ATHLTHWorkoutSummaryEngine.positive(workout.recordedAverageHeartRate)
                ?? workout.strengthWorkoutAverageHeartRateBPM,
            activity: workout.isSports ? "sports" : workout.activity.rawValue,
            completedSets: completedSets)
        var values: [Field: String] = [:]
        if summary.durationSeconds != nil { values[.duration] = summary.durationText }
        if summary.distanceMeters != nil { values[.distance] = summary.distanceText }
        if summary.paceSecondsPerKilometer != nil { values[.pace] = summary.paceText }
        if summary.averageHeartRate != nil { values[.pulse] = summary.averagePulseText }
        if summary.activeCalories != nil { values[.calories] = summary.calorieText }
        if workout.activity == .strength && !workout.isSports {
            if let count = workout.strengthExerciseCount, count > 0 { values[.exercises] = String(count) }
            if let count = completedSets, count > 0 { values[.sets] = String(count) }
            if let volume = ATHLTHWorkoutSummaryEngine.positive(workout.strengthTotalVolumeKilograms) {
                values[.volume] = volume.formatted(.number.precision(.fractionLength(0...1))) + " kg"
            }
        }
        if let distance = summary.distanceMeters, let duration = summary.durationSeconds, duration > 0 {
            values[.speed] = ATHLTHWorkoutSummaryEngine.speedText(distance / duration * 3.6)
        }
        if let elevation = ATHLTHWorkoutSummaryEngine.positive(elevationGain), workout.isIndoor != true {
            values[.elevation] = elevation.formatted(.number.precision(.fractionLength(0))) + ATHLTHLocalization.choose(english: " m", norwegian: " hm")
        }
        if let best = ATHLTHWorkoutSummaryEngine.positive(bestKilometer) { values[.bestKilometer] = ATHLTHWorkoutSummaryEngine.paceText(best) }
        if let peak = ATHLTHWorkoutSummaryEngine.positive(maximumHeartRate) ?? ATHLTHWorkoutSummaryEngine.positive(workout.recordedMaximumHeartRate) { values[.peakPulse] = ATHLTHWorkoutSummaryEngine.pulseText(peak) }
        if workout.activity == .strength && !workout.isSports {
            if let reps = workout.strengthTotalReps, reps > 0 { values[.reps] = String(reps) }
            if let weight = ATHLTHWorkoutSummaryEngine.positive(workout.strengthHeaviestWeightKilograms) {
                values[.heaviest] = weight.formatted(.number.precision(.fractionLength(0...1))) + " kg"
            }
        }
        let name = (workout.reviewTitleOverride ?? workout.title).trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != title { values[.workoutName] = String(name.prefix(80)) }
        if let phase, !phase.isEmpty { values[.phase] = String(phase.prefix(80)) }
        if !partners.isEmpty { values[.partners] = String(partners.joined(separator: ", ").prefix(100)) }
        metrics = values
    }

    private static func trace(_ coordinates: [CLLocationCoordinate2D]) -> [CGPoint] {
        let valid = coordinates.filter(CLLocationCoordinate2DIsValid)
        guard valid.count >= 2 else { return [] }
        let step = max(1, Int(ceil(Double(valid.count) / 299)))
        var bounded = stride(from: 0, to: valid.count, by: step).map { valid[$0] }
        if let last = valid.last { bounded.append(last) }
        return ATHLTHOfflineLiveRouteProjection.project(planned: [], recorded: bounded,
            position: nil, size: CGSize(width: 290, height: 82), follow: false).recorded
    }
}

struct ATHLTHWorkoutShareButton: View {
    let payload: ATHLTHWorkoutSharePayload
    var prominent = false
    var requiredOwnerID: UUID? = nil
    @EnvironmentObject private var session: AppSessionStore
    @State private var showing = false

    private var canShare: Bool {
        guard let requiredOwnerID else { return true }
        return session.signedIn && session.profile.userID == requiredOwnerID
    }

    var body: some View {
        Button { if canShare { showing = true } } label: {
            if prominent {
                Label(ATHLTHLocalization.choose(english: "Share workout", norwegian: "Del økt"),
                      systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 14))
            } else {
                Image(systemName: "square.and.arrow.up")
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Share workout", norwegian: "Del økt"))
        .accessibilityIdentifier("athlth-share-workout-image")
        .disabled(!canShare)
        .sheet(isPresented: $showing) {
            if canShare { ATHLTHWorkoutShareComposer(payload: payload) }
        }
        .onChange(of: canShare) { _, authorized in
            if !authorized { showing = false }
        }
    }
}

enum ATHLTHWorkoutShareFormat: String, CaseIterable, Identifiable {
    case sticker, story, square
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sticker: ATHLTHLocalization.choose(english: "Transparent", norwegian: "Transparent")
        case .story: ATHLTHLocalization.choose(english: "Story image", norwegian: "Story-bilde")
        case .square: ATHLTHLocalization.choose(english: "Square", norwegian: "Kvadrat")
        }
    }
    var height: CGFloat { self == .story ? 640 : 360 }
    var scale: CGFloat { self == .sticker ? 4 : 3 }
}

enum ATHLTHWorkoutShareInk: String, CaseIterable, Identifiable {
    case light, midnight
    var id: String { rawValue }
    var title: String {
        self == .light ? ATHLTHLocalization.choose(english: "White", norwegian: "Hvit") : "Midnight Blue"
    }
    var color: Color { self == .light ? .white : Color(red: 0.10, green: 0.18, blue: 0.27) }

    /// Text in the color of a plain background cannot be read.
    func isReadable(on background: ATHLTHWorkoutShareBackground) -> Bool {
        switch background {
        case .ivory: return self == .midnight
        case .midnight: return self == .light
        case .transparent, .photo: return true
        }
    }
}

enum ATHLTHWorkoutShareBackground: String, CaseIterable, Identifiable {
    case transparent, photo, midnight, ivory
    var id: String { rawValue }
    var title: String {
        switch self {
        case .transparent: return ATHLTHLocalization.choose(english: "Transparent", norwegian: "Gjennomsiktig")
        case .photo: return ATHLTHLocalization.choose(english: "Your photo", norwegian: "Eget bilde")
        case .midnight: return "Midnight"
        case .ivory: return ATHLTHLocalization.choose(english: "Ivory", norwegian: "Krem")
        }
    }
    var gradient: LinearGradient {
        LinearGradient(colors: [color, self == .ivory
                ? Color(red: 0.86, green: 0.81, blue: 0.72) : Color(red: 0.15, green: 0.23, blue: 0.32)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var color: Color {
        self == .ivory ? Color(red: 0.95, green: 0.92, blue: 0.86) : Color(red: 0.07, green: 0.12, blue: 0.18)
    }
}

/// Exact official raster brand master, used as a mask for either ink color. The
/// white source background is removed; no redrawn icon or opaque logo tile.
/// The mask is made once: live image filters made every movement expensive.
@MainActor
enum ATHLTHShareBrandMask {
    static let image: UIImage? = {
        let side = 252
        guard let source = UIImage(named: "ATHLTHOfficialBrandMaster")?.cgImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let result = pixels.withUnsafeMutableBytes { bytes -> CGImage? in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let bounds = CGRect(x: 0, y: 0, width: side, height: side)
            context.interpolationQuality = .high
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            context.draw(source, in: bounds)
            for index in stride(from: 0, to: side * side * 4, by: 4) {
                let light = (0.2126 * Double(bytes[index]) + 0.7152 * Double(bytes[index + 1])
                    + 0.0722 * Double(bytes[index + 2])) / 255
                let alpha = min(max((0.5 - light) * 2 + 0.5, 0), 1)
                let value = UInt8((alpha * 255).rounded())
                for channel in 0..<4 { bytes[index + channel] = value }
            }
            return context.makeImage()
        }
        return result.map { UIImage(cgImage: $0).withRenderingMode(.alwaysTemplate) }
    }()
}

struct ATHLTHShareOfficialBrand: View {
    let ink: Color
    var body: some View {
        HStack(spacing: 7) {
            if let mark = ATHLTHShareBrandMask.image {
                Image(uiImage: mark).resizable().scaledToFit().frame(width: 42, height: 42)
            }
            Text("ATHLTH").font(.system(size: 15, weight: .semibold)).tracking(4)
        }
        .foregroundStyle(ink)
        .accessibilityLabel("ATHLTH")
    }
}

/// Normalized placement travels unchanged from preview to export.
struct ATHLTHWorkoutSharePlacement: Equatable {
    var x: CGFloat = 0.5
    var y: CGFloat = 1
    var scale: CGFloat = 1
    var rotation: Double = 0

    var normalized: Self {
        .init(x: min(max(x.isFinite ? x : 0.5, 0), 1),
              y: min(max(y.isFinite ? y : 1, 0), 1),
              scale: min(max(scale.isFinite ? scale : 1, 0.45), 1),
              rotation: min(max(rotation.isFinite ? rotation : 0, -20), 20))
    }

    func fitted(canvasHeight: CGFloat, contentHeight: CGFloat, story: Bool) -> Self {
        var result = normalized
        let available = canvasHeight - (story ? 96 : 24)
        let bounds = rotatedBounds(contentHeight: contentHeight, degrees: result.rotation)
        result.scale = min(result.scale, available / max(bounds.height, 1), 336 / max(bounds.width, 1))
        return result
    }

    /// Convert screen movement using the actual fitted canvas, including
    /// the same limits used by export. Never drift between preview and PNG.
    func translated(by delta: CGSize, canvasHeight: CGFloat, contentHeight: CGFloat, story: Bool) -> Self {
        let fitted = fitted(canvasHeight: canvasHeight, contentHeight: contentHeight, story: story)
        let bounds = rotatedBounds(contentHeight: contentHeight, degrees: fitted.rotation)
        let spanX = max(0, 336 - bounds.width * fitted.scale)
        let spanY = max(0, canvasHeight - (story ? 96 : 24) - bounds.height * fitted.scale)
        var next = normalized
        if spanX > 0 { next.x += delta.width / spanX }
        if spanY > 0 { next.y += delta.height / spanY }
        return next.normalized
    }

    func rotatedBounds(contentHeight: CGFloat, degrees: Double) -> CGSize {
        let radians = degrees * .pi / 180
        let c = CGFloat(abs(cos(radians))), t = CGFloat(abs(sin(radians)))
        return CGSize(width: 326 * c + contentHeight * t, height: 326 * t + contentHeight * c)
    }

    func center(canvasHeight: CGFloat, contentHeight: CGFloat, story: Bool) -> CGPoint {
        let value = fitted(canvasHeight: canvasHeight, contentHeight: contentHeight, story: story)
        let bounds = rotatedBounds(contentHeight: contentHeight, degrees: value.rotation)
        let halfWidth = bounds.width * value.scale / 2
        let halfHeight = bounds.height * value.scale / 2
        let top: CGFloat = story ? 42 : 12
        let bottom: CGFloat = story ? 54 : 12
        let xMin = halfWidth + 12, xMax = max(xMin, 360 - halfWidth - 12)
        let yMin = halfHeight + top, yMax = max(yMin, canvasHeight - halfHeight - bottom)
        return CGPoint(x: xMin + (xMax - xMin) * value.x, y: yMin + (yMax - yMin) * value.y)
    }
}

/// The text part of the image. Compared by value, so moving it does not lay
/// out the text, route and logo again for every step of the finger.
private struct ATHLTHWorkoutShareStatistics: View, Equatable {
    let payload: ATHLTHWorkoutSharePayload
    let fields: [ATHLTHWorkoutSharePayload.Field]
    let contextFields: [ATHLTHWorkoutSharePayload.Field]
    let ink: ATHLTHWorkoutShareInk
    let route: [CGPoint]
    let muscleImage: UIImage?
    let shadowed: Bool

    static let columns = 3

    static func height(fieldCount: Int, muscle: Bool, route: Bool, contextCount: Int) -> CGFloat {
        let rows = (max(0, fieldCount - 1) + columns - 1) / columns
        return 60 + (fieldCount > 0 ? 80 : 0) + CGFloat(rows) * 54 + (muscle ? 94 : 0) +
            (route ? 90 : 0) + CGFloat(contextCount) * 42
    }

    var height: CGFloat {
        Self.height(fieldCount: fields.count, muscle: muscleImage != nil,
                    route: route.count >= 2, contextCount: contextFields.count)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.payload == rhs.payload && lhs.fields == rhs.fields && lhs.contextFields == rhs.contextFields &&
            lhs.ink == rhs.ink && lhs.route == rhs.route && lhs.muscleImage === rhs.muscleImage &&
            lhs.shadowed == rhs.shadowed
    }

    var body: some View {
        let rest = Array(fields.dropFirst())
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHShareOfficialBrand(ink: ink.color).frame(height: 36, alignment: .leading)
            Text(payload.title.uppercased())
                .font(.system(size: 12, weight: .semibold)).tracking(2)
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(height: 16, alignment: .leading)
            if route.count >= 2 {
                Path { path in
                    path.addLines(route)
                }
                .stroke(ink.color, style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
                .frame(width: 290, height: 82)
                .accessibilityHidden(true)
            }
            if let lead = fields.first {
                VStack(alignment: .leading, spacing: 0) {
                    Text(payload.text(lead))
                        .font(.system(size: 50, weight: .semibold))
                        .monospacedDigit().tracking(-1).lineLimit(1).minimumScaleFactor(0.5)
                        .frame(height: 56, alignment: .leading)
                    Text(lead.title).font(.system(size: 12, weight: .medium)).opacity(0.8)
                        .frame(height: 16)
                }
            }
            ForEach(0..<((rest.count + Self.columns - 1) / Self.columns), id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<Self.columns, id: \.self) { column in
                        let index = row * Self.columns + column
                        if index < rest.count { metric(rest[index]) }
                        else { Color.clear.frame(maxWidth: .infinity) }
                    }
                }
                .frame(height: 46)
            }
            ForEach(contextFields) { field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.title).font(.system(size: 11, weight: .medium)).opacity(0.8)
                    Text(payload.text(field)).font(.system(size: 14, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.62)
                }.frame(height: 34, alignment: .leading)
            }
            if let muscleImage {
                Image(uiImage: muscleImage).resizable().scaledToFit()
                    .frame(width: 124, height: 86)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 310, height: height, alignment: .topLeading)
        .foregroundStyle(ink.color)
        .padding(8)
        .shadow(color: shadowed ? (ink == .light ? Color.black : .white).opacity(0.45) : .clear, radius: 5)
    }

    private func metric(_ field: ATHLTHWorkoutSharePayload.Field) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(payload.text(field))
                .font(.system(size: 21, weight: .semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
            Text(field.title).font(.system(size: 11, weight: .medium)).opacity(0.8)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ATHLTHWorkoutShareBackdrop: View, Equatable {
    let background: ATHLTHWorkoutShareBackground
    let ink: ATHLTHWorkoutShareInk
    let photo: UIImage?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.background == rhs.background && lhs.ink == rhs.ink && lhs.photo === rhs.photo
    }

    var body: some View {
        switch background {
        case .transparent:
            Color.clear
        case .midnight, .ivory:
            background.gradient
        case .photo:
            ZStack {
                ATHLTHWorkoutShareBackground.midnight.color
                if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                // Keeps the text readable without a box around it.
                let tone: Color = ink == .light ? .black : .white
                LinearGradient(colors: [tone.opacity(0.30), tone.opacity(0.12), tone.opacity(0.48)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

private struct ATHLTHWorkoutShareCanvas: View {
    let payload: ATHLTHWorkoutSharePayload
    let selected: Set<ATHLTHWorkoutSharePayload.Field>
    let format: ATHLTHWorkoutShareFormat
    let ink: ATHLTHWorkoutShareInk
    let photo: UIImage?
    var placement = ATHLTHWorkoutSharePlacement()
    var muscleImage: UIImage? = nil
    var background: ATHLTHWorkoutShareBackground = .transparent
    var includeRoute = true
    var showFullRoute = false

    var statistics: ATHLTHWorkoutShareStatistics {
        let available = selected.filter { payload.metrics[$0] != nil }
        return ATHLTHWorkoutShareStatistics(
            payload: payload,
            fields: ATHLTHWorkoutSharePayload.ordered(available),
            contextFields: ATHLTHWorkoutSharePayload.Field.allCases.filter { $0.isContext && available.contains($0) },
            ink: ink.isReadable(on: background) ? ink : (ink == .light ? .midnight : .light),
            route: includeRoute ? (showFullRoute && !payload.fullRouteTrace.isEmpty ? payload.fullRouteTrace : payload.routeTrace) : [],
            muscleImage: muscleImage,
            shadowed: background == .photo
        )
    }

    var body: some View {
        let statistics = self.statistics
        let height = format == .sticker ? statistics.height + 20 : format.height
        let content = statistics.height + 16
        ZStack {
            if format != .sticker {
                ATHLTHWorkoutShareBackdrop(background: background, ink: statistics.ink, photo: photo)
                    .equatable()
                    .frame(width: 360, height: height)
                    .clipped()
                statistics
                    .equatable()
                    .scaleEffect(placement.fitted(canvasHeight: height, contentHeight: content, story: format == .story).scale)
                    .rotationEffect(.degrees(placement.normalized.rotation))
                    .position(placement.center(canvasHeight: height, contentHeight: content, story: format == .story))
            } else {
                statistics
                    .equatable()
                    .frame(width: 330, height: height)
            }
        }
        .frame(width: format == .sticker ? 330 : 360, height: height)
        .clipped()
    }
}

@MainActor
enum ATHLTHShareMusclePreview {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    static func image(groups: [String]) -> UIImage? {
        let normalized = Set(groups.filter { !$0.isEmpty }).sorted().prefix(8)
        guard !normalized.isEmpty else { return nil }
        let key = normalized.joined(separator: "|") as NSString
        if let cached = cache.object(forKey: key) { return cached }
        var scores: [StrengthMuscleRegion: Double] = [:]
        for group in normalized {
            for region in StrengthMuscleResolver.regions(for: group) { scores[region, default: 0] += 1 }
        }
        guard !scores.isEmpty else { return nil }
        let profile = StrengthMuscleProfile(activations: scores.map {
            StrengthMuscleActivation(region: $0.key, score: $0.value)
        })
        let tints = Dictionary(uniqueKeysWithValues: scores.keys.map {
            ($0, ATHLTHStrengthFocusTint.color(for: profile.intensity(for: $0)))
        })
        let renderer = ImageRenderer(content:
            StrengthMuscleMapView(profile: profile, compact: true, style: .activation,
                presentation: .home, activationTint: Color(red: 0.82, green: 0.44, blue: 0.22),
                regionTints: tints, warmIvoryBase: true)
                .frame(width: 150, height: 120)
                .environment(\.colorScheme, .light))
        renderer.scale = 2
        guard let image = renderer.uiImage else { return nil }
        cache.setObject(image, forKey: key, cost: 300 * 240 * 4)
        return image
    }
}

@MainActor
enum ATHLTHWorkoutShareRenderer {
    /// Rendering needs the main thread; encoding the PNG does not.
    static func image(payload: ATHLTHWorkoutSharePayload,
                      selected: Set<ATHLTHWorkoutSharePayload.Field>,
                      format: ATHLTHWorkoutShareFormat, ink: ATHLTHWorkoutShareInk,
                      photo: UIImage? = nil, placement: ATHLTHWorkoutSharePlacement = .init(),
                      muscleImage: UIImage? = nil,
                      background: ATHLTHWorkoutShareBackground = .transparent,
                      includeRoute: Bool = true, showFullRoute: Bool = false) -> UIImage? {
        let renderer = ImageRenderer(content:
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo,
                placement: placement, muscleImage: muscleImage, background: background,
                includeRoute: includeRoute, showFullRoute: showFullRoute)
                .environment(\.dynamicTypeSize, .large)
                .environment(\.colorScheme, .light))
        renderer.scale = format.scale
        renderer.isOpaque = format != .sticker && background != .transparent
        return renderer.uiImage
    }

    static func png(payload: ATHLTHWorkoutSharePayload,
                    selected: Set<ATHLTHWorkoutSharePayload.Field>,
                    format: ATHLTHWorkoutShareFormat, ink: ATHLTHWorkoutShareInk,
                    background: ATHLTHWorkoutShareBackground = .transparent) -> Data? {
        image(payload: payload, selected: selected, format: format, ink: ink, background: background)?.pngData()
    }
}

/// IDs are public application identifiers, not secrets or access tokens.
enum ATHLTHStoryPlatform: String, CaseIterable {
    case instagram, snapchat, facebook

    var appName: String {
        switch self {
        case .instagram: return "Instagram"
        case .snapchat: return "Snapchat"
        case .facebook: return "Facebook"
        }
    }
    /// Instagram and Facebook stories use the same Meta application ID.
    var configurationKey: String {
        self == .snapchat ? "ATHLTHSnapClientID" : "ATHLTHInstagramAppID"
    }

    func validatedID(_ value: String?) -> String? {
        guard let id = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty, id.count <= 128 else { return nil }
        if self != .snapchat {
            return id.allSatisfy { $0.isASCII && $0.isNumber } && id.count >= 5 ? id : nil
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard id.count >= 8, id.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return id
    }

    var configuredID: String? {
        validatedID(Bundle.main.object(forInfoDictionaryKey: configurationKey) as? String)
    }
}

/// Transport is separate from rendering and account state. Only a user-tapped
/// export of the currently selected image is handed off. No login, Graph API,
/// tracking identifiers, caption, route or raw health samples are transmitted.
struct ATHLTHStoryTransfer {
    let platform: ATHLTHStoryPlatform
    let clientID: String
    let format: ATHLTHWorkoutShareFormat
    let png: Data
    var stickerWidth: Int = 200
    var stickerHeight: Int = 120
    var ink: ATHLTHWorkoutShareInk = .light

    var isValid: Bool {
        platform.validatedID(clientID) == clientID && !png.isEmpty &&
            (format == .story || format == .sticker) &&
            !(platform == .snapchat && format == .sticker && png.count > 1_000_000)
    }

    var pasteboardItem: [String: Any] {
        guard isValid else { return [:] }
        switch platform {
        case .instagram:
            if format == .story {
                return ["com.instagram.sharedSticker.backgroundImage": png]
            }
            let color = ink == .light ? "#152638" : "#F2EBDE"
            return ["com.instagram.sharedSticker.stickerImage": png,
                    "com.instagram.sharedSticker.backgroundTopColor": color,
                    "com.instagram.sharedSticker.backgroundBottomColor": color]
        case .facebook:
            var item: [String: Any] = ["com.facebook.sharedSticker.appID": clientID]
            if format == .story {
                item["com.facebook.sharedSticker.backgroundImage"] = png
            } else {
                let color = ink == .light ? "#152638" : "#F2EBDE"
                item["com.facebook.sharedSticker.stickerImage"] = png
                item["com.facebook.sharedSticker.backgroundTopColor"] = color
                item["com.facebook.sharedSticker.backgroundBottomColor"] = color
            }
            return item
        case .snapchat:
            var item: [String: Any] = ["com.snapchat.creativekit.clientID": clientID]
            if format == .story {
                item["com.snapchat.creativekit.backgroundImage"] = png
            } else {
                item["com.snapchat.creativekit.stickerImage"] = png
                let stickerMetadata: [String: Any] = ["posX": 0.5, "posY": 0.5, "rotation": 0,
                                                      "widthDp": stickerWidth, "heightDp": stickerHeight]
                item["com.snapchat.creativekit.payloadMetadata"] = ["stickerMetadata": stickerMetadata]
            }
            return item
        }
    }

    func destinationURL(changeCount: Int = 0) -> URL? {
        guard isValid else { return nil }
        switch platform {
        case .instagram:
            var components = URLComponents(string: "instagram-stories://share")
            components?.queryItems = [URLQueryItem(name: "source_application", value: clientID)]
            return components?.url
        case .facebook:
            return URL(string: "facebook-stories://share")
        case .snapchat:
            let resource = format == .story ? "preview" : "camera"
            var components = URLComponents(string: "snapchat://creativekit/\(resource)/1")
            components?.queryItems = [
                URLQueryItem(name: "checkcount", value: String(changeCount)),
                URLQueryItem(name: "clientId", value: clientID),
                URLQueryItem(name: "appDisplayName", value: "ATHLTH")
            ]
            return components?.url
        }
    }

    /// Snap accepts one static sticker under 1 MB. Keep alpha when reducing
    /// larger stickers; never substitute a flattened JPEG for a transparent PNG.
    @MainActor static func snapStickerPNG(_ data: Data) -> Data? {
        guard let source = UIImage(data: data), source.size.width > 0, source.size.height > 0 else { return nil }
        if data.count <= 1_000_000 { return data }
        var size = source.size
        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = 1
        rendererFormat.opaque = false
        for _ in 0..<7 {
            size = CGSize(width: max(1, floor(size.width * 0.73)), height: max(1, floor(size.height * 0.73)))
            let renderer = UIGraphicsImageRenderer(size: size, format: rendererFormat)
            let result = renderer.pngData { _ in source.draw(in: CGRect(origin: .zero, size: size)) }
            if result.count <= 1_000_000 { return result }
        }
        return nil
    }
}

private struct ATHLTHWorkoutShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Give iOS a real image rather than a generic temporary file URL. Social
/// share extensions frequently advertise image support but not file support.
/// The image is decoded from the PNG, so Save Image keeps a clear background.
struct ATHLTHWorkoutPNGActivitySheet: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ATHLTHWorkoutShareComposer: View {
    let payload: ATHLTHWorkoutSharePayload
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var session: AppSessionStore

    /// The full photo is only needed in the finished image.
    private struct Photo: Sendable {
        let full: UIImage
        let preview: UIImage
    }

    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var background: ATHLTHWorkoutShareBackground = .transparent
    @State private var selected: Set<ATHLTHWorkoutSharePayload.Field> = []
    @State private var initialized = false
    @State private var showingPhotoPicker = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var photo: Photo?
    @State private var photoLoading = false
    @State private var muscleImage: UIImage?
    @State private var includeRoute = true
    @State private var showFullRoute = false
    @State private var placement = Self.startPlacement
    @State private var exported: ATHLTHWorkoutShareImage?
    @State private var notice: String?
    /// "other" or a platform, while its image is being made.
    @State private var working: String?
    @AppStorage("athlth.share.ink") private var savedInk = ATHLTHWorkoutShareInk.light.rawValue

    private static let startPlacement = ATHLTHWorkoutSharePlacement(x: 0.5, y: 0.78, scale: 0.94)
    private static let maximumFields = 8

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var busy: Bool { working != nil || photoLoading || exported != nil || !initialized }

    var body: some View {
        NavigationStack {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView {
                        VStack(spacing: 18) {
                            preview.frame(height: 400)
                            optionsCard
                        }
                        .padding(16)
                    }
                } else {
                    // Everything fits on one page, so nothing scrolls while
                    // the text is being moved.
                    VStack(spacing: 16) {
                        preview.frame(maxHeight: .infinity)
                        optionsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                }
            }
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { destinations }
            .navigationTitle(tr("Share workout", "Del økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
            .onAppear {
                guard !initialized else { return }
                selected = payload.defaultFields
                ink = ATHLTHWorkoutShareInk(rawValue: savedInk) ?? .light
                initialized = true
            }
            .photosPicker(isPresented: $showingPhotoPicker, selection: $photoSelection, matching: .images)
            .task(id: photoSelection) { await loadPhoto() }
            .sheet(item: $exported) { export in
                ATHLTHWorkoutPNGActivitySheet(image: export.image)
            }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) { notice = nil }
            }
            .onChange(of: session.profile.userID) { _, _ in exported = nil; photo = nil; dismiss() }
            .onChange(of: session.signedIn) { _, signedIn in
                if !signedIn { exported = nil; photo = nil; dismiss() }
            }
        }
        .presentationDetents([.large])
        // Dragging the text down must not close the page.
        .interactiveDismissDisabled()
    }

    // MARK: Preview

    private func canvas(_ format: ATHLTHWorkoutShareFormat = .story) -> ATHLTHWorkoutShareCanvas {
        ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink,
            photo: photo?.preview, placement: placement, muscleImage: muscleImage, background: background,
            includeRoute: includeRoute, showFullRoute: showFullRoute)
    }

    private var preview: some View {
        ATHLTHWorkoutSharePreview(canvas: canvas(), start: Self.startPlacement, loading: photoLoading, placement: $placement)
    }

    // MARK: Choices

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                rowTitle(tr("Text color", "Skriftfarge"))
                Spacer(minLength: 4)
                ForEach(ATHLTHWorkoutShareInk.allCases) { inkButton($0) }
            }
            .padding(.vertical, 10)
            separator
            VStack(alignment: .leading, spacing: 10) {
                rowTitle(tr("Background", "Bakgrunn"))
                HStack(alignment: .top, spacing: 10) {
                    ForEach([ATHLTHWorkoutShareBackground.transparent, .midnight, .ivory, .photo]) { backgroundTile($0) }
                }
            }
            .padding(.vertical, 12)
            separator
            statisticsMenu
        }
        .padding(.horizontal, 16)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8).allowsHitTesting(false)
        }
    }

    private var separator: some View {
        Rectangle().fill(ATHLTHPlanDesign.outline.opacity(0.7)).frame(height: 0.7)
    }

    private func rowTitle(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .lineLimit(1)
    }

    private func inkButton(_ option: ATHLTHWorkoutShareInk) -> some View {
        let available = option.isReadable(on: background)
        let active = ink == option
        return Button {
            ink = option
            savedInk = option.rawValue
        } label: {
            HStack(spacing: 6) {
                Circle().fill(option.color)
                    .overlay { Circle().strokeBorder(ATHLTHPlanDesign.ink.opacity(0.22), lineWidth: 0.8) }
                    .frame(width: 18, height: 18)
                Text(option.title)
                    .font(.footnote.weight(active ? .semibold : .medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 36)
            .background(active ? ATHLTHPlanDesign.selectedSurface : .clear, in: Capsule())
            .overlay {
                Capsule().strokeBorder(active ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.outline,
                                       lineWidth: active ? 1.4 : 0.8)
            }
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.35)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    private func backgroundTile(_ option: ATHLTHWorkoutShareBackground) -> some View {
        let active = background == option
        return Button { choose(option) } label: {
            VStack(spacing: 6) {
                ZStack {
                    switch option {
                    case .transparent:
                        ATHLTHWorkoutSharePreviewMat(lightInk: true, side: 9).equatable()
                    case .midnight, .ivory:
                        option.gradient
                    case .photo:
                        if let photo {
                            Color.clear.overlay { Image(uiImage: photo.preview).resizable().scaledToFill() }
                        } else {
                            ATHLTHPlanDesign.selectedSurface
                        }
                        if photoLoading {
                            ProgressView()
                        } else if photo == nil {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 21, weight: .medium))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        } else if active {
                            // Tapping the chosen photo picks another one.
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
                }
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(active ? ATHLTHPlanDesign.accentInk : .clear, lineWidth: 2)
                }
                Text(option.title)
                    .font(.caption.weight(active ? .semibold : .medium))
                    .foregroundStyle(active ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(option == .photo && photoLoading)
        .accessibilityLabel(option == .photo ? tr("Choose your photo", "Velg eget bilde") : option.title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier("athlth-share-background-" + option.rawValue)
    }

    private func choose(_ option: ATHLTHWorkoutShareBackground) {
        if option == .photo && (photo == nil || background == .photo) {
            showingPhotoPicker = true
            return
        }
        background = option
        if !ink.isReadable(on: option) { ink = ink == .light ? .midnight : .light }
    }

    // MARK: Numbers

    private func fieldBinding(_ field: ATHLTHWorkoutSharePayload.Field) -> Binding<Bool> {
        Binding(get: { selected.contains(field) }, set: { isOn in
            if !isOn { selected.remove(field) }
            else if selected.count < Self.maximumFields { selected.insert(field) }
        })
    }

    @ViewBuilder
    private func fieldToggles(_ fields: [ATHLTHWorkoutSharePayload.Field]) -> some View {
        ForEach(fields) { field in
            Toggle(isOn: fieldBinding(field)) {
                Text(field.title)
                Text(payload.text(field))
            }
            .disabled(!selected.contains(field) && selected.count >= Self.maximumFields)
        }
    }

    private var statisticsMenu: some View {
        let fields = ATHLTHWorkoutSharePayload.Field.allCases.filter { payload.metrics[$0] != nil }
        let personal = fields.filter { $0.isOptionalHealthData || $0.isContext }
        return Menu {
            Section(tr("Numbers", "Nøkkeltall")) {
                fieldToggles(fields.filter { !$0.isOptionalHealthData && !$0.isContext })
            }
            if !personal.isEmpty {
                Section(tr("Personal, only if you want", "Personlig, bare hvis du vil")) { fieldToggles(personal) }
            }
            if !payload.routeTrace.isEmpty || !payload.fullRouteTrace.isEmpty || !payload.muscleGroups.isEmpty {
                Section(tr("Drawings", "Tegninger")) {
                    if !payload.routeTrace.isEmpty || !payload.fullRouteTrace.isEmpty {
                        Toggle(tr("Route line", "Rutestrek"), isOn: $includeRoute)
                    }
                    if includeRoute && !payload.fullRouteTrace.isEmpty {
                        Toggle(isOn: $showFullRoute) {
                            Text(tr("Include start and finish", "Ta med start og mål"))
                            Text(tr("Can reveal where you live", "Kan røpe hvor du bor"))
                        }
                    }
                    if !payload.muscleGroups.isEmpty {
                        Toggle(tr("Muscle groups", "Muskelgrupper"), isOn: Binding(
                            get: { muscleImage != nil },
                            set: { muscleImage = $0 ? ATHLTHShareMusclePreview.image(groups: payload.muscleGroups) : nil }))
                    }
                }
            }
            if selected != payload.defaultFields {
                Button(tr("Use standard selection", "Bruk standardvalg"), systemImage: "arrow.counterclockwise") {
                    selected = payload.defaultFields
                }
            }
        } label: {
            HStack(spacing: 8) {
                rowTitle(tr("Statistics and numbers", "Statistikk og nøkkeltall"))
                Spacer(minLength: 6)
                Text(tr("\(selected.count) chosen", "\(selected.count) valgt"))
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .menuActionDismissBehavior(.disabled)
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-share-statistics")
    }

    // MARK: Destinations

    private var destinations: some View {
        HStack(alignment: .top, spacing: 8) {
            destinationButton("Instagram", id: ATHLTHStoryPlatform.instagram.rawValue,
                              fill: Color(red: 0.84, green: 0.16, blue: 0.46)) {
                Image("ShareInstagram").resizable().scaledToFit().frame(width: 25, height: 25).foregroundStyle(.white)
            } action: { shareDirectly(to: .instagram) }
            destinationButton("Snapchat", id: ATHLTHStoryPlatform.snapchat.rawValue,
                              fill: Color(red: 1, green: 0.99, blue: 0)) {
                Image("ShareSnapchat").resizable().scaledToFit().frame(width: 29, height: 29).foregroundStyle(.black)
            } action: { shareDirectly(to: .snapchat) }
            destinationButton("Facebook", id: ATHLTHStoryPlatform.facebook.rawValue,
                              fill: Color(red: 0.03, green: 0.40, blue: 1)) {
                Image("ShareFacebook").resizable().scaledToFit().frame(width: 29, height: 29).foregroundStyle(.white)
            } action: { shareDirectly(to: .facebook) }
            destinationButton(tr("More", "Mer"), id: "other", fill: ATHLTHWorkoutShareInk.midnight.color) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            } action: { shareElsewhere() }
            .accessibilityHint(tr("Save the image, copy it or choose another app", "Lagre bildet, kopier det eller velg en annen app"))
        }
        .disabled(busy)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { separator }
    }

    private func destinationButton<Mark: View>(_ title: String, id: String, fill: Color,
                                               @ViewBuilder mark: () -> Mark,
                                               action: @escaping () -> Void) -> some View {
        let icon = mark()
        return Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(fill)
                    if working == id { ProgressView().tint(id == ATHLTHStoryPlatform.snapchat.rawValue ? .black : .white) }
                    else { icon.accessibilityHidden(true) }
                }
                .frame(width: 52, height: 52)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-share-to-" + id)
    }

    // MARK: Export

    private func renderedImage() -> UIImage? {
        ATHLTHWorkoutShareRenderer.image(payload: payload, selected: selected, format: .story, ink: ink,
            photo: photo?.full, placement: placement, muscleImage: muscleImage, background: background,
            includeRoute: includeRoute, showFullRoute: showFullRoute)
    }

    private func encoded(_ image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) { image.pngData() }.value
    }

    private func start(_ id: String, _ work: @escaping @MainActor () async -> Void) {
        guard !busy, session.signedIn else { return }
        working = id
        Task { @MainActor in
            // Let the button show that it is working before the image is made.
            await Task.yield()
            await work()
            working = nil
        }
    }

    private func shareElsewhere() {
        start("other") { await presentShareSheet() }
    }

    @MainActor private func presentShareSheet() async {
        let owner = session.profile.userID
        guard let rendered = renderedImage(), let data = await encoded(rendered), let image = UIImage(data: data) else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet.")
            return
        }
        guard session.signedIn, session.profile.userID == owner else { return }
        exported = .init(image: image)
    }

    /// Launch the platform's editor, not a posting API. Only the platform
    /// can confirm import and the athlete explicitly publishes in its UI.
    private func shareDirectly(to platform: ATHLTHStoryPlatform) {
        start(platform.rawValue) { await openStory(in: platform) }
    }

    @MainActor private func openStory(in platform: ATHLTHStoryPlatform) async {
        guard let id = platform.configuredID else { await presentShareSheet(); return }
        let owner = session.profile.userID
        let format: ATHLTHWorkoutShareFormat = background == .transparent ? .sticker : .story
        let failure = tr("Could not create image.", "Kunne ikke lage bildet.")
        guard let rendered = renderedImage() else { notice = failure; return }
        // Social editors position overlays themselves. Trim transparent canvas around the
        // already rotated content, while the normal PNG retains exact canvas placement.
        guard var data = await encoded(format == .sticker ? croppedOverlay(rendered) ?? rendered : rendered) else {
            notice = failure
            return
        }
        var width = 200, height = 120
        if platform == .snapchat && format == .sticker {
            guard let smaller = ATHLTHStoryTransfer.snapStickerPNG(data), let image = UIImage(data: smaller) else {
                notice = tr("The image is too large for Snapchat. Choose More instead.", "Bildet er for stort for Snapchat. Velg Mer i stedet.")
                return
            }
            data = smaller
            let longest = max(image.size.width, image.size.height)
            width = max(1, Int((image.size.width / longest * 240).rounded()))
            height = max(1, Int((image.size.height / longest * 240).rounded()))
        }

        let transfer = ATHLTHStoryTransfer(platform: platform, clientID: id, format: format,
            png: data, stickerWidth: width, stickerHeight: height, ink: ink)
        let unavailable = tr("Could not open \(platform.appName). Check that the app is installed, or choose More.",
                             "Kunne ikke åpne \(platform.appName). Sjekk at appen er installert, eller velg Mer.")
        guard let initialURL = transfer.destinationURL(), UIApplication.shared.canOpenURL(initialURL) else {
            notice = unavailable
            return
        }
        guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
        let pasteboard = UIPasteboard.general
        pasteboard.setItems([transfer.pasteboardItem], options: [.localOnly: true,
            .expirationDate: Date().addingTimeInterval(5 * 60)])
        let changeCount = pasteboard.changeCount
        var opened = false
        if let url = transfer.destinationURL(changeCount: changeCount) {
            opened = await UIApplication.shared.open(url)
        }
        if !opened {
            // Don't erase something copied by the user or another app while
            // the OS was resolving the share destination.
            if pasteboard.changeCount == changeCount { pasteboard.setItems([], options: [:]) }
            if session.signedIn, session.profile.userID == owner { notice = unavailable }
        }
    }

    private func croppedOverlay(_ rendered: UIImage) -> UIImage? {
        guard let image = rendered.cgImage else { return nil }
        let canvasHeight = ATHLTHWorkoutShareFormat.story.height
        let height = canvas().statistics.height + 16
        let fitted = placement.fitted(canvasHeight: canvasHeight, contentHeight: height, story: true)
        let center = placement.center(canvasHeight: canvasHeight, contentHeight: height, story: true)
        let bounds = placement.rotatedBounds(contentHeight: height, degrees: fitted.rotation)
        let sx = CGFloat(image.width) / 360, sy = CGFloat(image.height) / canvasHeight
        let width = bounds.width * fitted.scale + 12
        let cropHeight = bounds.height * fitted.scale + 12
        let proposed = CGRect(x: (center.x - width / 2) * sx, y: (center.y - cropHeight / 2) * sy,
                              width: width * sx, height: cropHeight * sy).integral
        let region = proposed.intersection(CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height)))
        guard !region.isEmpty, let cropped = image.cropping(to: region) else { return nil }
        return UIImage(cgImage: cropped)
    }

    // MARK: Photo

    private nonisolated static func decode(_ data: Data) -> Photo? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        func image(_ pixels: Int) -> UIImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
            ] as CFDictionary).map { UIImage(cgImage: $0) }
        }
        guard let full = image(1920), let preview = image(1100) else { return nil }
        return Photo(full: full, preview: preview)
    }

    @MainActor private func loadPhoto() async {
        guard let item = photoSelection else { photoLoading = false; return }
        photoLoading = true
        defer { if photoSelection == item { photoLoading = false } }
        let data = try? await item.loadTransferable(type: Data.self)
        guard !Task.isCancelled, photoSelection == item else { return }
        // Large camera photos take a moment to decode; never on the main thread.
        var decoded: Photo?
        if let data {
            decoded = await Task.detached(priority: .userInitiated) { Self.decode(data) }.value
        }
        guard !Task.isCancelled, photoSelection == item else { return }
        guard let decoded else {
            notice = tr("Could not load photo.", "Kunne ikke hente bildet.")
            return
        }
        photo = decoded
        background = .photo
    }
}

/// Owns the finger movement, so only the image is updated while the text is
/// moved. The rest of the page waits until the finger is lifted.
private struct ATHLTHWorkoutSharePreview: View {
    let canvas: ATHLTHWorkoutShareCanvas
    let start: ATHLTHWorkoutSharePlacement
    let loading: Bool
    @Binding var placement: ATHLTHWorkoutSharePlacement
    @GestureState private var drag: CGSize = .zero
    @GestureState private var magnification: CGFloat = 1
    @GestureState private var rotation: Angle = .zero

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    private func moved(by translation: CGSize, factor: CGFloat, from value: ATHLTHWorkoutSharePlacement) -> ATHLTHWorkoutSharePlacement {
        value.translated(by: CGSize(width: translation.width / max(factor, 0.001), height: translation.height / max(factor, 0.001)),
                         canvasHeight: canvas.format.height, contentHeight: canvas.statistics.height + 16, story: true)
    }

    var body: some View {
        GeometryReader { geometry in
            let factor = max(0.01, min(geometry.size.width / 360, geometry.size.height / canvas.format.height))
            let size = CGSize(width: 360 * factor, height: canvas.format.height * factor)
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            image(factor: factor)
                .scaleEffect(factor)
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay { shape.strokeBorder(ATHLTHPlanDesign.ink.opacity(0.08), lineWidth: 0.8).allowsHitTesting(false) }
                .background { shape.fill(ATHLTHPlanDesign.surface).shadow(color: .black.opacity(0.14), radius: 16, y: 8) }
                .overlay { if loading { ProgressView().controlSize(.large).tint(.white) } }
                .overlay(alignment: .top) { hint }
                .contentShape(shape)
                .gesture(DragGesture(minimumDistance: 4)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in placement = moved(by: value.translation, factor: factor, from: placement) })
                .simultaneousGesture(MagnifyGesture()
                    .updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { value in placement.scale *= value.magnification; placement = placement.normalized })
                .simultaneousGesture(RotateGesture()
                    .updating($rotation) { value, state, _ in state = value.rotation }
                    .onEnded { value in placement.rotation += value.rotation.degrees; placement = placement.normalized })
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .frame(minHeight: 200)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Image preview", "Forhåndsvisning av bildet"))
        .accessibilityAction(named: tr("Text at the top", "Tekst øverst")) { placement.y = 0 }
        .accessibilityAction(named: tr("Text in the middle", "Tekst i midten")) { placement.y = 0.5 }
        .accessibilityAction(named: tr("Text at the bottom", "Tekst nederst")) { placement.y = 1 }
    }

    private func image(factor: CGFloat) -> some View {
        let scaled = ATHLTHWorkoutSharePlacement(x: placement.x, y: placement.y, scale: placement.scale * magnification,
                                                 rotation: placement.rotation + rotation.degrees).normalized
        var live = canvas
        live.placement = moved(by: drag, factor: factor, from: scaled)
        return live
            .environment(\.dynamicTypeSize, .large)
            .background {
                if canvas.background == .transparent {
                    ATHLTHWorkoutSharePreviewMat(lightInk: canvas.ink == .light).equatable()
                }
            }
    }

    /// Explains the gesture until it has been used, then offers a way back.
    @ViewBuilder private var hint: some View {
        let used = placement != start
        Button { withAnimation(.easeOut(duration: 0.2)) { placement = start } } label: {
            Label(used ? tr("Reset position", "Nullstill plassering") : tr("Drag to move, pinch to resize", "Dra for å flytte, klyp for størrelse"),
                  systemImage: used ? "arrow.counterclockwise" : "hand.draw")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 11)
                .frame(minHeight: 28)
                .background(Color.black.opacity(0.42), in: Capsule())
                .padding(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(used)
        .opacity(drag == .zero && magnification == 1 ? 1 : 0)
    }
}

private struct ATHLTHWorkoutSharePreviewMat: View, Equatable {
    let lightInk: Bool
    var side: CGFloat = 12

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.lightInk == rhs.lightInk && lhs.side == rhs.side
    }

    var body: some View {
        Canvas { context, size in
            let base = lightInk ? Color(red: 0.24, green: 0.29, blue: 0.35) : Color(red: 0.93, green: 0.92, blue: 0.90)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            var squares = Path()
            for row in 0..<Int(ceil(size.height / side)) {
                for column in 0..<Int(ceil(size.width / side)) where (row + column).isMultiple(of: 2) {
                    squares.addRect(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                }
            }
            context.fill(squares, with: .color(lightInk ? .white.opacity(0.06) : .black.opacity(0.045)))
        }.accessibilityHidden(true)
    }
}
