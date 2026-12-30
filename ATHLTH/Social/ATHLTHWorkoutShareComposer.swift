import SwiftUI
import CoreLocation
import UIKit
import PhotosUI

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
    /// Positions are used on the phone to draw the image. They are never
    /// written to the image, the message or its metadata.
    let route: ATHLTHShareRoute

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
        route = ATHLTHShareRoute(published: publishedRoute)
    }

    init(workout: SocialPublishableWorkout, averageHeartRate: Double? = nil, completedSets: Int? = nil,
         route: [CLLocationCoordinate2D] = [], shareRoute: ATHLTHShareRoute? = nil, elevationGain: Double? = nil,
         bestKilometer: Double? = nil, phase: String? = nil, partners: [String] = [], maximumHeartRate: Double? = nil) {
        workoutID = workout.id
        self.route = workout.isIndoor == true ? ATHLTHShareRoute([])
            : shareRoute ?? ATHLTHShareRoute(route.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) })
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
            if canShare { ATHLTHWorkoutShareComposer(payload: payload).equatable() }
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
        case .transparent, .photo, .map: return true
        }
    }
}

enum ATHLTHWorkoutShareBackground: String, CaseIterable, Identifiable {
    case transparent, photo, map, midnight, ivory
    var id: String { rawValue }
    var title: String {
        switch self {
        case .transparent: return ATHLTHLocalization.choose(english: "Transparent", norwegian: "Gjennomsiktig")
        case .photo: return ATHLTHLocalization.choose(english: "Your photo", norwegian: "Eget bilde")
        case .map: return ATHLTHLocalization.choose(english: "Map", norwegian: "Kart")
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
    static let image: UIImage? = make(side: 252).map {
        UIImage(cgImage: $0.image).withRenderingMode(.alwaysTemplate)
    }

    /// The mark without the empty space around it, and where it is filled.
    struct Cropped {
        let image: CGImage
        let alpha: [UInt8]
        var width: Int { image.width }
        var height: Int { image.height }

        /// A point from 0 to 1 in both directions, from the top left.
        func contains(_ point: CGPoint) -> Bool {
            guard point.x >= 0, point.x < 1, point.y >= 0, point.y < 1 else { return false }
            return alpha[Int(point.y * CGFloat(height)) * width + Int(point.x * CGFloat(width))] > 127
        }
    }

    static func cropped(side: Int) -> Cropped? {
        guard let mask = make(side: side) else { return nil }
        var minX = side, minY = side, maxX = -1, maxY = -1
        for y in 0..<side {
            for x in 0..<side where mask.alpha[y * side + x] > 127 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY,
              let image = mask.image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return nil }
        var alpha: [UInt8] = []
        alpha.reserveCapacity(image.width * image.height)
        for y in minY...maxY { alpha.append(contentsOf: mask.alpha[(y * side + minX)...(y * side + maxX)]) }
        return Cropped(image: image, alpha: alpha)
    }

    private static func make(side: Int) -> (image: CGImage, alpha: [UInt8])? {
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
        guard let result else { return nil }
        return (result, stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] })
    }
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
    let route: [ATHLTHShareRoutePoint]
    let routeStyle: ATHLTHShareRouteStyle
    let map: UIImage?
    let muscleImage: UIImage?
    let shadowed: Bool

    static let columns = 3

    static func height(fieldCount: Int, muscle: Bool, route: CGFloat, contextCount: Int) -> CGFloat {
        let rows = (max(0, fieldCount - 1) + columns - 1) / columns
        return 60 + (fieldCount > 0 ? 80 : 0) + CGFloat(rows) * 54 + (muscle ? 94 : 0) +
            (route > 0 ? route + 8 : 0) + CGFloat(contextCount) * 42
    }

    var height: CGFloat {
        Self.height(fieldCount: fields.count, muscle: muscleImage != nil,
                    route: showsRoute ? routeStyle.size.height : 0, contextCount: contextFields.count)
    }

