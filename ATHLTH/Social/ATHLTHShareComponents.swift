import ImageIO
import PhotosUI
import SwiftUI
import UIKit

/// The athlete's own photo. The full size is only used in the finished image.
struct ATHLTHSharePhoto: Sendable {
    let full: UIImage
    let preview: UIImage
    /// Bright where the text usually is, so dark text reads better.
    let isBright: Bool

    var suggestedInk: ATHLTHWorkoutShareInk { isBright ? .midnight : .light }

    static func load(_ item: PhotosPickerItem) async -> ATHLTHSharePhoto? {
        guard let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled else { return nil }
        // Large camera photos take a moment to decode; never on the main thread.
        return await Task.detached(priority: .userInitiated) { decode(data) }.value
    }

    static func decode(_ data: Data) -> ATHLTHSharePhoto? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        func image(_ pixels: Int) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
            ] as CFDictionary)
        }
        guard let full = image(1920), let preview = image(1100) else { return nil }
        return .init(full: UIImage(cgImage: full), preview: UIImage(cgImage: preview), isBright: lowerBrightness(preview) > 0.72)
    }

    /// Average brightness of the lower half, from 0 to 1.
    static func lowerBrightness(_ image: CGImage) -> Double {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return 0 }
        // The first rows in memory are the top of the picture.
        let lower = pixels[(side * side / 2)...]
        return Double(lower.reduce(0) { $0 + Int($1) }) / Double(lower.count) / 255
    }
}

/// Two round samples of the text colour, with a ring around the chosen one.
struct ATHLTHShareInkButtons: View {
    @Binding var ink: ATHLTHWorkoutShareInk
    let background: ATHLTHWorkoutShareBackground
    var onDark = false

    var body: some View {
        HStack(spacing: 14) {
            Text(ATHLTHLocalization.choose(english: "Text color", norwegian: "Skriftfarge").uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1.8)
                .foregroundStyle(onDark ? ATHLTHShareStyle.ivory.opacity(0.55) : ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            ForEach(ATHLTHWorkoutShareInk.allCases) { button($0) }
        }
    }

    private func button(_ option: ATHLTHWorkoutShareInk) -> some View {
        let available = option.isReadable(on: background)
        let active = ink == option
        return Button { ink = option } label: {
            Text("Aa")
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(option == .light ? ATHLTHWorkoutShareInk.midnight.color : .white)
                .frame(width: 36, height: 36)
                .background(option.color, in: Circle())
                .overlay {
                    Circle().strokeBorder(onDark ? Color.white.opacity(0.18) : Color.black.opacity(0.14), lineWidth: 0.8)
                }
                .padding(4)
                .overlay { Circle().strokeBorder(active ? ATHLTHShareStyle.champagne : .clear, lineWidth: 1.5) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.3)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier("athlth-share-ink-" + option.rawValue)
    }
}

/// The midnight and champagne used for chosen things on the share pages.
enum ATHLTHShareStyle {
    static let midnight = Color(red: 0.09, green: 0.12, blue: 0.17)
    static let champagne = Color(red: 0.75, green: 0.65, blue: 0.44)
    static let ivory = Color(red: 0.96, green: 0.95, blue: 0.92)
}

/// A small picture of a choice, with a ring around the chosen one.
struct ATHLTHShareTile<Content: View>: View {
    let title: String
    let active: Bool
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                content
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
                    }
                    .shadow(color: .black.opacity(active ? 0.22 : 0.08), radius: active ? 7 : 4, y: 3)
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .strokeBorder(active ? ATHLTHShareStyle.champagne : .clear, lineWidth: 1.5)
                    }
                    .overlay(alignment: .topTrailing) {
                        if active {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(ATHLTHShareStyle.champagne)
                                .frame(width: 18, height: 18)
                                .background(ATHLTHShareStyle.midnight, in: Circle())
                                .offset(x: 2, y: -2)
                                .accessibilityHidden(true)
                        }
                    }
                Text(title)
                    .font(.caption.weight(active ? .semibold : .medium))
                    .foregroundStyle(active ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

struct ATHLTHShareBackgroundTiles: View {
    let options: [ATHLTHWorkoutShareBackground]
    let selection: ATHLTHWorkoutShareBackground
    let photo: UIImage?
    let photoLoading: Bool
    let onChoose: (ATHLTHWorkoutShareBackground) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(options) { option in
                let active = selection == option
                ATHLTHShareTile(title: option.title, active: active, action: { onChoose(option) }) {
                    ZStack {
                        switch option {
                        case .transparent:
                            ATHLTHWorkoutSharePreviewMat(lightInk: true, side: 9).equatable()
                        case .midnight, .ivory:
                            option.gradient
                        case .map:
                            LinearGradient(colors: [Color(red: 0.78, green: 0.88, blue: 0.75), Color(red: 0.70, green: 0.85, blue: 0.93)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "map.fill")
                                .font(.system(size: 21, weight: .medium))
                                .foregroundStyle(ATHLTHWorkoutShareInk.midnight.color)
                        case .photo:
                            photoContent(active: active)
                        }
                    }
                }
                .disabled(option == .photo && photoLoading)
                .accessibilityIdentifier("athlth-share-background-" + option.rawValue)
            }
        }
    }

    @ViewBuilder private func photoContent(active: Bool) -> some View {
        if let photo {
            Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }
        } else {
            ATHLTHPlanDesign.selectedSurface
        }
        if photoLoading {
            ProgressView()
        } else if photo == nil {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
        } else if active {
            // Tapping the chosen photo picks another one.
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(.black.opacity(0.45), in: Circle())
        }
    }
}

