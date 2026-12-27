import SwiftUI

/// One place on the profile's gear card: what is shown there now, the other
/// gear of the same kind to swap to, and adding something new.
struct ATHLTHGearSheet: View {
    let category: ProfileGearCategory

    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    /// The item being saved, so only that row shows progress.
    @State private var saving: UUID?
    @State private var removing = false
    @State private var changes = 0

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var shown: ProfileGearItem? {
        gear.items.first { $0.category == category && $0.isFeatured }
    }
    private var others: [ProfileGearItem] {
        gear.items(in: category).filter { gear.isActive($0) && !$0.isFeatured }
    }
    private var busy: Bool { saving != nil || removing }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let shown {
                        current(shown)
                        ATHLTHGearStandardToggle(item: shown)
                    }

                    if !others.isEmpty {
                        Text(shown == nil ? tr("Choose for your profile", "Velg til profilen") : tr("Swap for another", "Bytt mot en annen"))
                            .font(.athlthProfileCardTitle)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .padding(.top, 8)
                        ForEach(others) { item in
                            Button { choose(item) } label: { row(item) }
                                .buttonStyle(.plain)
                                .disabled(busy)
                                .accessibilityHint(tr("Shows this on your profile", "Viser dette på profilen"))
                        }
                    } else if shown == nil {
                        ContentUnavailableView(tr("Nothing here yet", "Ingenting her ennå"), systemImage: category.systemImage)
                    }

                    if let error = gear.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { actions }
            .navigationTitle(category.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: changes)
        .sheet(isPresented: $adding) {
            NavigationStack { ProfileGearEditorView(category: category) }
                .environmentObject(gear)
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
    }

    private func current(_ item: ProfileGearItem) -> some View {
        NavigationLink { ProfileGearDetailView(item: item) } label: {
            HStack(spacing: 14) {
                thumb(item)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.headline).multilineTextAlignment(.leading)
                    Text(tr("On your profile · See details", "Vises på profilen · Se detaljer"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthTrainPaper()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private func row(_ item: ProfileGearItem) -> some View {
        HStack(spacing: 14) {
            thumb(item)
            Text(item.name)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if saving == item.id {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: shown == nil ? "plus" : "arrow.left.arrow.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .contentShape(Rectangle())
    }

    private func thumb(_ item: ProfileGearItem) -> some View {
        let details = gear.details(for: item)
        return ProfileGearThumb(item: item, brand: details?.brand, model: details?.model)
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button { adding = true } label: {
                Label(tr("Add new", "Legg til ny"), systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.surface)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHPlanDesign.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .accessibilityIdentifier("athlth-gear-add")
            if shown != nil {
                Button(tr("Remove from profile", "Fjern fra profilen")) { hide() }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(minHeight: 32)
            }
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(ATHLTHPlanDesign.canvas)
    }

    private func choose(_ item: ProfileGearItem) {
        guard !busy else { return }
        saving = item.id
        Task { @MainActor in
            await gear.setFeatured(item)
            saving = nil
            if shown?.id == item.id { changes += 1 }
        }
    }

    private func hide() {
        guard !busy else { return }
        removing = true
        Task { @MainActor in
            await gear.hideFromProfile(category)
            removing = false
            if shown == nil { dismiss() }
        }
    }
}

/// Makes one item what new workouts start with in its category.
struct ATHLTHGearStandardToggle: View {
    let item: ProfileGearItem

    @EnvironmentObject private var gear: ProfileGearStore
    @State private var saving = false

    private var current: ProfileGearItem {
        gear.items.first { $0.id == item.id } ?? item
    }

    var body: some View {
        if gear.isActive(current) {
            Toggle(isOn: Binding(
                get: { gear.isStandard(current) },
                set: { value in
                    saving = true
                    Task { @MainActor in
                        await gear.setStandard(current, value)
                        saving = false
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.category == .shoes
                        ? ATHLTHLocalization.choose(english: "Standard running shoe", norwegian: "Standard løpesko")
                        : ATHLTHLocalization.choose(english: "Use as standard", norwegian: "Bruk som standard"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(current.category == .shoes
                        ? ATHLTHLocalization.choose(english: "Chosen in new runs", norwegian: "Velges i nye løpeøkter")
                        : ATHLTHLocalization.choose(english: "Chosen in new workouts", norwegian: "Velges i nye økter"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .disabled(saving)
            .padding(14)
            .athlthTrainPaper()
            .accessibilityIdentifier("athlth-gear-standard")
        }
    }
}

/// An empty place on the profile, the same size as a gear tile.
struct ATHLTHGearEmptyTile: View {
    let category: ProfileGearCategory

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
            Text(category.shortTitle)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 56)
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Add \(category.shortTitle)", norwegian: "Legg til \(category.shortTitle)"))
        .accessibilityAddTraits(.isButton)
    }
}
