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
    /// Set after "Swap": the list of other gear replaces the three choices.
    @State private var swapping = false

    /// Something is on the profile and the athlete has not asked to swap it.
    private var choosingAction: Bool { shown != nil && !swapping }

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
                    if let shown { current(shown) }

                    if let shown, choosingAction {
                        choices(shown)
                    } else if !others.isEmpty {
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
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !choosingAction { actions }
            }
            .navigationTitle(category.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if swapping {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Back", "Tilbake")) { swapping = false }
                    }
                }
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

    /// The gear on the profile, large.
    private func current(_ item: ProfileGearItem) -> some View {
        VStack(spacing: 8) {
            ProfileGearThumbnail(item: item, color: gear.details(for: item)?.colorName)
                .frame(maxWidth: .infinity)
                .frame(height: 118)
            Text(item.name)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .multilineTextAlignment(.center)
            Text(tr("On your profile", "Vises på profilen"))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(14)
        .frame(maxWidth: .infinity)
        .athlthTrainPaper()
        .accessibilityElement(children: .combine)
    }

    private func choices(_ item: ProfileGearItem) -> some View {
        VStack(spacing: 0) {
            Button { swapping = true } label: {
                choiceRow(tr("Swap", "Bytt ut"),
                          tr("Choose other gear or add new", "Velg annet utstyr eller legg til nytt"),
                          icon: "arrow.left.arrow.right")
            }
            .accessibilityIdentifier("athlth-gear-swap")
            Divider().padding(.leading, 52)
            NavigationLink { ProfileGearDetailView(item: item) } label: {
                choiceRow(tr("Open", "Gå inn på"),
                          tr("Usage, details and editing", "Bruk, detaljer og redigering"),
                          icon: "arrow.up.right")
            }
            .accessibilityIdentifier("athlth-gear-open")
            Divider().padding(.leading, 52)
            Button { hide() } label: {
                choiceRow(tr("Remove", "Fjern"),
                          tr("From your profile. History is kept.", "Fra profilen. Historikken beholdes."),
                          icon: "minus.circle", destructive: true)
            }
            .accessibilityIdentifier("athlth-gear-remove")
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .athlthTrainPaper()
    }

    private func choiceRow(_ title: String, _ detail: String, icon: String,
                           destructive: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(destructive ? Color.red : ATHLTHPlanDesign.accentInk)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(destructive ? Color.red : ATHLTHPlanDesign.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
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
        return ProfileGearThumb(
            item: item, brand: details?.brand, model: details?.model,
            color: details?.colorName)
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
            if shown?.id == item.id {
                changes += 1
                swapping = false
            }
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
        .frame(maxWidth: .infinity, minHeight: 116, maxHeight: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Add \(category.shortTitle)", norwegian: "Legg til \(category.shortTitle)"))
        .accessibilityAddTraits(.isButton)
    }
}
