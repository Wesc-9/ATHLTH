import SwiftUI
import UIKit

/// The button occupies one small slot in the title row. The exercise clock
/// and recording owner are untouched by opening the read-only sheet.
struct WatchExerciseArtworkButton: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @ObservedObject private var connection = WatchRouteStore.shared
    let snapshot: WatchStrengthSessionSnapshot
    var compact = false
    @State private var thumbnail: UIImage?
    @State private var loadedKey: Key?
    @State private var showing = false

    private struct Key: Equatable, Hashable {
        let owner: UUID?
        let workout: UUID
        let exercise: Int
        let library: UUID?
    }

    private var entry: WatchStrengthExerciseSummary? {
        snapshot.exerciseQueue?.first(where: { $0.index == snapshot.exerciseIndex })
    }

    private var key: Key {
        .init(owner: workout.exerciseArtworkOwnerID, workout: snapshot.workoutID,
              exercise: snapshot.exerciseIndex, library: entry?.libraryExerciseID)
    }

    private struct LoadRequest: Hashable {
        let key: Key
        let reachable: Bool
    }

    var body: some View {
        if key.owner != nil && (entry?.libraryExerciseID != nil || !(entry?.instructions ?? []).isEmpty) {
            Button { showing = true } label: {
                Group {
                    if loadedKey == key, let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(WatchTheme.metricAccent)
                    }
                }
                .frame(width: compact ? 28 : 36, height: compact ? 28 : 36)
                .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 7))
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(WatchTheme.border, lineWidth: 1)
                }
                .frame(minWidth: 40, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Exercise demonstration", norwegian: "Vis øvelsen"))
            .accessibilityHint(ATHLTHLocalization.choose(english: "Open larger images and instructions", norwegian: "Åpne større bilder og instruksjoner"))
            .accessibilityIdentifier("athlth-watch-exercise-artwork")
            .task(id: LoadRequest(key: key, reachable: connection.companionLinked)) {
                let requested = key
                if loadedKey == requested, thumbnail != nil { return }
                loadedKey = nil
                thumbnail = nil
                guard requested.library != nil else { return }
                let frames = await workout.requestCurrentExerciseArtwork(expanded: false)
                guard !Task.isCancelled, requested == key,
                      requested.owner == workout.exerciseArtworkOwnerID else { return }
                thumbnail = frames?.first.flatMap { UIImage(data: $0) }
                loadedKey = requested
            }
            // The task owns thumbnail state. Resetting it here as well could
            // erase a newly loaded cache hit during an exercise transition.
            .onChange(of: key) { _, _ in
                showing = false
            }
            .sheet(isPresented: $showing) {
                WatchExerciseArtworkDetail(
                    title: snapshot.exerciseName ?? snapshot.title,
                    instructions: entry?.instructions ?? [],
                    thumbnail: loadedKey == key ? thumbnail : nil,
                    ownerID: key.owner,
                    workoutID: key.workout,
                    exerciseIndex: key.exercise,
                    libraryID: key.library
                )
                .environmentObject(workout)
            }
        }
    }
}

private struct WatchExerciseArtworkDetail: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var connection = WatchRouteStore.shared
    let title: String
    let instructions: [String]
    let thumbnail: UIImage?
    let ownerID: UUID?
    let workoutID: UUID
    let exerciseIndex: Int
    let libraryID: UUID?
    @State private var images: [UIImage] = []
    @State private var loading = true
    @State private var selected = 0
    @State private var retry = 0

    private var isCurrent: Bool {
        guard let ownerID, workout.exerciseArtworkOwnerID == ownerID,
              connection.companionAccountID == ownerID,
              let snapshot = workout.strengthSession,
              snapshot.workoutID == workoutID, snapshot.exerciseIndex == exerciseIndex
        else { return false }
        return snapshot.exerciseQueue?.first(where: { $0.index == exerciseIndex })?.libraryExerciseID == libraryID
    }

    private struct LoadRequest: Hashable {
        let reachable: Bool
        let retry: Int
    }

    var body: some View {
        ScrollView {
            if isCurrent {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                    .foregroundStyle(WatchTheme.textPrimary)
                if !images.isEmpty {
                    Image(uiImage: images[min(selected, images.count - 1)])
                        .resizable().scaledToFit()
                        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            if value.translation.width < -20 {
                                selected = min(images.count - 1, selected + 1)
                            } else if value.translation.width > 20 {
                                selected = max(0, selected - 1)
                            }
                        })
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Movement step", norwegian: "Bevegelsessteg") + " \(selected + 1)")
                    if images.count > 1 {
                        HStack {
                            Button {
                                selected = max(0, selected - 1)
                            } label: {
                                Image(systemName: "chevron.left").frame(minWidth: 28, minHeight: 32)
                            }
                            .disabled(selected == 0)
                            .accessibilityLabel(ATHLTHLocalization.choose(english: "Previous image", norwegian: "Forrige bilde"))
                            Spacer(minLength: 2)
                            Text("\(selected + 1)/\(images.count)").font(.caption.monospacedDigit())
                            Spacer(minLength: 2)
                            Button {
                                selected = min(images.count - 1, selected + 1)
                            } label: {
                                Image(systemName: "chevron.right").frame(minWidth: 28, minHeight: 32)
                            }
                            .disabled(selected == images.count - 1)
                            .accessibilityLabel(ATHLTHLocalization.choose(english: "Next image", norwegian: "Neste bilde"))
                        }
                        .buttonStyle(.bordered)
                    }
                } else if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFit()
                        .frame(maxWidth: .infinity)
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if images.isEmpty && libraryID != nil {
                    Text(ATHLTHLocalization.choose(english: "No larger images available. You can retry when connected to iPhone.", norwegian: "Ingen større bilder tilgjengelig. Du kan prøve igjen når klokken er koblet til iPhone."))
                        .font(.caption2).foregroundStyle(WatchTheme.textSecondary)
                    Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen")) {
                        retry += 1
                    }.buttonStyle(.bordered)
                }
                ForEach(Array(instructions.prefix(3).enumerated()), id: \.offset) { _, instruction in
                    Text(instruction).font(.caption)
                        .foregroundStyle(WatchTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(ATHLTHLocalization.choose(english: "Back to workout", norwegian: "Tilbake til økten")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent).tint(WatchTheme.accentDeep)
            }
            .padding(6)
            }
        }
        .background(WatchTheme.canvas)
        .onAppear { if !isCurrent { dismiss() } }
        .task(id: LoadRequest(reachable: connection.companionLinked, retry: retry)) {
            guard images.isEmpty, isCurrent else { return }
            await load()
        }
        .onChange(of: isCurrent) { _, current in
            if !current {
                images = []
                dismiss()
            }
        }
    }

    @MainActor
    private func load() async {
        guard libraryID != nil else { loading = false; return }
        loading = true
        let frames = await workout.requestCurrentExerciseArtwork(expanded: true)
        guard !Task.isCancelled, isCurrent else { return }
        images = (frames ?? []).compactMap { UIImage(data: $0) }
        selected = 0
        loading = false
    }
}
