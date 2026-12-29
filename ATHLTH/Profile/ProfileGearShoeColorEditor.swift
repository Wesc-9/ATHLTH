import SwiftUI

/// Chooses the colours of a shoe. Closed it is one row with the chosen
/// colours; a tap opens the choices: pick a part, then its colour. The drawing
/// at the top of the editor follows along, so no second one is shown here.
struct ProfileGearShoeColorEditor: View {
    @Binding var value: String
    @State private var part: ProfileGearShoeColors.Part = .upper
    @State private var isOpen = false

    private static let columns = Array(
        repeating: GridItem(.flexible(minimum: 32, maximum: 60), spacing: 0), count: 8
    )

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func choose(_ name: String?) {
        var colors = ProfileGearShoeColors(value)
        colors.set(name, for: part)
        value = colors.value
    }

    var body: some View {
        let colors = ProfileGearShoeColors(value)
        let selected = colors.name(of: part)

        VStack(alignment: .leading, spacing: 12) {
            header(colors, selected: selected)

            if isOpen {
            HStack(spacing: 8) {
                ForEach(ProfileGearShoeColors.Part.allCases) { partButton($0, colors: colors) }
            }

            LazyVGrid(columns: Self.columns, spacing: 2) {
                ForEach(ProfileGearShoeColor.palette, id: \.self) { color in
                    swatch(color, isSelected: selected.map { matches($0, color) } ?? false)
                }
            }

            ColorPicker(selection: customColor(colors), supportsOpacity: false) {
                HStack(spacing: 6) {
                    Text(tr("Custom color", "Egen farge"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    if let selected, ProfileGearShoeColor.isCustom(selected) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .accessibilityLabel(tr("Selected", "Valgt"))
                    }
                }
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("athlth-shoe-custom-color")
            }
        }
        .padding(.bottom, isOpen ? 10 : 0)
    }

    private func header(_ colors: ProfileGearShoeColors, selected: String?) -> some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Text(tr("Colors", "Farger"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                    Spacer(minLength: 8)
                    if !isOpen {
                        ForEach(ProfileGearShoeColors.Part.allCases) { item in
                            Circle()
                                .fill(colors.shownTint(of: item))
                                .overlay { Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.8) }
                                .frame(width: 20, height: 20)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Colors", "Farger"))
            .accessibilityValue(value.isEmpty ? tr("Not chosen", "Ikke valgt") : ProfileGearShoeColor.localizedName(value))
            .accessibilityHint(isOpen ? tr("Closes the colors", "Lukker fargevalget") : tr("Opens the colors", "Åpner fargevalget"))
            .accessibilityIdentifier("athlth-shoe-colors")

            if isOpen, part != .upper, selected != nil {
                Button(tr("Reset", "Nullstill")) { choose(nil) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
                    .accessibilityHint(followsTitle(part))
            }
        }
    }

    private func matches(_ name: String, _ color: ProfileGearShoeColor) -> Bool {
        name.caseInsensitiveCompare(color.storedName) == .orderedSame ||
            name.caseInsensitiveCompare(color.title) == .orderedSame
    }

    /// What a part without its own colour looks like.
    private func followsTitle(_ part: ProfileGearShoeColors.Part) -> String {
        switch part {
        case .upper: return tr("Choose", "Velg")
        case .middle: return tr("Same as sole", "Som sålen")
        case .sole: return tr("Same as upper", "Som overdelen")
        }
    }

    private func customColor(_ colors: ProfileGearShoeColors) -> Binding<Color> {
        Binding(
            get: { colors.shownTint(of: part) },
            set: { color in
                guard let name = ProfileGearShoeColor.customName(for: color) else { return }
                choose(name)
            }
        )
    }

    private func partButton(_ item: ProfileGearShoeColors.Part, colors: ProfileGearShoeColors) -> some View {
        let isSelected = item == part
        let name = colors.name(of: item)
        let subtitle = name.map(ProfileGearShoeColor.localizedName) ?? followsTitle(item)

        return Button { part = item } label: {
            VStack(alignment: .leading, spacing: 7) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(colors.shownTint(of: item))
                    .opacity(name == nil ? 0.45 : 1)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.8)
                    }
                    .frame(height: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? ATHLTHPlanDesign.selectedSurface : Color.clear,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected ? ATHLTHGearStage.gold : Color.black.opacity(0.10),
                        lineWidth: isSelected ? 1.6 : 1
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title + ", " + subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("athlth-shoe-part-" + item.rawValue)
    }

    private func swatch(_ color: ProfileGearShoeColor, isSelected: Bool) -> some View {
        Button { choose(color.storedName) } label: {
            Circle()
                .fill(color.tint)
                .overlay { Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.8) }
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(ProfileGearShoeColor.isLight(named: color.storedName) ? Color.black.opacity(0.75) : .white)
                    }
                }
                .frame(width: 29, height: 29)
                .padding(3.5)
                .overlay {
                    if isSelected { Circle().strokeBorder(ATHLTHGearStage.gold, lineWidth: 2) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