/// The same destinations at the bottom of every share page.
struct ATHLTHShareDestinationBar: View {
    static let other = "other"
    /// "other" or a platform, while its image is being made.
    let working: String?
    let disabled: Bool
    let onPlatform: (ATHLTHStoryPlatform) -> Void
    let onMore: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(ATHLTHStoryPlatform.allCases, id: \.self) { platform in
                button(platform.appName, id: platform.rawValue, fill: fill(platform),
                       mark: Image(mark(platform)), size: platform == .facebook ? 52 : platform == .instagram ? 28 : 34,
                       tint: platform == .facebook ? Color(red: 0.03, green: 0.40, blue: 1) : .white,
                       outlined: platform == .snapchat) { onPlatform(platform) }
            }
            button(ATHLTHLocalization.choose(english: "More", norwegian: "Mer"), id: Self.other,
                   fill: AnyShapeStyle(ATHLTHWorkoutShareInk.midnight.color), mark: Image(systemName: "square.and.arrow.up"),
                   size: 24, tint: .white, action: onMore)
                .accessibilityHint(ATHLTHLocalization.choose(english: "Save the image, copy it or choose another app",
                    norwegian: "Lagre bildet, kopier det eller velg en annen app"))
        }
        .disabled(disabled)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(ATHLTHPlanDesign.outline.opacity(0.7)).frame(height: 0.7) }
    }

    private func mark(_ platform: ATHLTHStoryPlatform) -> String {
        switch platform {
        case .instagram: return "ShareInstagram"
        case .snapchat: return "ShareSnapchat"
        case .facebook: return "ShareFacebook"
        }
    }

    private func fill(_ platform: ATHLTHStoryPlatform) -> AnyShapeStyle {
        switch platform {
        case .instagram:
            return AnyShapeStyle(LinearGradient(colors: [
                Color(red: 0.99, green: 0.78, blue: 0.30), Color(red: 0.96, green: 0.36, blue: 0.20),
                Color(red: 0.84, green: 0.14, blue: 0.46), Color(red: 0.51, green: 0.18, blue: 0.69),
                Color(red: 0.31, green: 0.36, blue: 0.84)
            ], startPoint: .bottomLeading, endPoint: .topTrailing))
        case .snapchat: return AnyShapeStyle(Color(red: 1, green: 0.99, blue: 0))
        // The mark is the whole round logo, so it sits on white.
        case .facebook: return AnyShapeStyle(Color.white)
        }
    }

    private func button(_ title: String, id: String, fill: AnyShapeStyle, mark: Image, size: CGFloat, tint: Color,
                        outlined: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(fill)
                    if working == id { ProgressView().tint(outlined ? .black : tint) }
                    else {
                        // Snapchat's picture carries its own white ghost and black edge.
                        mark.resizable().scaledToFit().frame(width: size, height: size)
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: 52, height: 52)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-share-to-" + id)
    }
}

/// Opens the platform's own editor with the finished image. It is not a posting
/// API: only the platform confirms import, and the athlete publishes there.
@MainActor
enum ATHLTHStoryLauncher {
    enum Outcome { case opened, unavailable, tooLarge, failed, cancelled }

