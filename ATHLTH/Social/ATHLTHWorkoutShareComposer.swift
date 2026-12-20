import SwiftUI
import UIKit
import PhotosUI
import Photos
import ImageIO
import UniformTypeIdentifiers

/// A read-only, deliberately small export model. Never include GPS coordinates,
/// account identifiers, health samples or private descriptions in a story.
struct ATHLTHWorkoutSharePayload: Equatable {
    enum Field: String, CaseIterable, Identifiable {
        case duration, distance, pace, exercises, sets, volume, pulse, calories
        var id: String { rawValue }
        var title: String {
            switch self {
            case .duration: ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet")
            case .distance: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
            case .pace: ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo")
            case .exercises: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
            case .sets: ATHLTHLocalization.choose(english: "Sets", norwegian: "Sett")
            case .volume: ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum")
            case .pulse: ATHLTHLocalization.choose(english: "Avg HR", norwegian: "Snittpuls")
            case .calories: ATHLTHLocalization.choose(english: "Calories", norwegian: "Kalorier")
            }
        }
        var isOptionalHealthData: Bool { self == .pulse || self == .calories }
    }

    let workoutID: UUID
    let title: String
    let artwork: String
    let metrics: [Field: String]
    let muscleGroups: [String]

    var defaultFields: Set<Field> {
        Set(metrics.keys.filter { !$0.isOptionalHealthData })
    }

    /// Only used for an owned post when the private source recording is
    /// no longer in the local journal. No private values can enter here.
    init(publishedWorkoutID: UUID, title: String, artwork: String, metrics: [Field: String]) {
        workoutID = publishedWorkoutID
        self.title = title
        self.artwork = artwork
        self.metrics = metrics.filter { !$0.key.isOptionalHealthData }
        muscleGroups = []
    }