    private var showsRoute: Bool { routeStyle != .none && route.count >= 2 }
    private var showsPace: Bool { showsRoute && [.pace, .relief].contains(routeStyle) && route.contains { $0.effort != nil } }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.payload == rhs.payload && lhs.fields == rhs.fields && lhs.contextFields == rhs.contextFields &&
            lhs.ink == rhs.ink && lhs.route == rhs.route && lhs.routeStyle == rhs.routeStyle &&
            lhs.map === rhs.map && lhs.muscleImage === rhs.muscleImage &&
            lhs.shadowed == rhs.shadowed
    }

    var body: some View {
        let rest = Array(fields.dropFirst())
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHShareOfficialBrand(ink: ink.color).frame(height: 36, alignment: .leading)
            HStack(spacing: 6) {
                Text(payload.title.uppercased())
                    .font(.system(size: 12, weight: .semibold)).tracking(2)
                    .lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 4)
                if showsPace {
                    Text(ATHLTHLocalization.choose(english: "Easy", norwegian: "Rolig"))
                    Capsule().fill(ATHLTHShareEffortColor.gradient).frame(width: 46, height: 4)
                    Text(ATHLTHLocalization.choose(english: "Fast", norwegian: "Rask"))
                }
            }
            .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
            .frame(height: 16)
            if showsRoute {
                ATHLTHShareRouteArt(points: route, style: routeStyle, ink: ink, map: map).equatable()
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
    let map: UIImage?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.background == rhs.background && lhs.ink == rhs.ink && lhs.photo === rhs.photo && lhs.map === rhs.map
    }

    private var tone: Color { ink == .light ? .black : .white }

    var body: some View {
        switch background {
        case .transparent:
            Color.clear
        case .midnight, .ivory:
            background.gradient
        case .map:
            ZStack {
                ATHLTHWorkoutShareBackground.midnight.gradient
                if let map {
                    Image(uiImage: map).resizable().scaledToFill()
                    // Clear over the route, so the map keeps its own colors.
                    LinearGradient(stops: [.init(color: tone.opacity(0.10), location: 0), .init(color: tone.opacity(0), location: 0.12),
                                           .init(color: tone.opacity(0), location: 0.48), .init(color: tone.opacity(0.66), location: 0.74),
                                           .init(color: tone.opacity(0.80), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        case .photo:
            ZStack {
                ATHLTHWorkoutShareBackground.midnight.color
                if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                // Keeps the text readable without a box around it.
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
    var routeStyle: ATHLTHShareRouteStyle = .line
    /// The card in the text, or the whole background.
    var map: UIImage? = nil

    var statistics: ATHLTHWorkoutShareStatistics {
        let available = selected.filter { payload.metrics[$0] != nil }
        return ATHLTHWorkoutShareStatistics(
            payload: payload,
            fields: ATHLTHWorkoutSharePayload.ordered(available),
            contextFields: ATHLTHWorkoutSharePayload.Field.allCases.filter { $0.isContext && available.contains($0) },
            ink: ink.isReadable(on: background) ? ink : (ink == .light ? .midnight : .light),
            // The map background already has the route on it.
            route: background == .map || routeStyle == .none ? [] : payload.route.points,
            routeStyle: background == .map ? .none : routeStyle,
            map: routeStyle == .map && background != .map ? map : nil,
            muscleImage: muscleImage,
            shadowed: background == .photo || background == .map
        )
    }

    var body: some View {
        let statistics = self.statistics
        let height = format == .sticker ? statistics.height + 20 : format.height
        let content = statistics.height + 16
        ZStack {
            if format != .sticker {
                ATHLTHWorkoutShareBackdrop(background: background, ink: statistics.ink, photo: photo,
                                          map: background == .map ? map : nil)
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

    private static func recipe(_ groups: [String]) -> [String] {
        Array(Set(groups.filter { !$0.isEmpty }).sorted().prefix(8))
    }

    /// The figure if it has been drawn already. Never draws.
    static func cached(groups: [String]) -> UIImage? {
        let normalized = recipe(groups)
        return normalized.isEmpty ? nil : cache.object(forKey: normalized.joined(separator: "|") as NSString)
    }

    static func image(groups: [String]) -> UIImage? {
        let normalized = recipe(groups)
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
                      routeStyle: ATHLTHShareRouteStyle = .line,
                      map: UIImage? = nil) -> UIImage? {
        let renderer = ImageRenderer(content:
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo,
                placement: placement, muscleImage: muscleImage, background: background,
                routeStyle: routeStyle, map: map)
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
    /// Replaces the image with a full screen video.
    var video: Data? = nil

    var isValid: Bool {
        if let video { return platform.validatedID(clientID) == clientID && !video.isEmpty && format == .story }
        return platform.validatedID(clientID) == clientID && !png.isEmpty &&
            (format == .story || format == .sticker) &&
            !(platform == .snapchat && format == .sticker && png.count > 1_000_000)
    }

    var pasteboardItem: [String: Any] {
        guard isValid else { return [:] }
        if let video {
            switch platform {
            case .instagram: return ["com.instagram.sharedSticker.backgroundVideo": video]
            case .facebook: return ["com.facebook.sharedSticker.backgroundVideo": video, "com.facebook.sharedSticker.appID": clientID]
            case .snapchat: return ["com.snapchat.creativekit.backgroundVideo": video, "com.snapchat.creativekit.clientID": clientID]
            }
        }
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

/// What the iOS share sheet receives: an image, a video, a link or a text.
struct ATHLTHShareExport: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// Give iOS a real image rather than a generic temporary file URL. Social
/// share extensions frequently advertise image support but not file support.
/// The image is decoded from the PNG, so Save Image keeps a clear background.
struct ATHLTHShareActivitySheet: UIViewControllerRepresentable {
    let export: ATHLTHShareExport
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: export.items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ATHLTHWorkoutShareComposer: View, Equatable {
    let payload: ATHLTHWorkoutSharePayload

    /// The page behind makes the same payload again whenever a store changes.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.payload == rhs.payload }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var session: AppSessionStore

    private enum Panel: String, CaseIterable, Identifiable {
        case background, route, text
        var id: String { rawValue }
    }

    private enum Mode: String, CaseIterable, Identifiable {
        case image, video
        var id: String { rawValue }
    }

    @State private var mode: Mode = .image
    @State private var scene: ATHLTHShareVideoScene?
    @State private var panel: Panel = .background
    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var background: ATHLTHWorkoutShareBackground = .transparent
    @State private var routeStyle: ATHLTHShareRouteStyle = .line
    @State private var selected: Set<ATHLTHWorkoutSharePayload.Field> = []
    @State private var initialized = false
    @State private var showingPhotoPicker = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var photo: ATHLTHSharePhoto?
    @State private var photoLoading = false
    @State private var maps: [String: ATHLTHShareMap] = [:]
    @State private var muscleImage: UIImage?
    @State private var placement = Self.startPlacement
    @State private var showingNumbers = false
    /// The app that cannot take a video without a background.
    @State private var needsBackground: ATHLTHStoryPlatform?
    @State private var exported: ATHLTHShareExport?
    @State private var work: Task<Void, Never>?
    @State private var notice: String?
    @State private var working: String?
    @AppStorage("athlth.share.routeStyle") private var savedRouteStyle = ATHLTHShareRouteStyle.line.rawValue
    @AppStorage("athlth.share.satellite") private var satellite = false

    private static let startPlacement = ATHLTHWorkoutSharePlacement(x: 0.5, y: 0.78, scale: 0.94)
    private static let mapPlacement = ATHLTHWorkoutSharePlacement(x: 0.5, y: 1, scale: 0.94)
    private static let maximumFields = 8

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var busy: Bool { working != nil || photoLoading || mapLoading || exported != nil || !initialized || (mode == .video && scene == nil) }

    private var routePoints: [ATHLTHShareRoutePoint] { payload.route.points }
    private var hasRoute: Bool { routePoints.count >= 2 }
    private var home: ATHLTHWorkoutSharePlacement { background == .map ? Self.mapPlacement : Self.startPlacement }

    // MARK: Map

    private var mapKind: ATHLTHShareMapRenderer.Kind? {
        guard routePoints.count >= 2 else { return nil }
        if background == .map { return mode == .video ? .video : .story }
        return routeStyle == .map && mode == .image ? .card : nil
    }
    private var mapKey: String? {
        mapKind.map { $0.rawValue + (satellite ? "-satellite" : "-standard") }
    }
    private var map: ATHLTHShareMap? { mapKey.flatMap { maps[$0] } }
    private var mapLoading: Bool { mapKey != nil && map == nil }

    @MainActor private func loadMap() async {
        guard let key = mapKey, let kind = mapKind, maps[key] == nil else { return }
        let image = await ATHLTHShareMapRenderer.image(points: routePoints, kind: kind, satellite: satellite,
            showsEnds: payload.route.isComplete)
        guard !Task.isCancelled, mapKey == key else { return }
        if let image {
            maps[key] = image
        } else {
            // Without a map the page must still be usable.
            if background == .map { choose(mode == .video ? .midnight : .transparent) } else { routeStyle = .line }
            notice = tr("Could not load the map. Check your connection and try again.",
                        "Kunne ikke hente kartet. Sjekk nettet og prøv igjen.")
        }
    }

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
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ATHLTHShareDestinationBar(working: working, disabled: busy,
                                          onPlatform: shareDirectly, onMore: shareElsewhere)
            }
            .navigationTitle(tr("Share workout", "Del økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Done", "Ferdig")) { dismiss() } }
                if hasRoute {
                    ToolbarItem(placement: .principal) {
                        Picker(tr("Share as", "Del som"), selection: Binding(get: { mode }, set: { change(to: $0) })) {
                            Text(tr("Image", "Bilde")).tag(Mode.image)
                            Text("Video").tag(Mode.video)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 176)
                        .disabled(working != nil)
                        .accessibilityIdentifier("athlth-share-mode")
                    }
                }
            }
            .onAppear(perform: initialize)
            .photosPicker(isPresented: $showingPhotoPicker, selection: $photoSelection, matching: .images)
            .task(id: photoSelection) { await loadPhoto() }
            .task(id: mapKey) { await loadMap() }
            .onChange(of: sceneKey, initial: true) { _, _ in makeScene() }
            .onDisappear { work?.cancel() }
            .sensoryFeedback(.selection, trigger: [background.rawValue, routeStyle.rawValue, ink.rawValue, panel.rawValue, mode.rawValue]) { _, _ in initialized }
            .sheet(item: $exported, onDismiss: ATHLTHShareVideoExporter.removeOldFiles) { export in
                ATHLTHShareActivitySheet(export: export)
            }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) { notice = nil }
            }
            .confirmationDialog(
                tr("\(needsBackground?.appName ?? "") cannot take a video without a background.",
                   "\(needsBackground?.appName ?? "") kan ikke ta imot en video uten bakgrunn."),
                isPresented: Binding(get: { needsBackground != nil }, set: { if !$0 { needsBackground = nil } }),
                titleVisibility: .visible
            ) {
                if hasRoute { Button(tr("Use the map", "Bruk kartet")) { choose(.map) } }
                Button(tr("Use Midnight", "Bruk Midnight")) { choose(.midnight) }
            } message: {
                Text(tr("Choose a background, or send it to Snapchat as a moving sticker.",
                        "Velg en bakgrunn, eller send den til Snapchat som et bevegelig klistremerke."))
            }
            .onChange(of: session.profile.userID) { _, _ in clearAndClose() }
            .onChange(of: session.signedIn) { _, signedIn in if !signedIn { clearAndClose() } }
        }
        .presentationDetents([.large])
        // Dragging the text down must not close the page.
        .interactiveDismissDisabled()
    }

    private func initialize() {
        guard !initialized else { return }
        selected = payload.defaultFields
        // Always start with white text. A color chosen for one picture is not
        // carried over to the next.
        ink = .light
        let available = ATHLTHShareRouteStyle.available(for: routePoints)
        let saved = ATHLTHShareRouteStyle(rawValue: savedRouteStyle) ?? .line
        routeStyle = available.contains(saved) ? saved : .line
        #if targetEnvironment(simulator)
        if ATHLTHStoreScene.requested == .share {
            mode = .video
            choose(.map)
        }
        #endif
        initialized = true
    }

    private func clearAndClose() {
        exported = nil
        photo = nil
        maps = [:]
        dismiss()
    }

    // MARK: Preview

    private var canvas: ATHLTHWorkoutShareCanvas {
        ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: .story, ink: ink,
            photo: photo?.preview, placement: placement, muscleImage: muscleImage, background: background,
            routeStyle: routeStyle, map: map?.image)
    }

    private var preview: some View {
        ATHLTHWorkoutSharePreview(canvas: canvas, scene: mode == .video ? scene : nil, isVideo: mode == .video,
                                  start: home, loading: photoLoading || mapLoading,
                                  progress: mode == .video && working != nil ? tr("Making the video …", "Lager videoen …") : nil,
                                  satellite: mapKind == nil ? nil : $satellite, placement: $placement)
    }

    // MARK: Choices

    private var panels: [Panel] { hasRoute ? Panel.allCases : [.background, .text] }

    private func title(_ panel: Panel) -> String {
        switch panel {
        case .background: return tr("Background", "Bakgrunn")
        case .route: return tr("Route", "Rute")
        case .text: return tr("Text and numbers", "Tekst og tall")
        }
    }

    private var optionsCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(panels) { item in
                    let active = panel == item
                    Button { withAnimation(.easeInOut(duration: 0.18)) { panel = item } } label: {
                        Text(title(item))
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background {
                                if active {
                                    Capsule().fill(ATHLTHPlanDesign.surface)
                                        .shadow(color: .black.opacity(0.07), radius: 5, y: 2)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? [.isSelected] : [])
                    .accessibilityIdentifier("athlth-share-panel-" + item.rawValue)
                }
            }
            .padding(3)
            .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
            Group {
                switch panel {
                case .background: backgroundPanel
                case .route: routePanel
                case .text: textPanel
                }
            }
            // The same height for every tab keeps the preview still.
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .center)
        }
        .padding(14)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8).allowsHitTesting(false)
        }
    }

    private var backgroundPanel: some View {
        ATHLTHShareBackgroundTiles(
            options: ATHLTHWorkoutShareBackground.allCases.filter {
                $0 != .map || hasRoute
            },
            selection: background, photo: photo?.preview, photoLoading: photoLoading, onChoose: choose)
    }

    private func choose(_ option: ATHLTHWorkoutShareBackground) {
        if option == .photo && (photo == nil || background == .photo) {
            showingPhotoPicker = true
            return
        }
        // Follow the background only until the text has been moved by hand.
        let untouched = placement == home
        background = option
        if untouched { placement = home }
        if !ink.isReadable(on: option) { ink = ink == .light ? .midnight : .light }
        if option == .map { ink = .light }
        if option == .photo, let photo { ink = photo.suggestedInk }
    }

    @ViewBuilder
    private var routePanel: some View {
        if background == .map {
            Label(tr("The route is drawn on the map.", "Ruten er tegnet på kartet."), systemImage: "map")
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        } else {
            HStack(alignment: .top, spacing: 8) {
                ForEach(ATHLTHShareRouteStyle.available(for: routePoints).filter { mode == .image || ($0 != .none && $0 != .map) }) { style in
                    ATHLTHShareTile(title: style.title, active: shownStyle == style, action: {
                        routeStyle = style
                        savedRouteStyle = style.rawValue
                    }) {
                        routeSample(style)
                    }
                    .accessibilityIdentifier("athlth-share-route-" + style.rawValue)
                }
            }
        }
    }

    private func routeSample(_ style: ATHLTHShareRouteStyle) -> some View {
        ZStack {
            ATHLTHWorkoutShareBackground.midnight.gradient
            switch style {
            case .none:
                Image(systemName: "nosign").font(.system(size: 20, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            case .map:
                Image(systemName: "map.fill").font(.system(size: 21, weight: .medium)).foregroundStyle(.white)
            case .line, .pace, .relief:
                // The athlete's own route, not a symbol.
                ATHLTHShareRouteArt(points: routePoints, style: style, ink: .light, weight: 3)
                    .equatable()
                    .scaleEffect(0.21)
                    .frame(width: 60, height: 34)
            }
        }
    }

    private var textPanel: some View {
        VStack(spacing: 4) {
            ATHLTHShareInkButtons(ink: $ink, background: background)
            Rectangle().fill(ATHLTHPlanDesign.outline.opacity(0.7)).frame(height: 0.7)
            statisticsButton
        }
    }

    // MARK: Numbers

    private var statisticsButton: some View {
        Button { showingNumbers = true } label: {
            HStack(spacing: 8) {
                Text(tr("Statistics and numbers", "Statistikk og nøkkeltall"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(tr("\(selected.count) chosen", "\(selected.count) valgt"))
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-share-statistics")
        .sheet(isPresented: $showingNumbers) {
            ATHLTHShareNumbersSheet(payload: payload, limit: Self.maximumFields, selected: $selected,
                muscles: payload.muscleGroups.isEmpty || mode == .video ? nil : Binding(
                    get: { muscleImage != nil },
                    set: { muscleImage = $0 ? ATHLTHShareMusclePreview.image(groups: payload.muscleGroups) : nil }))
        }
    }

    // MARK: Export

    private func renderedImage() -> UIImage? {
        ATHLTHWorkoutShareRenderer.image(payload: payload, selected: selected, format: .story, ink: ink,
            photo: photo?.full, placement: placement, muscleImage: muscleImage, background: background,
            routeStyle: routeStyle, map: map?.image)
    }

    private func start(_ id: String, _ work: @escaping @MainActor () async -> Void) {
        guard !busy, session.signedIn else { return }
        working = id
        self.work = Task { @MainActor in
            // Let the button show that it is working before the image is made.
            await Task.yield()
            await work()
            working = nil
        }
    }

    private func shareElsewhere() {
        start(ATHLTHShareDestinationBar.other) { await presentShareSheet() }
    }

    // MARK: Video

    private func change(to next: Mode) {
        guard next != mode else { return }
        mode = next
        if next == .video {
            // The real map suits a moving route best.
            if background == .transparent { choose(.map) }
        } else {
            choose(.transparent)
        }
    }

    /// The video has no card or empty style, so it uses the closest drawing.
    private var shownStyle: ATHLTHShareRouteStyle {
        guard mode == .video, routeStyle == .none || routeStyle == .map else { return routeStyle }
        return ATHLTHShareRouteStyle.available(for: routePoints).contains(.pace) ? .pace : .line
    }

    /// Everything that changes the video. Nil while it cannot be made.
    private var sceneKey: String? {
        guard initialized, mode == .video, !mapLoading, background != .photo || photo != nil else { return nil }
        return [background.rawValue, ink.rawValue, shownStyle.rawValue, String(satellite),
                photo.map { String(ObjectIdentifier($0.full).hashValue) } ?? "",
                selected.map(\.rawValue).sorted().joined(separator: ",")].joined(separator: "|")
    }

    private func makeScene() {
        scene = nil
        guard sceneKey != nil else { return }
        let points = routePoints
        var backdrop: UIImage?
        if background != .transparent {
            let renderer = ImageRenderer(content: ATHLTHWorkoutShareBackdrop(background: background, ink: ink,
                    photo: photo?.full, map: map?.image)
                .frame(width: 360, height: 640).clipped().environment(\.colorScheme, .light))
            renderer.scale = 3
            renderer.isOpaque = true
            guard let picture = renderer.uiImage else { return }
            backdrop = picture
        }
        var line: [CGPoint] = [], base: [CGPoint] = []
        let area = ATHLTHShareMapRenderer.Kind.video.routeArea
        func placed(_ list: [CGPoint]) -> [CGPoint] { list.map { CGPoint(x: $0.x + area.minX, y: $0.y + area.minY) } }
        if background == .map {
            line = map?.line ?? []
        } else if shownStyle == .relief, let relief = ATHLTHShareRouteArt.relief(points, size: area.size) {
            line = placed(relief.top)
            base = placed(relief.base)
        } else {
            line = placed(ATHLTHOfflineLiveRouteProjection.project(planned: [], recorded: points.map(\.coordinate),
                position: nil, size: area.size, follow: false).recorded)
        }
        let color = ink == .light ? UIColor.white : ATHLTHShareVideoScene.midnight
        let counted: Set<ATHLTHWorkoutSharePayload.Field> = [.duration, .distance, .elevation, .exercises, .sets, .reps, .volume, .calories]
        let available = selected.filter { payload.metrics[$0] != nil }
        scene = ATHLTHShareVideoScene(
            background: backdrop,
            brand: ATHLTHShareBrandMask.image?.withTintColor(color, renderingMode: .alwaysOriginal),
            ink: color,
            shadow: background == .photo || background == .map ? (ink == .light ? UIColor.black : UIColor.white) : nil,
            title: payload.title,
            metrics: ATHLTHWorkoutSharePayload.ordered(available).map {
                .init(title: $0.title, counter: ATHLTHShareCounter(payload.text($0), counts: counted.contains($0)))
            },
            notes: ATHLTHWorkoutSharePayload.Field.allCases.filter { $0.isContext && available.contains($0) }.map { payload.text($0) },
            line: line, base: base,
            efforts: background == .map || shownStyle != .line ? points.map(\.effort) : [],
            onMap: background == .map, showsEnds: payload.route.isComplete)
    }

    /// Nil when the video could not be made or the page was closed.
    @MainActor private func exportedVideo() async -> URL? {
        guard let scene else { return nil }
        do {
            let url = try ATHLTHShareVideoExporter.temporaryURL(transparent: scene.background == nil)
            try await ATHLTHShareVideoExporter.export(scene, to: url)
            return url
        } catch {
            if !Task.isCancelled { notice = tr("Could not make the video.", "Kunne ikke lage videoen.") }
            return nil
        }
    }

    @MainActor private func presentShareSheet() async {
        let owner = session.profile.userID
        if mode == .video {
            guard let url = await exportedVideo(), session.signedIn, session.profile.userID == owner else { return }
            exported = .init(items: [url])
            return
        }
        guard let rendered = renderedImage(), let data = await ATHLTHStoryLauncher.encoded(rendered),
              let image = UIImage(data: data) else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet.")
            return
        }
        guard session.signedIn, session.profile.userID == owner else { return }
        exported = .init(items: [image])
    }

    private func shareDirectly(to platform: ATHLTHStoryPlatform) {
        // Snapchat takes the moving route as a sticker. The two others only
        // take a video that covers the whole screen.
        if mode == .video && background == .transparent && platform != .snapchat {
            guard !busy else { return }
            needsBackground = platform
            return
        }
        start(platform.rawValue) { await openStory(in: platform) }
    }

    @MainActor private func openStory(in platform: ATHLTHStoryPlatform) async {
        guard let id = platform.configuredID else { await presentShareSheet(); return }
        if mode == .video {
            let owner = session.profile.userID
            if background == .transparent {
                guard let scene else { return }
                let making = Task.detached(priority: .userInitiated) { try ATHLTHShareAnimatedSticker.make(scene) }
                let sticker = await withTaskCancellationHandler { try? await making.value } onCancel: { making.cancel() }
                guard !Task.isCancelled else { return }
                guard let sticker else { notice = tr("Could not make the video.", "Kunne ikke lage videoen."); return }
                let outcome = await ATHLTHStoryLauncher.open(platform, clientID: id, sticker: sticker, ink: ink,
                    allowed: { session.signedIn && session.profile.userID == owner })
                notice = ATHLTHStoryLauncher.notice(outcome, platform: platform)
                return
            }
            guard let url = await exportedVideo() else { return }
            let outcome = await ATHLTHStoryLauncher.open(platform, clientID: id, video: url,
                allowed: { session.signedIn && session.profile.userID == owner })
            notice = ATHLTHStoryLauncher.notice(outcome, platform: platform)
            ATHLTHShareVideoExporter.removeOldFiles()
            return
        }
        guard let rendered = renderedImage() else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet.")
            return
        }
        let owner = session.profile.userID
        // Social editors position overlays themselves. Trim transparent canvas around the
        // already rotated content, while the normal PNG retains exact canvas placement.
        let sticker = background == .transparent
        let outcome = await ATHLTHStoryLauncher.open(platform, clientID: id,
            image: sticker ? croppedOverlay(rendered) ?? rendered : rendered,
            format: sticker ? .sticker : .story, ink: ink,
            allowed: { session.signedIn && session.profile.userID == owner })
        notice = ATHLTHStoryLauncher.notice(outcome, platform: platform)
    }

    private func croppedOverlay(_ rendered: UIImage) -> UIImage? {
        guard let image = rendered.cgImage else { return nil }
        let canvasHeight = ATHLTHWorkoutShareFormat.story.height
        let height = canvas.statistics.height + 16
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

    @MainActor private func loadPhoto() async {
        guard let item = photoSelection else { photoLoading = false; return }
        photoLoading = true
        defer { if photoSelection == item { photoLoading = false } }
        let loaded = await ATHLTHSharePhoto.load(item)
        guard !Task.isCancelled, photoSelection == item else { return }
        guard let loaded else {
            notice = tr("Could not load photo.", "Kunne ikke hente bildet.")
            return
        }
        let untouched = placement == home
        photo = loaded
        background = .photo
        ink = loaded.suggestedInk
        if untouched { placement = home }
    }
}

/// Owns the finger movement, so only the image is updated while the text is
/// moved. The rest of the page waits until the finger is lifted.
private struct ATHLTHWorkoutSharePreview: View {
    let canvas: ATHLTHWorkoutShareCanvas
    let scene: ATHLTHShareVideoScene?
    let isVideo: Bool
    let start: ATHLTHWorkoutSharePlacement
    let loading: Bool
    let progress: String?
    /// Nil when no map is shown.
    let satellite: Binding<Bool>?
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
            Group {
                if isVideo {
                    if let scene { ATHLTHShareVideoPreview(scene: scene, paused: progress != nil) }
                    else { ATHLTHWorkoutShareBackground.midnight.gradient }
                } else {
                    image(factor: factor).scaleEffect(factor)
                }
            }
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay { shape.strokeBorder(ATHLTHPlanDesign.ink.opacity(0.08), lineWidth: 0.8).allowsHitTesting(false) }
                .background { shape.fill(ATHLTHPlanDesign.surface).shadow(color: .black.opacity(0.14), radius: 16, y: 8) }
                .overlay { busyOverlay }
                .overlay(alignment: .top) { if !isVideo { hint } }
                .overlay(alignment: .topTrailing) { mapSwitch }
                .contentShape(shape)
                .gesture(DragGesture(minimumDistance: 4)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in placement = moved(by: value.translation, factor: factor, from: placement) }, including: isVideo ? .none : .all)
                .simultaneousGesture(MagnifyGesture()
                    .updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { value in placement.scale *= value.magnification; placement = placement.normalized }, including: isVideo ? .none : .all)
                .simultaneousGesture(RotateGesture()
                    .updating($rotation) { value, state, _ in state = value.rotation }
                    .onEnded { value in placement.rotation += value.rotation.degrees; placement = placement.normalized }, including: isVideo ? .none : .all)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .frame(minHeight: 200)
        .accessibilityElement(children: .contain)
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

    @ViewBuilder private var busyOverlay: some View {
        if let progress {
            VStack(spacing: 10) {
                ProgressView().controlSize(.large).tint(.white)
                Text(progress).font(.footnote.weight(.semibold)).foregroundStyle(.white)
            }
            .padding(18)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else if loading || (isVideo && scene == nil) {
            ProgressView().controlSize(.large).tint(.white)
        }
    }

    @ViewBuilder private var mapSwitch: some View {
        if let satellite {
            Button { satellite.wrappedValue.toggle() } label: {
                Image(systemName: satellite.wrappedValue ? "map.fill" : "globe.europe.africa.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.black.opacity(0.46), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 34)
            .disabled(loading)
            .accessibilityLabel(satellite.wrappedValue ? tr("Show standard map", "Vis vanlig kart") : tr("Show satellite image", "Vis satellittbilde"))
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
