import SwiftUI

// Scoped to the My Gear management flow. The profile summary intentionally
// keeps its existing presentation and does not use these modifiers.
enum ATHLTHGearGhostStyle {
    static func tint(
        for category: ProfileGearCategory
    ) -> Color {
        switch category {
        case .watch: return ATHLTHTheme.recoveryBlue
        case .shoes: return ATHLTHTheme.vitality
        case .headphones: return ATHLTHTheme.accentDeep
        case .other: return ATHLTHTheme.premiumGold
        }
    }
}

private struct ATHLTHGearGhostCardModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(
                    cornerRadius: ATHLTHTheme.cornerRadius,
                    style: .continuous
                )
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.94),
                            tint.opacity(0.17),
                            Color.white.opacity(0.70)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .shadow(
                color: tint.opacity(0.07),
                radius: 9,
                y: 3
            )
    }
}

extension View {
    func athlthGearGhostCard(tint: Color) -> some View {
        modifier(ATHLTHGearGhostCardModifier(tint: tint))
    }
}

/// A tiny, offline product illustration for every catalog choice. These
/// silhouettes suggest the equipment type; they are not manufacturer photos.
/// They add no downloads, image caches or database columns.
enum ProfileGearCatalogVisualKind: Equatable {
    case runningShoe, watch, inEar, openEar, overEar, other

    static func resolve(
        category: ProfileGearCategory,
        brand: String,
        model: String
    ) -> Self {
        switch category {
        case .shoes:
            return .runningShoe
        case .watch:
            return .watch
        case .headphones:
            let text = (brand + " " + model).lowercased()
            if text.contains("openrun") || text.contains("openswim") ||
               text.contains("openfit") || text.contains("aerofit") ||
               text.contains("freeclip") || text.contains("linkbuds open") {
                return .openEar
            }
            if text.contains("max") && text.contains("airpods") ||
                text.contains("headphone") || text.contains("headphones") ||
                text.contains("wh-") || text.contains("h100") ||
                text.contains("px8") || text.contains("px7") ||
                text.contains("monitor") || text.contains("studio pro") ||
                text.contains("solo 4") || text.contains("ace") ||
                text.contains("space one") || text.contains("ult wear") ||
                text.contains("momentum 4") || text.contains("tune 770") {
                return .overEar
            }
            return .inEar
        case .other:
            return .other
        }
    }

    var symbolName: String {
        switch self {
        case .runningShoe: return "shoeprints.fill"
        case .watch: return "applewatch"
        case .inEar: return "earbuds"
        case .openEar: return "earpods"
        case .overEar: return "headphones"
        case .other: return "square.grid.2x2.fill"
        }
    }
}

struct ProfileGearCatalogThumbnail: View {
    let category: ProfileGearCategory
    let brand: String
    let model: String
    var size: CGFloat = 36

    private var kind: ProfileGearCatalogVisualKind {
        .resolve(category: category, brand: brand, model: model)
    }