    init(workout: SocialPublishableWorkout, averageHeartRate: Double? = nil, completedSets: Int? = nil) {
        workoutID = workout.id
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
}

enum ATHLTHWorkoutShareLook: String, CaseIterable, Identifiable {
    case signature, minimal, editorial
    var id: String { rawValue }
    var title: String {
        switch self {
        case .signature: return "Signature"
        case .minimal: return "Minimal"
        case .editorial: return "Editorial"
        }
    }
}

enum ATHLTHWorkoutShareBackground: String, CaseIterable, Identifiable {
    case photo, midnight, ivory
    var id: String { rawValue }
    var title: String {
        switch self {
        case .photo: return ATHLTHLocalization.choose(english: "Photo", norwegian: "Bilde")
        case .midnight: return "Midnight"
        case .ivory: return ATHLTHLocalization.choose(english: "Ivory", norwegian: "Krem")
        }
    }
    var color: Color {
        self == .ivory ? Color(red: 0.95, green: 0.92, blue: 0.86) : Color(red: 0.07, green: 0.12, blue: 0.18)
    }
}

/// Exact official raster brand master, masked into either ink color. The
/// white source background is removed; no redrawn icon or opaque logo tile.
struct ATHLTHShareOfficialBrand: View {
    let ink: Color
    var body: some View {
        HStack(spacing: 7) {
            ink
                .frame(width: 42, height: 42)
                .mask {
                    Image("ATHLTHOfficialBrandMaster")
                        .resizable()
                        .scaledToFit()
                        .colorInvert()
                        .contrast(2)
                        .luminanceToAlpha()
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

    var normalized: Self {
        .init(x: min(max(x.isFinite ? x : 0.5, 0), 1),
              y: min(max(y.isFinite ? y : 1, 0), 1),
              scale: min(max(scale.isFinite ? scale : 1, 0.45), 1))
    }

    func fitted(canvasHeight: CGFloat, contentHeight: CGFloat, story: Bool) -> Self {
        var result = normalized
        let available = canvasHeight - (story ? 96 : 24)
        result.scale = min(result.scale, available / max(contentHeight, 1), 336 / 326)
        return result
    }

    /// Convert screen movement using the actual fitted canvas, including
    /// the same limits used by export. Never drift between preview and PNG.
    func translated(by delta: CGSize, canvasHeight: CGFloat, contentHeight: CGFloat, story: Bool) -> Self {
        let fitted = fitted(canvasHeight: canvasHeight, contentHeight: contentHeight, story: story)
        let spanX = max(0, 336 - 326 * fitted.scale)
        let spanY = max(0, canvasHeight - (story ? 96 : 24) - contentHeight * fitted.scale)
        var next = normalized
        if spanX > 0 { next.x += delta.width / spanX }
        if spanY > 0 { next.y += delta.height / spanY }
        return next.normalized
    }

    func center(canvasHeight: CGFloat, contentHeight: CGFloat, story: Bool) -> CGPoint {
        let value = fitted(canvasHeight: canvasHeight, contentHeight: contentHeight, story: story)
        let halfWidth = 163 * value.scale
        let halfHeight = contentHeight * value.scale / 2
        let top: CGFloat = story ? 42 : 12
        let bottom: CGFloat = story ? 54 : 12
        let xMin = halfWidth + 12, xMax = max(xMin, 360 - halfWidth - 12)
        let yMin = halfHeight + top, yMax = max(yMin, canvasHeight - halfHeight - bottom)
        return CGPoint(x: xMin + (xMax - xMin) * value.x, y: yMin + (yMax - yMin) * value.y)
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
    var look: ATHLTHWorkoutShareLook = .signature
    var background: ATHLTHWorkoutShareBackground = .photo
    var fitPhoto = false

    private var fields: [ATHLTHWorkoutSharePayload.Field] {
        ATHLTHWorkoutSharePayload.Field.allCases.filter { selected.contains($0) && payload.metrics[$0] != nil }
    }

    static func contentHeight(fieldCount: Int, muscle: Bool) -> CGFloat {
        68 + CGFloat((fieldCount + 1) / 2) * 52 + (muscle ? 92 : 0)
    }

    private var contentHeight: CGFloat { Self.contentHeight(fieldCount: fields.count, muscle: muscleImage != nil) }
    private var height: CGFloat { format == .sticker ? contentHeight + 20 : format.height }
    private var contentInk: Color {
        if format == .sticker { return ink.color }
        if background == .ivory { return ATHLTHWorkoutShareInk.midnight.color }
        return .white
    }
    private var panelColor: Color {
        if background == .ivory { return Color.white.opacity(look == .editorial ? 0.92 : 0.52) }
        return Color(red: 0.06, green: 0.10, blue: 0.15).opacity(look == .editorial ? 0.94 : 0.56)
    }

    @ViewBuilder private var backdrop: some View {
        if background == .photo {
            ZStack {
                ATHLTHWorkoutShareBackground.midnight.color
                if let photo {
                    if fitPhoto { Image(uiImage: photo).resizable().scaledToFit() }
                    else { Image(uiImage: photo).resizable().scaledToFill() }
                } else {
                    Image(payload.artwork).resizable().scaledToFill()
                }
                if look == .minimal {
                    LinearGradient(colors: [.black.opacity(0.30), .clear, .black.opacity(0.48)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        } else {
            LinearGradient(colors: [background.color,
                background == .ivory ? Color(red: 0.86, green: 0.81, blue: 0.72) : Color(red: 0.15, green: 0.23, blue: 0.32)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    @ViewBuilder private var styledStatistics: some View {
        if look == .minimal {
            statistics.padding(8)
                .shadow(color: background == .photo ? .black.opacity(0.8) : .clear, radius: 4, y: 1)
        } else {
            statistics.padding(8)
                .background(panelColor, in: RoundedRectangle(cornerRadius: look == .editorial ? 4 : 17))
                .overlay {
                    RoundedRectangle(cornerRadius: look == .editorial ? 4 : 17)
                        .strokeBorder(contentInk.opacity(0.18), lineWidth: 0.8)
                }
        }
    }

    var body: some View {
        ZStack {
            if format != .sticker {
                backdrop
                    .frame(width: 360, height: height)
                    .clipped()
                styledStatistics
                    .scaleEffect(placement.fitted(canvasHeight: height, contentHeight: contentHeight + 16, story: format == .story).scale)
                    .position(placement.center(canvasHeight: height, contentHeight: contentHeight + 16, story: format == .story))
            } else {
                statistics
                    .padding(10)
            }
        }
        .frame(width: format == .sticker ? 330 : 360, height: height)
        .clipped()
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: 6) {
            ATHLTHShareOfficialBrand(ink: contentInk).frame(height: 38, alignment: .leading)
            Text(payload.title.uppercased())
                .font(.system(size: 12, weight: .semibold)).tracking(1.7)
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(height: 18, alignment: .leading)
            ForEach(0..<((fields.count + 1) / 2), id: \.self) { row in
                HStack(spacing: 12) {
                    metric(fields[row * 2])
                    if row * 2 + 1 < fields.count { metric(fields[row * 2 + 1]) }
                    else { Spacer(minLength: 0).frame(maxWidth: .infinity) }
                }
                .frame(height: 46)
            }
            if let muscleImage {
                Image(uiImage: muscleImage).resizable().scaledToFit()
                    .frame(width: 124, height: 86)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 310, height: contentHeight, alignment: .topLeading)
        .foregroundStyle(contentInk)
    }

    private func metric(_ field: ATHLTHWorkoutSharePayload.Field) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(payload.metrics[field] ?? "")
                .font(.system(size: look == .minimal ? 27 : 23,
                              weight: look == .editorial ? .medium : .semibold,
                              design: look == .editorial ? .serif : .default))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
            Text(field.title).font(.system(size: 11, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    static func png(payload: ATHLTHWorkoutSharePayload,
                    selected: Set<ATHLTHWorkoutSharePayload.Field>,
                    format: ATHLTHWorkoutShareFormat, ink: ATHLTHWorkoutShareInk,
                    photo: UIImage? = nil, placement: ATHLTHWorkoutSharePlacement = .init(),
                    muscleImage: UIImage? = nil,
                    look: ATHLTHWorkoutShareLook = .signature,
                    background: ATHLTHWorkoutShareBackground = .photo,
                    fitPhoto: Bool = false) -> Data? {
        let renderer = ImageRenderer(content:
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo,
                placement: placement, muscleImage: muscleImage, look: look, background: background, fitPhoto: fitPhoto)
                .environment(\.dynamicTypeSize, .large)
                .environment(\.colorScheme, .light))
        renderer.scale = format.scale
        renderer.isOpaque = format != .sticker
        return renderer.uiImage?.pngData()
    }
}

/// IDs are public application identifiers, not secrets or access tokens.
enum ATHLTHStoryPlatform: String, CaseIterable {
    case instagram, snapchat

    var appName: String { self == .instagram ? "Instagram" : "Snapchat" }
    var openAppURL: URL? { URL(string: self == .instagram ? "instagram://" : "snapchat://") }
    var configurationKey: String {
        self == .instagram ? "ATHLTHInstagramAppID" : "ATHLTHSnapClientID"
    }

    func validatedID(_ value: String?) -> String? {
        guard let id = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty, id.count <= 128 else { return nil }
        if self == .instagram {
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
/// The original PNG remains available through Copy and Save to Photos.
private struct ATHLTHWorkoutPNGActivitySheet: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ATHLTHWorkoutShareComposer: View {
    let payload: ATHLTHWorkoutSharePayload
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @State private var format: ATHLTHWorkoutShareFormat = .story
    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var selected: Set<ATHLTHWorkoutSharePayload.Field> = []
    @State private var initialized = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var exported: ATHLTHWorkoutShareImage?
    @State private var notice: String?
    @State private var saving = false
    @State private var photoLoading = false
    @State private var includeMuscles = false
    @State private var muscleImage: UIImage?
    @State private var placement = ATHLTHWorkoutSharePlacement()
    @State private var editingPlacement = false
    @State private var look: ATHLTHWorkoutShareLook = .signature
    @State private var background: ATHLTHWorkoutShareBackground = .photo
    @State private var fitPhoto = false
    @State private var showingDestinations = false
    @State private var showMetricSettings = true
    @AppStorage("athlth.share.look") private var savedLook = ATHLTHWorkoutShareLook.signature.rawValue
    @GestureState private var drag: CGSize = .zero
    @GestureState private var magnification: CGFloat = 1
    @AppStorage("athlth.share.format") private var savedFormat = ATHLTHWorkoutShareFormat.story.rawValue
    @AppStorage("athlth.share.ink") private var savedInk = ATHLTHWorkoutShareInk.light.rawValue
    @State private var showingPublish = false
    @State private var forwardReference: UUID?
    @State private var forwarding = false

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var busy: Bool { saving || photoLoading || exported != nil || !initialized }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker(tr("Format", "Format"), selection: $format) {
                        Text("Story · 9:16").tag(ATHLTHWorkoutShareFormat.story)
                        Text(tr("Post · 1:1", "Innlegg · 1:1")).tag(ATHLTHWorkoutShareFormat.square)
                        Text(tr("Sticker", "Sticker")).tag(ATHLTHWorkoutShareFormat.sticker)
                    }.pickerStyle(.segmented)

                    preview
                    HStack {
                        Label(format == .sticker ? tr("Transparent PNG", "Transparent PNG") :
                              format == .story ? "1080 × 1920" : "1080 × 1080",
                              systemImage: format == .sticker ? "square.dashed" : "aspectratio")
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Spacer()
                        if format != .sticker {
                            Button {
                                editingPlacement.toggle()
                            } label: {
                                Label(editingPlacement ? tr("Done", "Ferdig") : tr("Move stats", "Flytt statistikk"),
                                      systemImage: editingPlacement ? "checkmark" : "arrow.up.and.down.and.arrow.left.and.right")
                                    .font(.caption.weight(.semibold))
                            }.buttonStyle(.bordered)
                        }
                    }

                    customizationCard
                    metricSettingsCard

                    if session.signedIn {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(tr("In ATHLTH", "I ATHLTH")).font(.subheadline.weight(.semibold))
                            HStack(spacing: 8) {
                                Button { showingPublish = true } label: {
                                    Label(tr("Publish", "Publiser"), systemImage: "person.2")
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                }.buttonStyle(.bordered)
                                Button { Task { await findForwardReference() } } label: {
                                    Label(tr("Send to friend", "Send til venn"), systemImage: "paperplane")
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                }.buttonStyle(.bordered).disabled(forwarding)
                            }.font(.subheadline)
                        }
                    }
                }
                .padding(18).frame(maxWidth: 540).frame(maxWidth: .infinity)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { exportBar }
            .navigationTitle(tr("Share workout", "Del økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
            .onAppear {
                guard !initialized else { return }
                selected = payload.defaultFields
                format = ATHLTHWorkoutShareFormat(rawValue: savedFormat) ?? .story
                ink = ATHLTHWorkoutShareInk(rawValue: savedInk) ?? .light
                look = ATHLTHWorkoutShareLook(rawValue: savedLook) ?? .signature
                initialized = true
            }
            .onChange(of: format) { _, value in savedFormat = value.rawValue; editingPlacement = false; placement = .init() }
            .onChange(of: ink) { _, value in savedInk = value.rawValue }
            .onChange(of: look) { _, value in savedLook = value.rawValue }
            .task(id: photoSelection) { await loadPhoto() }
            .sheet(isPresented: $showingPublish) { WorkoutPublishView(initialWorkoutID: payload.workoutID, initialVisibility: .friends) }
            .sheet(isPresented: Binding(get: { forwardReference != nil }, set: { if !$0 { forwardReference = nil } })) {
                if let forwardReference { ATHLTHActivityForwardSheet(activityID: forwardReference) }
            }
            .confirmationDialog(tr("Share image", "Del bilde"), isPresented: $showingDestinations, titleVisibility: .visible) {
                Button(tr("Share to apps…", "Del til apper…")) { sharePNG() }
                Button(tr("Save current image", "Lagre bildet i Bilder")) { Task { await savePNG() } }
                Button(tr("Copy transparent sticker", "Kopier transparent sticker")) { copyPNG(formatOverride: .sticker) }
                if format != .square {
                    ForEach(ATHLTHStoryPlatform.allCases, id: \.rawValue) { platform in
                        if platform.configuredID != nil {
                            Button(format == .sticker
                                ? tr("Sticker to", "Sticker til") + " " + platform.appName
                                : tr("Story to", "Story til") + " " + platform.appName) {
                                Task { await shareDirectly(to: platform) }
                            }
                        }
                    }
                }
                if format == .story {
                    Button(tr("Save Story and open Instagram", "Lagre Story og åpne Instagram")) {
                        Task { await savePNG(opening: .instagram) }
                    }
                    Button(tr("Save Story and open Snapchat", "Lagre Story og åpne Snapchat")) {
                        Task { await savePNG(opening: .snapchat) }
                    }
                } else {
                    Button(tr("Switch to Story format", "Bytt til Story-format")) { format = .story }
                }
                Button(tr("Cancel", "Avbryt"), role: .cancel) {}
            } message: {
                Text(tr("Save and open lets you select the exported Story inside the social app.", "Lagre og åpne lar deg velge Story-bildet inne i den sosiale appen."))
            }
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
    }

    private var exportBar: some View {
        HStack(spacing: 10) {
            Button { copyPNG(formatOverride: .sticker) } label: {
                Label(tr("Copy sticker", "Kopier sticker"), systemImage: "square.on.square")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(ATHLTHTrainDesign.ink)
            }
            .buttonStyle(.bordered)
            Button {
                showingDestinations = true
            } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(.white) }
                    else { Image(systemName: "square.and.arrow.up") }
                    Text(tr("Share", "Del"))
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(.white)
            }.buttonStyle(.borderedProminent).tint(ATHLTHTrainDesign.bronze)
        }
        .disabled(busy)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .frame(maxWidth: 540).frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private var customizationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Design", "Design")).font(.headline)
                Spacer()
                Button(tr("Reset", "Nullstill")) {
                    look = .signature; background = .photo; placement = .init()
                    selected = payload.defaultFields; ink = .light; fitPhoto = false
                    includeMuscles = false; muscleImage = nil
                }.font(.caption.weight(.semibold))
            }

            Picker(tr("Style", "Stil"), selection: $look) {
                ForEach(ATHLTHWorkoutShareLook.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)

            if format == .sticker {
                Picker(tr("Sticker color", "Stickerfarge"), selection: $ink) {
                    ForEach(ATHLTHWorkoutShareInk.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Text(tr("The copied sticker contains only the logo and selected statistics.", "Stickeren inneholder kun logoen og valgt statistikk."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker(tr("Background", "Bakgrunn"), selection: $background) {
                    ForEach(ATHLTHWorkoutShareBackground.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                if background == .photo {
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $photoSelection, matching: .images) {
                            Label(photo == nil ? tr("Choose your photo", "Velg eget bilde") : tr("Replace photo", "Bytt bilde"), systemImage: "photo")
                                .font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        if photoLoading { ProgressView() }
                        if photo != nil {
                            Button(tr("Remove", "Fjern")) { photoSelection = nil; photo = nil; fitPhoto = false }
                                .font(.caption.weight(.semibold))
                        }
                    }
                    if photo != nil {
                        Toggle(tr("Show entire photo", "Vis hele bildet"), isOn: $fitPhoto)
                            .font(.subheadline)
                    }
                }
                if editingPlacement {
                    Text(tr("Drag or pinch to position your statistics. Tap Done to stop editing.", "Dra eller klyp på bildet for å plassere statistikken. Trykk Ferdig når du er klar."))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(tr("Size", "Størrelse")).font(.subheadline)
                        Slider(value: $placement.scale, in: 0.45...1)
                        Button { placement = .init() } label: { Image(systemName: "arrow.counterclockwise") }
                            .accessibilityLabel(tr("Reset placement", "Nullstill plassering"))
                    }
                    HStack {
                        ForEach([0.0, 0.5, 1.0], id: \.self) { alignment in
                            Button {
                                placement.y = CGFloat(alignment)
                            } label: {
                                Text(alignment == 0 ? tr("Top", "Topp") : alignment == 0.5 ? tr("Middle", "Midt") : tr("Bottom", "Bunn"))
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                            }.buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 18))
    }

    private var metricSettingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup(isExpanded: $showMetricSettings) {
                HStack {
                    Button(tr("Essentials", "Nøkkeltall")) { selected = payload.defaultFields }
                        .buttonStyle(.bordered)
                    Spacer()
                    Text(tr("Tap to select", "Trykk for å velge")).font(.caption).foregroundStyle(.secondary)
                }.font(.caption.weight(.semibold)).padding(.top, 10)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(ATHLTHWorkoutSharePayload.Field.allCases.filter { payload.metrics[$0] != nil }) { field in
                        metricChoice(field)
                    }
                }.padding(.top, 6)
                if !payload.muscleGroups.isEmpty {
                    Toggle(tr("Muscle groups", "Muskelgrupper"), isOn: $includeMuscles)
                        .font(.subheadline).padding(.top, 8)
                        .onChange(of: includeMuscles) { _, enabled in
                            muscleImage = enabled ? ATHLTHShareMusclePreview.image(groups: payload.muscleGroups) : nil
                        }
                }
                if payload.metrics.keys.contains(where: { $0.isOptionalHealthData }) {
                    Text(tr("Pulse and calories are only included if you select them.", "Puls og kalorier tas kun med hvis du velger dem."))
                        .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                }
            } label: {
                HStack {
                    Text(tr("Statistics", "Statistikk")).font(.headline)
                    Spacer()
                    Text("\(selected.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 18))
    }

    private func metricChoice(_ field: ATHLTHWorkoutSharePayload.Field) -> some View {
        let isSelected = selected.contains(field)
        return Button {
            if isSelected { selected.remove(field) } else { selected.insert(field) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(field.title).font(.caption).lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? ATHLTHTrainDesign.bronze : .secondary)
                }
                Text(payload.metrics[field] ?? "")
                    .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(ATHLTHTrainDesign.ink)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(
                    isSelected ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.rule.opacity(0.35), lineWidth: isSelected ? 1.2 : 0.7)
            }
        }.buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var previewHeight: CGFloat {
        format == .sticker ? ATHLTHWorkoutShareCanvas.contentHeight(
            fieldCount: selected.intersection(Set(payload.metrics.keys)).count, muscle: muscleImage != nil) + 20 : format.height
    }

    private var preview: some View {
        GeometryReader { geometry in
            let width: CGFloat = format == .sticker ? 330 : 360
            let factor = min(geometry.size.width / width, geometry.size.height / previewHeight)
            let height = ATHLTHWorkoutShareCanvas.contentHeight(fieldCount: selected.intersection(Set(payload.metrics.keys)).count,
                                                               muscle: muscleImage != nil) + 16
            let scaled = ATHLTHWorkoutSharePlacement(x: placement.x, y: placement.y, scale: placement.scale * magnification).normalized
            let moving = scaled.translated(by: CGSize(width: drag.width / max(factor, 0.001), height: drag.height / max(factor, 0.001)),
                                           canvasHeight: previewHeight, contentHeight: height, story: format == .story)
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo,
                placement: moving, muscleImage: muscleImage, look: look, background: background, fitPhoto: fitPhoto)
                .environment(\.dynamicTypeSize, .large)
                .scaleEffect(factor)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 8)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        placement = placement.translated(by: CGSize(width: value.translation.width / max(factor, 0.001),
                                                                       height: value.translation.height / max(factor, 0.001)),
                                                         canvasHeight: previewHeight, contentHeight: height, story: format == .story)
                    }, including: editingPlacement ? .all : .none)
                .simultaneousGesture(MagnifyGesture()
                    .updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { value in placement.scale *= value.magnification; placement = placement.normalized },
                    including: editingPlacement ? .all : .none)
        }
        .frame(height: format == .story ? 420 : format == .square ? 300 : min(320, previewHeight))
        .background(format == .sticker && ink == .light ? Color(red: 0.17, green: 0.23, blue: 0.30) : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel(tr("Image preview", "Forhåndsvisning av bildet"))
    }

    @MainActor private func findForwardReference() async {
        guard !forwarding, session.signedIn, let owner = SupabaseSocialService().currentUserID,
              owner == session.profile.userID else { return }
        forwarding = true
        defer { forwarding = false }
        do {
            guard let record = try await SupabaseSocialService().workoutActivity(for: payload.workoutID),
                  record.actorID == owner, ["friends", "public"].contains(record.visibility),
                  session.profile.userID == owner, !Task.isCancelled else {
                notice = tr("Share the workout in ATHLTH first to send its reference.", "Del økten i ATHLTH først for å sende den til en venn.")
                return
            }
            forwardReference = record.id
        } catch { notice = tr("Could not find the shared workout.", "Kunne ikke finne den delte økten.") }
    }

    @MainActor private func png(formatOverride: ATHLTHWorkoutShareFormat? = nil) -> Data? {
        ATHLTHWorkoutShareRenderer.png(payload: payload, selected: selected,
            format: formatOverride ?? format, ink: ink, photo: photo, placement: placement, muscleImage: muscleImage,
            look: look, background: background, fitPhoto: fitPhoto)
    }

    private func sharePNG() {
        guard !busy, session.signedIn,
              let data = png(), let image = UIImage(data: data) else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet."); return
        }
        exported = .init(image: image)
    }

    private func copyPNG(formatOverride: ATHLTHWorkoutShareFormat? = nil) {
        guard !busy, session.signedIn, let data = png(formatOverride: formatOverride) else { notice = tr("Could not create image.", "Kunne ikke lage bildet."); return }
        UIPasteboard.general.setItems([[UTType.png.identifier: data]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(900)])
        notice = tr("Transparent sticker copied. Paste in an app that supports images.", "Transparent sticker kopiert. Lim inn i en app som støtter bilder.")
    }

    /// Launch the platform's editor, not a posting API. Only the platform
    /// can confirm import and the athlete explicitly publishes in its UI.
    @MainActor private func shareDirectly(to platform: ATHLTHStoryPlatform) async {
        guard !busy, session.signedIn, format != .square, let id = platform.configuredID else { return }
        saving = true
        defer { saving = false }
        let owner = session.profile.userID
        let exportFormat = format
        guard var data = png() else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet."); return
        }
        var width = 200, height = 120
        if platform == .snapchat && exportFormat == .sticker {
            guard let smaller = ATHLTHStoryTransfer.snapStickerPNG(data),
                  let image = UIImage(data: smaller) else {
                notice = tr("Sticker is too large. Use Copy sticker or Story instead.", "Stickeren er for stor. Bruk Kopier sticker eller Story i stedet.")
                return
            }
            data = smaller
            let longest = max(image.size.width, image.size.height)
            width = max(1, Int((image.size.width / longest * 240).rounded()))
            height = max(1, Int((image.size.height / longest * 240).rounded()))
        }

        let transfer = ATHLTHStoryTransfer(platform: platform, clientID: id, format: exportFormat,
            png: data, stickerWidth: width, stickerHeight: height, ink: ink)
        guard let initialURL = transfer.destinationURL(), UIApplication.shared.canOpenURL(initialURL) else {
            notice = platform.appName + " " + tr("is not available. Use Share, Copy sticker or Save to Photos instead.",
                                                  "er ikke tilgjengelig. Bruk Del, Kopier sticker eller Lagre i Bilder i stedet.")
            return
        }
        guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
        let pasteboard = UIPasteboard.general
        pasteboard.setItems([transfer.pasteboardItem], options: [.localOnly: true,
            .expirationDate: Date().addingTimeInterval(5 * 60)])
        let changeCount = pasteboard.changeCount
        let opened: Bool
        if let url = transfer.destinationURL(changeCount: changeCount) {
            opened = await UIApplication.shared.open(url)
        } else {
            opened = false
        }
        if !opened {
            // Don't erase something copied by the user or another app while
            // the OS was resolving the share destination.
            if pasteboard.changeCount == changeCount { pasteboard.setItems([], options: [:]) }
            if session.signedIn, session.profile.userID == owner {
                notice = tr("Could not open the Story editor. Use Share or Save to Photos instead.",
                            "Kunne ikke åpne Story-editoren. Bruk Del eller Lagre i Bilder i stedet.")
            }
        }
    }

    @MainActor private func savePNG(opening destination: ATHLTHStoryPlatform? = nil) async {
        guard !busy, session.signedIn, destination == nil || format == .story else { return }
        saving = true
        defer { saving = false }
        guard let data = png() else { notice = tr("Could not create image.", "Kunne ikke lage bildet."); return }
        let owner = session.profile.userID
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
        guard status == .authorized || status == .limited else {
            notice = tr("Allow adding images in Settings to save to Photos.", "Tillat å legge til bilder i Innstillinger for å lagre i Bilder."); return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = UTType.png.identifier
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: options)
            }
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
            if let destination {
                // This is deliberately save + launch, not an undocumented
                // direct posting API. The user chooses the saved photo in the
                // destination app. No app is opened before saving succeeds.
                if let url = destination.openAppURL, UIApplication.shared.canOpenURL(url),
                   await UIApplication.shared.open(url) {
                    return
                }
                notice = tr("Image saved to Photos. Open", "Bildet er lagret i Bilder. Åpne") +
                    " " + destination.appName + " " + tr("and choose it there.", "og velg bildet der.")
            } else {
                notice = tr("Image saved to Photos.", "Bildet er lagret i Bilder.")
            }
        } catch { notice = tr("Could not save image.", "Kunne ikke lagre bildet.") }
    }

    @MainActor private func loadPhoto() async {
        guard let item = photoSelection else { photoLoading = false; return }
        photoLoading = true
        defer { if photoSelection == item { photoLoading = false } }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  !Task.isCancelled, photoSelection == item,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1920
                  ] as CFDictionary) else {
                if !Task.isCancelled && photoSelection == item { notice = tr("Could not load photo.", "Kunne ikke hente bildet.") }
                return
            }
            photo = UIImage(cgImage: cg)
            background = .photo
            fitPhoto = false
            if format == .sticker { format = .story }
        } catch {
            if !Task.isCancelled && photoSelection == item { notice = tr("Could not load photo.", "Kunne ikke hente bildet.") }
        }
    }
}
