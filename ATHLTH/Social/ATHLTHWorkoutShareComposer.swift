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

    let title: String
    let artwork: String
    let metrics: [Field: String]

    var defaultFields: Set<Field> {
        Set(metrics.keys.filter { !$0.isOptionalHealthData })
    }

    init(workout: SocialPublishableWorkout, averageHeartRate: Double? = nil, completedSets: Int? = nil) {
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
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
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
        .sheet(isPresented: $showing) {
            ATHLTHWorkoutShareComposer(payload: payload)
        }
    }
}

enum ATHLTHWorkoutShareFormat: String, CaseIterable, Identifiable {
    case sticker, story
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sticker: ATHLTHLocalization.choose(english: "Transparent", norwegian: "Transparent")
        case .story: ATHLTHLocalization.choose(english: "Story image", norwegian: "Story-bilde")
        }
    }
    var height: CGFloat { self == .sticker ? 320 : 640 }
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
private struct ATHLTHShareOfficialBrand: View {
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

private struct ATHLTHWorkoutShareCanvas: View {
    let payload: ATHLTHWorkoutSharePayload
    let selected: Set<ATHLTHWorkoutSharePayload.Field>
    let format: ATHLTHWorkoutShareFormat
    let ink: ATHLTHWorkoutShareInk
    let photo: UIImage?

    private var fields: [ATHLTHWorkoutSharePayload.Field] {
        ATHLTHWorkoutSharePayload.Field.allCases.filter { selected.contains($0) && payload.metrics[$0] != nil }
    }

    private var contentInk: Color { format == .story ? .white : ink.color }

    var body: some View {
        ZStack(alignment: .bottom) {
            if format == .story {
                Group {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        Image(payload.artwork).resizable().scaledToFill()
                    }
                }
                .frame(width: 360, height: 640)
                .clipped()
                LinearGradient(stops: [.init(color: .clear, location: 0.15),
                                       .init(color: .black.opacity(0.20), location: 0.42),
                                       .init(color: Color(red: 0.07, green: 0.12, blue: 0.19).opacity(0.96), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            statistics
                .padding(.horizontal, 25)
                .padding(.bottom, format == .story ? 56 : 10)
                .frame(maxWidth: .infinity)
        }
        .frame(width: 360, height: format.height)
        .clipped()
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHShareOfficialBrand(ink: contentInk)
            Text(payload.title.uppercased())
                .font(.system(size: 12, weight: .semibold)).tracking(1.7)
                .lineLimit(1).minimumScaleFactor(0.65)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .leading),
                                GridItem(.flexible(), alignment: .leading)], spacing: 9) {
                ForEach(fields) { field in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(payload.metrics[field] ?? "")
                            .font(.system(size: 23, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.55)
                        Text(field.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .foregroundStyle(contentInk)
    }
}

@MainActor
enum ATHLTHWorkoutShareRenderer {
    static func png(payload: ATHLTHWorkoutSharePayload,
                    selected: Set<ATHLTHWorkoutSharePayload.Field>,
                    format: ATHLTHWorkoutShareFormat, ink: ATHLTHWorkoutShareInk,
                    photo: UIImage? = nil) -> Data? {
        let renderer = ImageRenderer(content:
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo)
                .environment(\.dynamicTypeSize, .large)
                .environment(\.colorScheme, .light))
        renderer.scale = format.scale
        renderer.isOpaque = format == .story
        return renderer.uiImage?.pngData()
    }
}

private struct ATHLTHWorkoutShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ATHLTHWorkoutPNGActivitySheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ATHLTHWorkoutShareComposer: View {
    let payload: ATHLTHWorkoutSharePayload
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @State private var format: ATHLTHWorkoutShareFormat = .sticker
    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var selected: Set<ATHLTHWorkoutSharePayload.Field> = []
    @State private var initialized = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var exported: ATHLTHWorkoutShareFile?
    @State private var tempURL: URL?
    @State private var notice: String?
    @State private var saving = false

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
                    HStack {
                        Button { copyPNG() } label: {
                            Label(tr("Copy PNG", "Kopier PNG"), systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        Button { Task { await savePNG() } } label: {
                            Label(tr("Save image", "Lagre bilde"), systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }.font(.subheadline).buttonStyle(.bordered)
                    .disabled(saving)
                    Text(tr("The iOS sharing menu shows installed apps that accept images. Story sticker paste support depends on the destination app.",
                            "iOS-delingsmenyen viser installerte apper som tar imot bilder. Støtte for innliming av Story-sticker varierer mellom appene."))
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
                initialized = true
            }
            .task(id: photoSelection) { await loadPhoto() }
            .sheet(item: $exported, onDismiss: cleanup) { file in
                ATHLTHWorkoutPNGActivitySheet(url: file.url)
            }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) { notice = nil }
            }
            .onChange(of: session.profile.userID) { _, _ in dismiss() }
            .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        }
        .presentationDetents([.large])
    }

    private var preview: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 360, geometry.size.height / format.height)
            ATHLTHWorkoutShareCanvas(payload: payload, selected: selected, format: format, ink: ink, photo: photo)
                .environment(\.dynamicTypeSize, .large)
                .scaleEffect(scale)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: format == .sticker ? 270 : 420)
        .background(format == .sticker && ink == .light ? Color(red: 0.17, green: 0.23, blue: 0.30) : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel(tr("Image preview", "Forhåndsvisning av bildet"))
    }

    @MainActor private func png() -> Data? {
        ATHLTHWorkoutShareRenderer.png(payload: payload, selected: selected,
            format: format, ink: ink, photo: photo)
    }

    private func sharePNG() {
        guard !saving, exported == nil, let data = png() else {
            notice = tr("Could not create image.", "Kunne ikke lage bildet."); return
        }
        cleanup()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ATHLTHShare-" + UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent(format == .sticker ? "ATHLTH-sticker.png" : "ATHLTH-story.png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            tempURL = url
            exported = .init(url: url)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            notice = tr("Could not prepare image.", "Kunne ikke klargjøre bildet.")
        }
    }

    private func cleanup() {
        if let tempURL { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }
        tempURL = nil
    }

    private func copyPNG() {
        guard let data = png() else { notice = tr("Could not create image.", "Kunne ikke lage bildet."); return }
        UIPasteboard.general.setItems([[UTType.png.identifier: data]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(900)])
        notice = tr("PNG copied. Paste in an app that supports images.", "PNG kopiert. Lim inn i en app som støtter bilder.")
    }

    @MainActor private func savePNG() async {
        guard !saving else { return }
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
        guard let item = photoSelection else { return }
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
            format = .story
        } catch {
            if !Task.isCancelled && photoSelection == item { notice = tr("Could not load photo.", "Kunne ikke hente bildet.") }
        }
    }
}
