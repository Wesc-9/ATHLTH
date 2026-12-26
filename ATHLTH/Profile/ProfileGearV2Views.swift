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

/// The product picture, or its category symbol when there is none.
struct ProfileGearThumbnail: View {
    let item: ProfileGearItem

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.025))
            if let imageURL = item.imageURL, let url = URL(string: imageURL) {
                ATHLTHStorageImage(url: url, maxPixelSize: 160) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit().padding(5)
                    default:
                        ProfileGearCategoryIcon(category: item.category, size: 18)
                    }
                }
            } else {
                ProfileGearCategoryIcon(category: item.category, size: 18)
            }
        }
    }
}

/// The gear tile on the profile.
struct ProfileGearTile: View {
    let item: ProfileGearItem

    var body: some View {
        HStack(spacing: 5) {
            ProfileGearThumbnail(item: item)
                .frame(width: 30, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.90)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Text(item.category.shortTitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.92)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(
            Color.white.opacity(0.72),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.black.opacity(0.04), lineWidth: 0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), \(item.category.shortTitle)")
    }
}

/// One slot per gear category, side by side. A slot shows what this workout
/// uses; a category with several products opens a short menu.
struct WorkoutGearSelectionCard: View {
    @EnvironmentObject private var gear: ProfileGearStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var selectedGearIDs: Set<UUID>
    let activity: WorkoutActivity