    var body: some View {
        let tint = ATHLTHGearGhostStyle.tint(for: category)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white, tint.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(tint.opacity(0.13), lineWidth: 0.6)

            if kind == .runningShoe {
                RunningShoeIcon(color: tint)
                    .frame(width: size * 0.76, height: size * 0.51)
            } else {
                Image(systemName: kind.symbolName)
                    .font(.system(size: size * 0.49, weight: .medium))
                    .foregroundStyle(tint)
                    .symbolRenderingMode(.hierarchical)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Icon-only familiar product silhouettes. No image downloads or new binary
/// assets: a real uploaded photo still takes precedence in the management UI.
struct ProfileGearProductMark: View {
    let item: ProfileGearItem
    var size: CGFloat = 24

    private var symbol: String {
        switch item.category {
        case .watch:
            return "applewatch"
        case .headphones:
            let name = item.name.lowercased()
            if name.contains("airpods") {
                return "airpodspro"
            }
            if name.contains("buds") || name.contains("openfit") {
                return "earbuds"
            }
            return "headphones"
        case .shoes:
            return "shoeprints.fill"
        case .other:
            return "square.grid.2x2.fill"
        }
    }

    var body: some View {
        Group {
            if item.category == .shoes {
                RunningShoeIcon(
                    color: ATHLTHGearGhostStyle.tint(for: .shoes)
                )
                .frame(
                    width: size * 1.30,
                    height: size * 0.85
                )
            } else {
                Image(systemName: symbol)
                    .font(
                        .system(
                            size: size,
                            weight: .medium
                        )
                    )
                    .foregroundStyle(
                        ATHLTHGearGhostStyle.tint(
                            for: item.category
                        )
                    )
            }
        }
        .accessibilityHidden(true)
    }
}

struct RunningShoeIcon: View {
    var color: Color = ATHLTHTheme.accentDeep

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            ZStack {
                Path { path in
                    path.move(
                        to: CGPoint(
                            x: w * 0.10,
                            y: h * 0.64
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.35,
                            y: h * 0.39
                        ),
                        control1: CGPoint(
                            x: w * 0.16,
                            y: h * 0.61
                        ),
                        control2: CGPoint(
                            x: w * 0.23,
                            y: h * 0.43
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.57,
                            y: h * 0.53
                        ),
                        control1: CGPoint(
                            x: w * 0.43,
                            y: h * 0.37
                        ),
                        control2: CGPoint(
                            x: w * 0.46,
                            y: h * 0.50
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.91,
                            y: h * 0.66
                        ),
                        control1: CGPoint(
                            x: w * 0.68,
                            y: h * 0.57
                        ),
                        control2: CGPoint(
                            x: w * 0.82,
                            y: h * 0.58
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.87,
                            y: h * 0.79
                        ),
                        control1: CGPoint(
                            x: w * 0.96,
                            y: h * 0.70
                        ),
                        control2: CGPoint(
                            x: w * 0.94,
                            y: h * 0.77
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.18,
                            y: h * 0.79
                        )
                    )
                    path.addCurve(
                        to: CGPoint(
                            x: w * 0.10,
                            y: h * 0.64
                        ),
                        control1: CGPoint(
                            x: w * 0.11,
                            y: h * 0.78
                        ),
                        control2: CGPoint(
                            x: w * 0.07,
                            y: h * 0.72
                        )
                    )
                    path.closeSubpath()
                }
                .fill(color)

                Path { path in
                    path.move(
                        to: CGPoint(
                            x: w * 0.27,
                            y: h * 0.58
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.52,
                            y: h * 0.61
                        )
                    )
                    path.move(
                        to: CGPoint(
                            x: w * 0.34,
                            y: h * 0.51
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.55,
                            y: h * 0.55
                        )
                    )
                    path.move(
                        to: CGPoint(
                            x: w * 0.18,
                            y: h * 0.73
                        )
                    )
                    path.addLine(
                        to: CGPoint(
                            x: w * 0.87,
                            y: h * 0.73
                        )
                    )
                }
                .stroke(
                    Color.white.opacity(0.75),
                    style: StrokeStyle(
                        lineWidth: max(1.2, w * 0.045),
                        lineCap: .round
                    )
                )
            }
        }
        .aspectRatio(1.35, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct ProfileGearCategoryIcon: View {
    let category: ProfileGearCategory
    var size: CGFloat = 22
    var color: Color = ATHLTHTheme.accentDeep

    var body: some View {
        Group {
            if category == .shoes {
                RunningShoeIcon(color: color)
                    .frame(
                        width: size * 1.18,
                        height: size
                    )
            } else {
                Image(systemName: category.systemImage)
                    .font(
                        .system(
                            size: size,
                            weight: .medium
                        )
                    )
                    .foregroundStyle(color)
            }
        }
        .frame(width: size * 1.35, height: size * 1.35)
    }
}

struct WorkoutGearSelectionCard: View {
    @EnvironmentObject private var gear: ProfileGearStore

    @Binding var selectedGearIDs: Set<UUID>
    let activity: WorkoutActivity
    var compactInline = false
    @State private var isExpanded = false
    @State private var selectedCategory: ProfileGearCategory?

    private var eligibleItems: [ProfileGearItem] {
        gear.activeItems(for: activity)
    }

    private var selectedItems: [ProfileGearItem] {
        let ids = ATHLTHWorkoutGearSelectionPolicy.normalized(selectedGearIDs, items: gear.items)
        return eligibleItems.filter { ids.contains($0.id) }
    }

    private var selectionSummary: String {
        guard !selectedItems.isEmpty else {
            return tr("Optional · choose equipment", "Valgfritt · velg utstyr")
        }
        let names = selectedItems.prefix(2).map(\.name).joined(separator: " · ")
        return selectedItems.count > 2 ? names + " · +" + String(selectedItems.count - 2) : names
    }

    var body: some View {
        Group {
            if compactInline { inlineCard }
            else { standardCard }
        }
        .task {
            if gear.items.isEmpty && !gear.isLoading { await gear.refresh() }
            normalizeSelection()
        }
        .onChange(of: gear.items) { _, _ in normalizeSelection() }
        .onChange(of: selectedGearIDs) { _, _ in normalizeSelection() }
        .sheet(item: $selectedCategory) { category in
            equipmentPicker(category)
        }
    }

    private func normalizeSelection() {
        let normalized = ATHLTHWorkoutGearSelectionPolicy.normalized(selectedGearIDs, items: gear.items)
        if normalized != selectedGearIDs { selectedGearIDs = normalized }
    }

    private var standardCard: some View {
        ATHLTHPlanSurface(ghost: false, density: .compact) {
            Button {
                withAnimation(.easeInOut(duration: 0.20)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "shoeprints.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 40, height: 40)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 12)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "Equipment", norwegian: "Utstyr"
                        ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)

                        Text(selectionSummary)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 5)
                    Text(isExpanded
                        ? ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")
                        : ATHLTHLocalization.choose(english: "Change", norwegian: "Endre")
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Expand or collapse equipment for this workout",
                norwegian: "Vis eller skjul utstyr for denne økten"
            ))

            if isExpanded {
                Divider()
                    .overlay(ATHLTHPlanDesign.warmDivider)

                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "For this workout",
                        norwegian: "For denne økten"
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Spacer()
                    NavigationLink {
                        ProfileGearManagerView()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Manage", norwegian: "Administrer"
                            ),
                            systemImage: "slider.horizontal.3"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                }

                groupedGearChoices
                if !selectedGearIDs.isEmpty {
                    Button(tr("Clear selection", "Fjern alle")) { selectedGearIDs.removeAll() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var inlineCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.20)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "shoeprints.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 34, height: 34)
                        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Workout gear", "Utstyr for økten"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(selectionSummary)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? tr("Expanded", "Utvidet") : tr("Collapsed", "Lukket"))
            .accessibilityIdentifier("athlth-inline-workout-gear-toggle")

            if isExpanded {
                Divider().overlay(ATHLTHPlanDesign.warmDivider)
                    .padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 10) {
                    groupedGearChoices
                    HStack(spacing: 12) {
                        if !selectedGearIDs.isEmpty {
                            Button(tr("Clear selection", "Fjern alle")) {
                                selectedGearIDs.removeAll()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                        NavigationLink {
                            ProfileGearManagerView()
                        } label: {
                            Label(eligibleItems.isEmpty ? tr("Add equipment", "Legg til utstyr") : tr("Manage equipment", "Administrer utstyr"), systemImage: eligibleItems.isEmpty ? "plus.circle" : "slider.horizontal.3")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .task {
                    if gear.items.isEmpty { await gear.refresh() }
                }
                .accessibilityIdentifier("athlth-inline-workout-gear-content")
            }
        }
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.45), in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(ATHLTHPlanDesign.warmDivider, lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }

    private var groupedGearChoices: some View {
        VStack(alignment: .leading, spacing: 7) {
            if eligibleItems.isEmpty {
                Text(gear.isLoading ? tr("Loading equipment…", "Laster utstyr…") :
                    tr("No equipment registered yet.", "Du har ikke registrert utstyr ennå."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                ForEach([ProfileGearCategory.shoes, .headphones, .watch], id: \.rawValue) { category in
                    let options = eligibleItems.filter { $0.category == category }
                    if !options.isEmpty { exclusiveSlot(category, options: options) }
                }
                let extras = eligibleItems.filter { $0.category == .other }
                if !extras.isEmpty { otherSlot(extras) }
            }
        }
    }

    private func categoryTitle(_ category: ProfileGearCategory) -> String {
        switch category {
        case .shoes: return tr("Shoes", "Sko")
        case .headphones: return tr("Headphones", "Hodetelefoner")
        case .watch: return tr("Training watch", "Treningsklokke")
        case .other: return tr("Other equipment", "Annet utstyr")
        }
    }

    private func exclusiveSlot(_ category: ProfileGearCategory, options: [ProfileGearItem]) -> some View {
        gearSlot(category, options: options)
    }

    private func otherSlot(_ options: [ProfileGearItem]) -> some View {
        gearSlot(.other, options: options)
    }

    private func gearSlot(_ category: ProfileGearCategory, options: [ProfileGearItem]) -> some View {
        let chosen = selectedItems.filter { $0.category == category }
        let summary = chosen.isEmpty ? tr("Not selected", "Ikke valgt") : chosen.map(\.name).joined(separator: " · ")
        return Button { selectedCategory = category } label: {
            HStack(spacing: 10) {
                if let selected = chosen.first { gearThumb(selected) }
                else { gearCategoryMark(category, size: 42) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(categoryTitle(category))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Text(summary)
                        .font(.subheadline.weight(chosen.isEmpty ? .regular : .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                if !chosen.isEmpty {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .font(.subheadline)
                        .accessibilityHidden(true)
                } else if options.count > 1 {
                    Text("\(options.count) " + tr("choices", "valg"))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
            .padding(8)
            .frame(minHeight: 54)
            .background(ATHLTHPlanDesign.selectedSurface.opacity(chosen.isEmpty ? 0.3 : 0.8),
                        in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(categoryTitle(category))
        .accessibilityValue(summary)
        .accessibilityHint(tr("Choose equipment for this workout", "Velg utstyr for denne økten"))
        .accessibilityIdentifier("athlth-workout-gear-slot-" + category.rawValue)
    }

    private func gearCategoryMark(_ category: ProfileGearCategory, size: CGFloat) -> some View {
        Image(systemName: category.systemImage)
            .font(.system(size: size * 0.4, weight: .medium))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(width: size, height: size)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
            .accessibilityHidden(true)
    }

    private func equipmentPicker(_ category: ProfileGearCategory) -> some View {
        let options = eligibleItems.filter { $0.category == category }
        let chosen = selectedItems.filter { $0.category == category }
        let exclusive = ATHLTHWorkoutGearSelectionPolicy.isExclusive(category)
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        gearCategoryMark(category, size: 54)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(categoryTitle(category))
                                .font(.system(.title2, design: .serif).weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text(exclusive
                                 ? tr("Choose one for this workout.", "Velg ett for denne økten.")
                                 : tr("Choose the equipment you will use.", "Velg utstyret du skal bruke."))
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.bottom, 10)

                    Text(tr("MY GEAR", "MITT UTSTYR"))
                        .font(.caption2.weight(.semibold))
                        .tracking(1.3)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .accessibilityAddTraits(.isHeader)

                    ForEach(options) { item in
                        let isSelected = chosen.contains { $0.id == item.id }
                        equipmentChoice(title: item.name,
                                        subtitle: isSelected ? tr("Selected for this workout", "Valgt for denne økten") : nil,
                                        selected: isSelected, identifier: "athlth-gear-choice-" + item.id.uuidString) {
                            gearThumb(item)
                        } action: {
                            // Resolve against the live collection in case an
                            // item was retired or removed while the sheet was open.
                            guard let current = eligibleItems.first(where: { $0.id == item.id && $0.category == category }) else { return }
                            if !exclusive && selectedGearIDs.contains(current.id) {
                                selectedGearIDs.remove(current.id)
                            } else {
                                selectedGearIDs = ATHLTHWorkoutGearSelectionPolicy.selecting(current, in: selectedGearIDs, items: gear.items)
                            }
                            if exclusive { selectedCategory = nil }
                        }
                    }

                    if options.isEmpty {
                        Text(tr("No available equipment in this category.", "Ingen tilgjengelige produkter i denne kategorien."))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .padding(.vertical, 8)
                    }

                    equipmentChoice(title: tr("None", "Ingen"),
                                    subtitle: tr("Continue without this equipment", "Tren uten dette utstyret"),
                                    selected: chosen.isEmpty, identifier: "athlth-gear-choice-none-" + category.rawValue) {
                        Image(systemName: "minus.circle")
                            .font(.title2.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .frame(width: 42, height: 42)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
                    } action: {
                        selectedGearIDs = ATHLTHWorkoutGearSelectionPolicy.clearing(category, in: selectedGearIDs, items: gear.items)
                        if exclusive { selectedCategory = nil }
                    }
                    .padding(.top, 4)
                }
                .padding(20)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Workout gear", "Utstyr for økten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { selectedCategory = nil }
                        .fontWeight(.semibold)
                        .tint(ATHLTHPlanDesign.accentInk)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func equipmentChoice<Artwork: View>(
        title: String, subtitle: String?, selected: Bool, identifier: String,
        @ViewBuilder artwork: () -> Artwork, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                artwork().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk.opacity(0.65))
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(selected ? ATHLTHPlanDesign.selectedSurface : ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 17))
            .overlay {
                RoundedRectangle(cornerRadius: 17)
                    .strokeBorder(selected ? ATHLTHPlanDesign.accentInk.opacity(0.65) : ATHLTHPlanDesign.warmDivider,
                                  lineWidth: selected ? 1.5 : 0.8)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func gearThumb(
        _ item: ProfileGearItem
    ) -> some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: 11,
                style: .continuous
            )
            .fill(Color.primary.opacity(0.04))

            if let imageURL = item.imageURL,
               let url = URL(string: imageURL) {
                ATHLTHStorageImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(4)
                    default:
                        ProfileGearProductMark(item: item, size: 21)
                    }
                }
            } else {
                ProfileGearProductMark(item: item, size: 21)
            }
        }
        .frame(width: 42, height: 42)
    }


}

struct ProfileGearDetailView: View {
    @EnvironmentObject private var gear: ProfileGearStore

    let item: ProfileGearItem

    @State private var showingEdit = false

    private var currentItem: ProfileGearItem {
        gear.items.first(where: { $0.id == item.id }) ?? item
    }

    private var detail: ProfileGearDetailRecord? {
        gear.details(for: currentItem)
    }

    private var stats: ProfileGearUsageStats {
        gear.usageStats(for: currentItem)
    }

    private var history: [WorkoutGearUsageRecord] {
        gear.usage(for: currentItem)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                hero
                usageCard

                if currentItem.category == .shoes,
                   !history.isEmpty {
                    shoeInsightsCard
                }

                detailsCard
                historyCard
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(
            ATHLTHPremiumCanvas(
                accent:
                    currentItem.category == .shoes
                        ? ATHLTHTheme.vitality.opacity(0.30)
                        : ATHLTHTheme.premiumGold.opacity(0.25)
            )
        )
        .navigationTitle(currentItem.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") {
                    showingEdit = true
                }
            }
        }
        .sheet(isPresented: $showingEdit) {
            NavigationStack {
                ProfileGearEditorView(
                    category: currentItem.category,
                    existing: currentItem
                )
            }
            .environmentObject(gear)
        }
        .task {
            await gear.refresh()
        }
    }

    private var hero: some View {
        ATHLTHUnifiedCard {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: 20,
                        style: .continuous
                    )
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.82),
                                ATHLTHGearGhostStyle.tint(
                                    for: currentItem.category
                                ).opacity(0.13)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    if let value = currentItem.imageURL,
                       let url = URL(string: value) {
                        ATHLTHStorageImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .padding(8)
                            default:
                                ProfileGearProductMark(
                                    item: currentItem,
                                    size: 36
                                )
                            }
                        }
                    } else {
                        ProfileGearProductMark(
                            item: currentItem,
                            size: 36
                        )
                    }
                }
                .frame(width: 88, height: 88)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(currentItem.name)
                            .font(.title3.weight(.bold))

                        if detail?.status == .retired {
                            statusBadge(
                                "RETIRED",
                                tint: .secondary
                            )
                        } else if detail?.isDefaultForRunning == true {
                            statusBadge(
                                "DEFAULT",
                                tint: ATHLTHTheme.accentDeep
                            )
                        }
                    }

                    if let subtitle = itemSubtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if currentItem.isFeatured {
                        Label(
                            "Shown on profile",
                            systemImage: "star.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accent)
                    }
                }

                Spacer()
            }
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    @ViewBuilder
    private var usageCard: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        currentItem.category == .shoes
                            ? "Shoe Usage"
                            : "Usage"
                    )
                    .font(.title3.weight(.bold))

                    Text(
                        currentItem.category == .shoes
                            ? "Automatically calculated from linked workouts."
                            : "Workouts where this gear was selected."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                ProfileGearCategoryIcon(
                    category: currentItem.category,
                    size: 20
                )
            }

            HStack(spacing: 8) {
                usageMetric(
                    title: "Workouts",
                    value: "\(stats.workoutCount)"
                )

                usageMetric(
                    title: "Time",
                    value: compactDuration(
                        stats.totalDuration
                    )
                )

                if currentItem.category == .shoes {
                    usageMetric(
                        title: "Distance",
                        value: String(
                            format: "%.0f km",
                            stats.totalDistanceMeters / 1_000
                        )
                    )
                }
            }
            .padding(.top, 12)

            if currentItem.category == .shoes,
               let target = detail?.replacementTargetKM,
               target > 0 {
                let usedKM = stats.totalDistanceMeters / 1_000
                let progress = min(max(usedKM / target, 0), 1)

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("Replacement target")
                            .font(.caption.weight(.semibold))

                        Spacer()

                        Text(
                            String(
                                format: "%.0f / %.0f km",
                                usedKM,
                                target
                            )
                        )
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    ProgressView(value: progress)
                        .tint(
                            progress >= 0.90
                                ? .orange
                                : ATHLTHTheme.accent
                        )

                    if progress >= 0.80 {
                        Label(
                            replacementMessage(progress),
                            systemImage:
                                progress >= 1
                                    ? "exclamationmark.circle.fill"
                                    : "shoeprints.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            progress >= 1
                                ? Color.orange
                                : ATHLTHTheme.accentDeep
                        )
                    } else {
                        Text(replacementMessage(progress))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 14)
            }

            if let lastUsed = stats.lastUsedAt {
                HStack {
                    Label(
                        "Last used",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Text(
                        lastUsed.formatted(
                            date: .abbreviated,
                            time: .omitted
                        )
                    )
                    .font(.caption.weight(.semibold))
                }
                .padding(.top, 12)
            }
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var shoeInsightsCard: some View {
        let distances = history.compactMap(\.distanceMeters)
        let longest = distances.max() ?? 0
        let average =
            distances.isEmpty
                ? 0
                : distances.reduce(0, +) /
                    Double(distances.count)
        let threshold = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Date()
        ) ?? .distantPast
        let last30 = history
            .filter { $0.startedAt >= threshold }
            .compactMap(\.distanceMeters)
            .reduce(0, +)

        return ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Shoe Insights")
                        .font(.title3.weight(.bold))
                    Text(
                        "Based only on workouts linked to this pair."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                RunningShoeIcon(
                    color: ATHLTHTheme.accentDeep
                )
                .frame(width: 34, height: 26)
            }

            HStack(spacing: 8) {
                usageMetric(
                    title: "Longest",
                    value: String(
                        format: "%.1f km",
                        longest / 1_000
                    )
                )

                usageMetric(
                    title: "Avg workout",
                    value: String(
                        format: "%.1f km",
                        average / 1_000
                    )
                )

                usageMetric(
                    title: "Last 30d",
                    value: String(
                        format: "%.0f km",
                        last30 / 1_000
                    )
                )
            }
            .padding(.top, 12)
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var detailsCard: some View {
        ATHLTHUnifiedCard {
            Text("Details")
                .font(.title3.weight(.bold))

            VStack(spacing: 10) {
                if let brand = detail?.brand {
                    detailRow("Brand", brand)
                }

                if let model = detail?.model {
                    detailRow("Model", model)
                }

                if let color = detail?.colorName {
                    detailRow("Color", color)
                }

                if currentItem.category == .shoes {
                    if let size = detail?.sizeLabel {
                        detailRow("Size", size)
                    }

                    if let use = detail?.shoeUseType {
                        detailRow("Rotation", use.title)
                    }

                    if let purchased = detail?.purchasedDate {
                        detailRow(
                            "Purchased",
                            purchased.formatted(
                                date: .abbreviated,
                                time: .omitted
                            )
                        )
                    }

                    if let first =
                        detail?.firstUsedDate ??
                        stats.firstUsedAt {
                        detailRow(
                            "First used",
                            first.formatted(
                                date: .abbreviated,
                                time: .omitted
                            )
                        )
                    }
                } else if let type = detail?.gearTypeLabel {
                    detailRow("Type", type)
                }

                detailRow(
                    "Status",
                    detail?.status.title ?? "Active"
                )

                if let notes = detail?.notes,
                   !notes.isEmpty {
                    Divider()
                    Text(notes)
                        .font(.subheadline)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                }

                if detail == nil {
                    Text(
                        "Edit this item to add brand, color and more details."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                }
            }
            .padding(.top, 10)
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var historyCard: some View {
        ATHLTHUnifiedCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Workout History")
                        .font(.title3.weight(.bold))
                    Text(
                        "Usage is linked to the actual completed workout."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(history.count)")
                    .font(.headline.monospacedDigit())
            }

            if history.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(ATHLTHTheme.accent)

                    Text(
                        "No workouts are linked to this gear yet."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()
                }
                .padding(.top, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(history.prefix(20)) { record in
                        HStack(spacing: 11) {
                            Image(
                                systemName: workoutIcon(
                                    record.activityType
                                )
                            )
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accent)
                            .frame(width: 34, height: 34)
                            .background(
                                ATHLTHTheme.accentSoft,
                                in: RoundedRectangle(
                                    cornerRadius: 10
                                )
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.workoutTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)

                                Text(
                                    record.startedAt.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                if currentItem.category == .shoes,
                                   let meters = record.distanceMeters,
                                   meters > 0 {
                                    Text(
                                        String(
                                            format: "%.2f km",
                                            meters / 1_000
                                        )
                                    )
                                    .font(.caption.weight(.semibold))
                                }

                                Text(
                                    compactDuration(
                                        record.durationSeconds
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 10)

                        if record.id != history.prefix(20).last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
        .athlthGearGhostCard(
            tint: ATHLTHGearGhostStyle.tint(
                for: currentItem.category
            )
        )
    }

    private var itemSubtitle: String? {
        var parts: [String] = []

        if let brand = detail?.brand {
            parts.append(brand)
        }

        if let model = detail?.model {
            parts.append(model)
        }

        if currentItem.category == .shoes,
           let use = detail?.shoeUseType {
            parts.append(use.title)
        }

        if currentItem.category == .other,
           let type = detail?.gearTypeLabel {
            parts.append(type)
        }

        return parts.isEmpty
            ? currentItem.category.title
            : parts.joined(separator: " · ")
    }

    private func statusBadge(
        _ title: String,
        tint: Color
    ) -> some View {
        Text(title)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                tint.opacity(0.10),
                in: Capsule()
            )
    }

    private func usageMetric(
        title: String,
        value: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )

            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.91),
                    ATHLTHGearGhostStyle.tint(
                        for: currentItem.category
                    ).opacity(0.075)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 13,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 13,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.86),
                lineWidth: 0.8
            )
        }
    }

    private func detailRow(
        _ title: String,
        _ value: String
    ) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func replacementMessage(
        _ progress: Double
    ) -> String {
        if progress >= 1 {
            return "You have reached your own replacement target."
        }

        if progress >= 0.90 {
            return "Approaching your replacement target."
        }

        if progress >= 0.80 {
            return "Keep an eye on wear as you approach your target."
        }

        return "Your target is personal — replace shoes based on condition and comfort."
    }

    private func workoutIcon(
        _ activity: String
    ) -> String {
        switch activity.lowercased() {
        case "running": return "figure.run"
        case "walking": return "figure.walk"
        case "strength": return "dumbbell.fill"
        case "cycling": return "figure.outdoor.cycle"
        default: return "figure.mixed.cardio"
        }
    }

    private func compactDuration(
        _ seconds: TimeInterval
    ) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 0)

        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            return remainder == 0
                ? "\(hours)h"
                : "\(hours)h \(remainder)m"
        }

        return "\(minutes)m"
    }
}
