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

    private var fields: [ATHLTHWorkoutSharePayload.Field] {
        ATHLTHWorkoutSharePayload.Field.allCases.filter { selected.contains($0) && payload.metrics[$0] != nil }
    }

    static func contentHeight(fieldCount: Int, muscle: Bool) -> CGFloat {
        68 + CGFloat((fieldCount + 1) / 2) * 52 + (muscle ? 92 : 0)
    }

    private var contentHeight: CGFloat { Self.contentHeight(fieldCount: fields.count, muscle: muscleImage != nil) }
    private var height: CGFloat { format == .sticker ? contentHeight + 20 : format.height }
    private var contentInk: Color { format == .sticker ? ink.color : .white }

    var body: some View {
        ZStack {
            if format != .sticker {
                Group {
                    if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                    else { Image(payload.artwork).resizable().scaledToFill() }
                }
                .frame(width: 360, height: height)
                .clipped()
                statistics
                    .padding(8)
                    .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 14))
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
                .font(.system(size: 23, weight: .semibold))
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
                    muscleImage: UIImage? = nil) -> Data? {
        let renderer = ImageRenderer(content:
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo,
                placement: placement, muscleImage: muscleImage)
                .environment(\.dynamicTypeSize, .large)
                .environment(\.colorScheme, .light))
        renderer.scale = format.scale
        renderer.isOpaque = format != .sticker
        return renderer.uiImage?.pngData()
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
    @GestureState private var drag: CGSize = .zero
    @GestureState private var magnification: CGFloat = 1
    @AppStorage("athlth.share.format") private var savedFormat = ATHLTHWorkoutShareFormat.story.rawValue
    @AppStorage("athlth.share.ink") private var savedInk = ATHLTHWorkoutShareInk.light.rawValue
    @State private var showingPublish = false
    @State private var forwardReference: UUID?
    @State private var forwarding = false

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker(tr("Format", "Format"), selection: $format) {
                        ForEach(ATHLTHWorkoutShareFormat.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)

                    preview
                    if format == .sticker {
                        Picker(tr("Text color", "Tekstfarge"), selection: $ink) {
                            ForEach(ATHLTHWorkoutShareInk.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                        Text(tr("Copy the transparent PNG, then paste it where supported. Or create a Story image using your own photo.",
                                "Kopier den transparente PNG-en og lim den inn der det støttes. Eller lag et Story-bilde med ditt eget foto."))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        HStack {
                            PhotosPicker(selection: $photoSelection, matching: .images) {
                                Label(tr("Choose photo", "Velg eget bilde"), systemImage: "photo")
                            }
                            if photo != nil {
                                Spacer()
                                Button(tr("Remove", "Fjern")) { photoSelection = nil; photo = nil }
                            }
                        }.font(.subheadline)
                    }

                    if format != .sticker {
                        Toggle(tr("Move and resize statistics", "Flytt og skaler statistikken"), isOn: $editingPlacement)
                            .font(.subheadline)
                        if editingPlacement {
                            Text(tr("Drag or pinch the preview. Turn off editing to scroll.", "Dra eller klyp i forhåndsvisningen. Slå av redigering for å scrolle."))
                                .font(.caption).foregroundStyle(.secondary)
                            Button(tr("Reset placement", "Nullstill plassering")) { placement = .init() }
                                .font(.caption.weight(.semibold))
                        }
                        if photoLoading { ProgressView() }
                    }
                    if !payload.muscleGroups.isEmpty {
                        Toggle(tr("Muscle groups", "Muskelgrupper"), isOn: $includeMuscles)
                            .font(.subheadline)
                            .onChange(of: includeMuscles) { _, enabled in
                                muscleImage = enabled ? ATHLTHShareMusclePreview.image(groups: payload.muscleGroups) : nil
                            }
                    }
                    Text(tr("Show in image", "Vis i bildet")).font(.headline)
                    VStack(spacing: 8) {
                        ForEach(ATHLTHWorkoutSharePayload.Field.allCases.filter { payload.metrics[$0] != nil }) { field in
                            Toggle(isOn: Binding(get: { selected.contains(field) }, set: { enabled in
                                if enabled { selected.insert(field) } else { selected.remove(field) }
                            })) {
                                HStack {
                                    Text(field.title)
                                    Spacer()
                                    Text(payload.metrics[field] ?? "").foregroundStyle(.secondary)
                                }.font(.subheadline)
                            }
                        }
                    }
                    Text(tr("Heart rate and calories are off by default. No location, account name or GPS route is exported.",
                            "Puls og kalorier er av som standard. Ingen posisjon, kontonavn eller GPS-rute eksporteres."))
                        .font(.caption).foregroundStyle(.secondary)
                    Button { sharePNG() } label: {
                        Label(tr("Share image", "Del bilde"), systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTrainDesign.bronze)
                    .disabled(saving || photoLoading || exported != nil)
                    if format == .sticker {
                        Button {
                            format = .story
                        } label: {
                            Label(tr("Create Instagram / Snapchat story image", "Lag Story-bilde til Instagram / Snapchat"), systemImage: "photo.on.rectangle")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                    }
                    HStack {
                        Button { copyPNG() } label: {
                            Label(tr("Copy PNG", "Kopier PNG"), systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        Button { Task { await savePNG() } } label: {
                            Label(tr("Save to Photos", "Lagre i Bilder"), systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }.font(.subheadline).buttonStyle(.bordered)
                    .disabled(saving || photoLoading || exported != nil)
                    if session.signedIn {
                        Button { showingPublish = true } label: {
                            Label(tr("Publish in ATHLTH", "Del i ATHLTH"), systemImage: "person.2")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        Button { Task { await findForwardReference() } } label: {
                            Label(tr("Send to friend", "Send til venn"), systemImage: "paperplane")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered).disabled(forwarding)
                    }
                    Text(tr("For Instagram or Snapchat, use Story format with a photo. If the app is not in the share menu, save to Photos and select the image inside that app. Transparent sticker paste support varies.",
                            "Til Instagram eller Snapchat: bruk Story-format med bilde. Hvis appen ikke vises i delingsmenyen, lagre i Bilder og velg bildet inne i appen. Støtte for transparente klistremerker varierer."))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(18).frame(maxWidth: 540).frame(maxWidth: .infinity)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Share workout", "Del økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
            .onAppear {
                guard !initialized else { return }
                selected = payload.defaultFields
                format = ATHLTHWorkoutShareFormat(rawValue: savedFormat) ?? .story
                ink = ATHLTHWorkoutShareInk(rawValue: savedInk) ?? .light
                initialized = true
            }
            .onChange(of: format) { _, value in savedFormat = value.rawValue; editingPlacement = false; placement = .init() }
            .onChange(of: ink) { _, value in savedInk = value.rawValue }
            .task(id: photoSelection) { await loadPhoto() }
            .sheet(isPresented: $showingPublish) { WorkoutPublishView(initialWorkoutID: payload.workoutID, initialVisibility: .friends) }
            .sheet(isPresented: Binding(get: { forwardReference != nil }, set: { if !$0 { forwardReference = nil } })) {
                if let forwardReference { ATHLTHActivityForwardSheet(activityID: forwardReference) }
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

    private var previewHeight: CGFloat {
        format == .sticker ? ATHLTHWorkoutShareCanvas.contentHeight(
            fieldCount: selected.intersection(Set(payload.metrics.keys)).count, muscle: muscleImage != nil) + 20 : format.height
    }

    private var preview: some View {
        GeometryReader { geometry in
            let width: CGFloat = format == .sticker ? 330 : 360
            let factor = min(geometry.size.width / width, geometry.size.height / previewHeight)
            let moving = ATHLTHWorkoutSharePlacement(
                x: placement.x + drag.width / max(20, 360 * factor - 310 * placement.scale * factor),
                y: placement.y + drag.height / max(20, (previewHeight - 130) * factor),
                scale: placement.scale * magnification).normalized
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo,
                placement: moving, muscleImage: muscleImage)
                .environment(\.dynamicTypeSize, .large)
                .scaleEffect(factor)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 8)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        placement.x += value.translation.width / max(20, 360 * factor - 310 * placement.scale * factor)
                        placement.y += value.translation.height / max(20, (previewHeight - 130) * factor)
                        placement = placement.normalized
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

    @MainActor private func png() -> Data? {
        ATHLTHWorkoutShareRenderer.png(payload: payload, selected: selected,
            format: format, ink: ink, photo: photo, placement: placement, muscleImage: muscleImage)
    }

    private func sharePNG() {
        guard !saving, !photoLoading, exported == nil,
              let data = png(), let image = UIImage(data: data) else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet."); return
        }
        exported = .init(image: image)
    }

    private func copyPNG() {
        guard !saving, !photoLoading, let data = png() else { notice = tr("Could not create image.", "Kunne ikke lage bildet."); return }
        UIPasteboard.general.setItems([[UTType.png.identifier: data]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(900)])
        notice = tr("PNG copied. Paste in an app that supports images.", "PNG kopiert. Lim inn i en app som støtter bilder.")
    }

    @MainActor private func savePNG() async {
        guard !saving, !photoLoading else { return }
        saving = true
        defer { saving = false }
        guard let data = png() else { notice = tr("Could not create image.", "Kunne ikke lage bildet."); return }
        let owner = session.profile.userID
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard !Task.isCancelled, session.profile.userID == owner else { return }
        guard status == .authorized || status == .limited else {
            notice = tr("Allow adding images in Settings to save to Photos.", "Tillat å legge til bilder i Innstillinger for å lagre i Bilder."); return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            notice = tr("Image saved.", "Bildet er lagret.")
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
            if format == .sticker { format = .story }
        } catch {
            if !Task.isCancelled && photoSelection == item { notice = tr("Could not load photo.", "Kunne ikke hente bildet.") }
        }
    }
}
