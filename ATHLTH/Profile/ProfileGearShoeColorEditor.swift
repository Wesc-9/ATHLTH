import SwiftUI
import UIKit

/// Chooses the colours of a shoe: one drop-down menu for each part. The
/// drawing at the top of the editor follows along.
struct ProfileGearShoeColorEditor: View {
    @Binding var value: String

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func choose(_ name: String?, for part: ProfileGearShoeColors.Part) {
        var colors = ProfileGearShoeColors(value)
        colors.set(name, for: part)
        value = colors.value
    }

    var body: some View {
        let colors = ProfileGearShoeColors(value)
        VStack(spacing: 0) {
            ForEach(ProfileGearShoeColors.Part.allCases) { part in
                row(part, colors: colors)
                if part != .sole { Divider() }
            }
        }
    }

    private func row(_ part: ProfileGearShoeColors.Part, colors: ProfileGearShoeColors) -> some View {
        let name = colors.name(of: part)
        let isCustom = name.map(ProfileGearShoeColor.isCustom) ?? false
        let title = name.map(ProfileGearShoeColor.localizedName) ?? followsTitle(part)

        return HStack(spacing: 10) {
            Text(part.title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 8)
            if isCustom {
                // The exact shade, with the system's own colour panel.
                ColorPicker(tr("Choose shade", "Velg nyanse"), selection: customColor(part, colors), supportsOpacity: false)
                    .labelsHidden()
                    .accessibilityIdentifier("athlth-shoe-custom-color-" + part.rawValue)
            }
            Menu {
                menuItems(part, name: name, isCustom: isCustom, colors: colors)
            } label: {
                HStack(spacing: 7) {
                    if !isCustom {
                        Circle()
                            .fill(colors.shownTint(of: part))
                            .overlay { Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.8) }
                            .frame(width: 20, height: 20)
                            .opacity(name == nil ? 0.45 : 1)
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(name == nil ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel(part.title + ", " + title)
            .accessibilityIdentifier("athlth-shoe-part-" + part.rawValue)
        }
        .frame(minHeight: 48)
    }

    @ViewBuilder
    private func menuItems(
        _ part: ProfileGearShoeColors.Part, name: String?, isCustom: Bool, colors: ProfileGearShoeColors
    ) -> some View {
        Section {
            if part != .upper {
                Toggle(followsTitle(part), isOn: selection(name == nil) { choose(nil, for: part) })
            }
            Toggle(isOn: selection(isCustom) {
                // Starts from the colour already shown.
                guard !isCustom else { return }
                choose(ProfileGearShoeColor.customName(for: colors.shownTint(of: part)), for: part)
            }) {
                Label(tr("Custom color", "Egen farge"), systemImage: "eyedropper")
            }
        }
        ForEach(ProfileGearShoeColor.paletteGroups, id: \.self) { group in
            Section {
                ForEach(group, id: \.self) { color in
                    Toggle(isOn: selection(name.map { matches($0, color) } ?? false) {
                        choose(color.storedName, for: part)
                    }) {
                        Label {
                            Text(color.title)
                        } icon: {
                            Image(uiImage: ProfileGearShoeSwatch.image(for: color))
                        }
                    }
                }
            }
        }
    }

    /// A menu item with a checkmark. Tapping the chosen one keeps it.
    private func selection(_ isOn: Bool, choose: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { isOn }, set: { _ in choose() })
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

    private func customColor(
        _ part: ProfileGearShoeColors.Part, _ colors: ProfileGearShoeColors
    ) -> Binding<Color> {
        Binding(
            get: { colors.shownTint(of: part) },
            set: { color in
                guard let name = ProfileGearShoeColor.customName(for: color) else { return }
                choose(name, for: part)
            }
        )
    }
}

/// Menus only show pictures in colour when they are ready-made images.
@MainActor
private enum ProfileGearShoeSwatch {
    private static var images: [ProfileGearShoeColor: UIImage] = [:]

    static func image(for color: ProfileGearShoeColor) -> UIImage {
        if let known = images[color] { return known }
        let size = CGSize(width: 22, height: 22)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let circle = UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
            UIColor(color.tint).setFill()
            circle.fill()
            UIColor.gray.withAlphaComponent(0.45).setStroke()
            circle.stroke()
        }.withRenderingMode(.alwaysOriginal)
        images[color] = image
        return image
    }
}