    static func open(_ platform: ATHLTHStoryPlatform, clientID: String, image: UIImage,
                     format: ATHLTHWorkoutShareFormat, ink: ATHLTHWorkoutShareInk,
                     allowed: () -> Bool) async -> Outcome {
        guard var data = await encoded(image) else { return .failed }
        var size = image.size
        if platform == .snapchat && format == .sticker {
            guard let smaller = ATHLTHStoryTransfer.snapStickerPNG(data), let resized = UIImage(data: smaller) else { return .tooLarge }
            data = smaller
            size = resized.size
        }
        let longest = max(size.width, size.height, 1)
        let transfer = ATHLTHStoryTransfer(platform: platform, clientID: clientID, format: format, png: data,
            stickerWidth: max(1, Int((size.width / longest * 240).rounded())),
            stickerHeight: max(1, Int((size.height / longest * 240).rounded())), ink: ink)
        return await hand(over: transfer, allowed: allowed)
    }

    /// The moving route, as a sticker in the app's camera.
    static func open(_ platform: ATHLTHStoryPlatform, clientID: String, sticker: ATHLTHShareAnimatedSticker.File,
                     ink: ATHLTHWorkoutShareInk, allowed: () -> Bool) async -> Outcome {
        let longest = max(sticker.size.width, sticker.size.height, 1)
        return await hand(over: .init(platform: platform, clientID: clientID, format: .sticker, png: sticker.data,
            stickerWidth: max(1, Int((sticker.size.width / longest * 400).rounded())),
            stickerHeight: max(1, Int((sticker.size.height / longest * 400).rounded())), ink: ink), allowed: allowed)
    }

    static func open(_ platform: ATHLTHStoryPlatform, clientID: String, video url: URL,
                     allowed: () -> Bool) async -> Outcome {
        guard let data = await Task.detached(priority: .userInitiated, operation: { try? Data(contentsOf: url) }).value else { return .failed }
        return await hand(over: .init(platform: platform, clientID: clientID, format: .story, png: Data(), video: data), allowed: allowed)
    }

    private static func hand(over transfer: ATHLTHStoryTransfer, allowed: () -> Bool) async -> Outcome {
        guard let initialURL = transfer.destinationURL(), UIApplication.shared.canOpenURL(initialURL) else { return .unavailable }
        guard !Task.isCancelled, allowed() else { return .cancelled }
        let pasteboard = UIPasteboard.general
        pasteboard.setItems([transfer.pasteboardItem], options: [.localOnly: true,
            .expirationDate: Date().addingTimeInterval(5 * 60)])
        let changeCount = pasteboard.changeCount
        if let url = transfer.destinationURL(changeCount: changeCount), await UIApplication.shared.open(url) { return .opened }
        // Don't erase something copied by the user or another app while
        // the OS was resolving the share destination.
        if pasteboard.changeCount == changeCount { pasteboard.setItems([], options: [:]) }
        return allowed() ? .unavailable : .cancelled
    }

    static func encoded(_ image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) { image.pngData() }.value
    }

    static func notice(_ outcome: Outcome, platform: ATHLTHStoryPlatform) -> String? {
        switch outcome {
        case .opened, .cancelled: return nil
        case .failed: return ATHLTHLocalization.choose(english: "Could not create image.", norwegian: "Kunne ikke lage bildet.")
        case .tooLarge: return ATHLTHLocalization.choose(
            english: "The image is too large for \(platform.appName). Choose More instead.",
            norwegian: "Bildet er for stort for \(platform.appName). Velg Mer i stedet.")
        case .unavailable: return ATHLTHLocalization.choose(
            english: "Could not open \(platform.appName). Check that the app is installed, or choose More.",
            norwegian: "Kunne ikke åpne \(platform.appName). Sjekk at appen er installert, eller velg Mer.")
        }
    }
}

/// Shows which parts of the preview are transparent. Never part of the image.
struct ATHLTHWorkoutSharePreviewMat: View, Equatable {
    let lightInk: Bool
    var side: CGFloat = 12

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.lightInk == rhs.lightInk && lhs.side == rhs.side
    }

    var body: some View {
        Canvas { context, size in
            let base = lightInk ? Color(red: 0.24, green: 0.29, blue: 0.35) : Color(red: 0.93, green: 0.92, blue: 0.90)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            var squares = Path()
            for row in 0..<Int(ceil(size.height / side)) {
                for column in 0..<Int(ceil(size.width / side)) where (row + column).isMultiple(of: 2) {
                    squares.addRect(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                }
            }
            context.fill(squares, with: .color(lightInk ? .white.opacity(0.06) : .black.opacity(0.045)))
        }.accessibilityHidden(true)
    }
}