    private var gearSlots: [ATHLTHWorkoutGearSlot] {
        ATHLTHWorkoutGearSlot.slots(
            active: gear.activeItems(for: activity), all: gear.items, selected: selectedGearIDs)
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func normalizeSelection() {
        let normalized = ATHLTHWorkoutGearSelectionPolicy.normalized(selectedGearIDs, items: gear.items)
        if normalized != selectedGearIDs { selectedGearIDs = normalized }
    }

    private func toggle(_ item: ProfileGearItem) {
        // One pair of shoes, one watch and one headset at a time: a new
        // choice replaces the earlier one in the same category.
        let updated = selectedGearIDs.contains(item.id)
            ? selectedGearIDs.subtracting([item.id])
            : ATHLTHWorkoutGearSelectionPolicy.selecting(item, in: selectedGearIDs, items: gear.items)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { selectedGearIDs = updated }
    }

    var body: some View {
        let slots = gearSlots
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(tr("Workout gear", "Utstyr for økten"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                NavigationLink {
                    ProfileGearManagerView()
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("Manage", "Administrer"))
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if slots.isEmpty {
                Text(gear.isLoading ? tr("Loading equipment…", "Laster utstyr…") :
                    tr("No equipment registered yet.", "Du har ikke registrert utstyr ennå."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { ForEach(slots) { slotControl($0) } }
            } else {
                HStack(alignment: .top, spacing: 8) { ForEach(slots) { slotControl($0) } }
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 20)
        .task {
            if gear.items.isEmpty && !gear.isLoading { await gear.refresh() }
            normalizeSelection()
        }
        .onChange(of: gear.items) { _, _ in normalizeSelection() }
        .onChange(of: selectedGearIDs) { _, _ in normalizeSelection() }
    }

    @ViewBuilder
    private func slotControl(_ slot: ATHLTHWorkoutGearSlot) -> some View {
        Group {
            if slot.items.count == 1, let item = slot.items.first {
                Button { toggle(item) } label: { slotLabel(slot) }
            } else {
                Menu {
                    ForEach(slot.items) { item in
                        Button { toggle(item) } label: {
                            if selectedGearIDs.contains(item.id) {
                                Label(item.name, systemImage: "checkmark")
                            } else {
                                Text(item.name)
                            }
                        }
                    }
                    if !slot.chosen.isEmpty {
                        Divider()
                        Button(tr("None for this workout", "Ingen i denne økten")) {
                            selectedGearIDs.subtract(slot.chosen.map(\.id))
                        }
                    }
                } label: { slotLabel(slot) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.category.shortTitle)
        .accessibilityValue(slotValue(slot))
        .accessibilityAddTraits(slot.chosen.isEmpty ? [] : .isSelected)
        .accessibilityIdentifier("athlth-gear-slot-" + slot.category.rawValue)
    }

    private func slotValue(_ slot: ATHLTHWorkoutGearSlot) -> String {
        switch slot.chosen.count {
        case 0: return tr("Choose", "Velg")
        case 1: return slot.chosen[0].name
        default: return tr("\(slot.chosen.count) chosen", "\(slot.chosen.count) valgt")
        }
    }

    private func slotLabel(_ slot: ATHLTHWorkoutGearSlot) -> some View {
        let used = !slot.chosen.isEmpty
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return VStack(spacing: 4) {
            Group {
                if let item = slot.chosen.first {
                    ProfileGearThumbnail(item: item)
                } else {
                    ProfileGearCategoryIcon(category: slot.category, size: 20,
                                            color: ATHLTHPlanDesign.secondaryInk)
                }
            }
            .frame(width: 44, height: 40)
            HStack(spacing: 3) {
                Text(slot.category.shortTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if slot.items.count > 1 {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(slotValue(slot))
                .font(.caption.weight(.semibold))
                .foregroundStyle(used ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.accentInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 104, maxHeight: .infinity)
        .background(used ? ATHLTHPlanDesign.selectedSurface : Color.white.opacity(0.72), in: shape)
        .overlay {
            shape.strokeBorder(used ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.warmDivider,
                               lineWidth: used ? 1.5 : 0.8)
                .allowsHitTesting(false)
        }
        .contentShape(shape)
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
                                ATHLTHLocalization.choose(english: "DEFAULT", norwegian: "STANDARD"),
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
                            ? ATHLTHLocalization.choose(english: "Automatically calculated from linked workouts.", norwegian: "Regnes ut automatisk fra tilknyttede økter.")
                            : ATHLTHLocalization.choose(english: "Workouts where this gear was selected.", norwegian: "Økter der utstyret var valgt.")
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
                    title: ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter"),
                    value: "\(stats.workoutCount)"
                )

                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                    value: compactDuration(
                        stats.totalDuration
                    )
                )

                if currentItem.category == .shoes {
                    usageMetric(
                        title: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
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
                    title: ATHLTHLocalization.choose(english: "Avg workout", norwegian: "Snitt per økt"),
                    value: String(
                        format: "%.1f km",
                        average / 1_000
                    )
                )

                usageMetric(
                    title: ATHLTHLocalization.choose(english: "Last 30d", norwegian: "Siste 30 d"),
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
                    detailRow(ATHLTHLocalization.choose(english: "Brand", norwegian: "Merke"), brand)
                }

                if let model = detail?.model {
                    detailRow(ATHLTHLocalization.choose(english: "Model", norwegian: "Modell"), model)
                }

                if let color = detail?.colorName {
                    detailRow("Color", color)
                }

                if currentItem.category == .shoes {
                    if let size = detail?.sizeLabel {
                        detailRow(ATHLTHLocalization.choose(english: "Size", norwegian: "Størrelse"), size)
                    }

                    if let use = detail?.shoeUseType {
                        detailRow(ATHLTHLocalization.choose(english: "Rotation", norwegian: "Rotasjon"), use.title)
                    }

                    if let purchased = detail?.purchasedDate {
                        detailRow(
                            ATHLTHLocalization.choose(english: "Purchased", norwegian: "Kjøpt"),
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
                            ATHLTHLocalization.choose(english: "First used", norwegian: "Først brukt"),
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
                    detail?.status.title ?? ATHLTHLocalization.choose(english: "Active", norwegian: "Aktiv")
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
            .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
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
            return ATHLTHLocalization.choose(english: "You have reached your own replacement target.", norwegian: "Du har nådd din egen grense for bytte.")
        }

        if progress >= 0.90 {
            return ATHLTHLocalization.choose(english: "Approaching your replacement target.", norwegian: "Du nærmer deg grensen for bytte.")
        }

        if progress >= 0.80 {
            return ATHLTHLocalization.choose(english: "Keep an eye on wear as you approach your target.", norwegian: "Følg med på slitasjen når du nærmer deg grensen.")
        }

        return ATHLTHLocalization.choose(english: "Your target is personal — replace shoes based on condition and comfort.", norwegian: "Grensen er din egen. Bytt sko ut fra slitasje og komfort.")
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
