import AVFoundation
import SwiftUI
import UIKit

/// A number that counts up to exactly the text shown in the still image.
struct ATHLTHShareCounter: Equatable, Sendable {
    private enum Kind: Equatable, Sendable {
        case fixed
        case clock(seconds: Int, parts: Int)
        case number(value: Double, decimals: Int, separator: String, grouping: String)
    }

    let text: String
    private let kind: Kind
    private let suffix: String

    init(_ text: String, counts: Bool = true) {
        self.text = text
        let number = text.prefix { $0.isNumber || ":.,\u{00A0}\u{202F} ".contains($0) }
        let trimmed = number.trimmingCharacters(in: .whitespaces)
        guard counts, let first = trimmed.first, first.isNumber, trimmed.last?.isNumber == true else {
            kind = .fixed; suffix = ""
            return
        }
        suffix = String(text.dropFirst(trimmed.count))
        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
            guard (2...3).contains(parts.count), !parts.contains(nil) else { kind = .fixed; return }
            kind = .clock(seconds: parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }, parts: parts.count)
            return
        }
        // The last mark is a decimal mark unless exactly three digits follow it.
        var decimals = 0, separator = "", digits = trimmed
        if let mark = trimmed.lastIndex(where: { $0 == "." || $0 == "," }) {
            let count = trimmed.distance(from: mark, to: trimmed.endIndex) - 1
            if count != 3 {
                decimals = count
                separator = String(trimmed[mark])
                digits = String(trimmed[..<mark])
            }
        }
        let grouping = digits.first { !$0.isNumber }.map(String.init) ?? ""
        let whole = digits.filter(\.isNumber), rest = decimals > 0 ? String(trimmed.suffix(decimals)) : "0"
        guard let value = Double(whole + "." + rest) else { kind = .fixed; return }
        kind = .number(value: value, decimals: decimals, separator: separator, grouping: grouping)
    }

    func text(at progress: Double) -> String {
        guard progress < 1 else { return text }
        let progress = max(0, progress)
        switch kind {
        case .fixed:
            return text
        case .clock(let seconds, let parts):
            let now = Int(Double(seconds) * progress)
            return (parts == 3 ? String(format: "%d:%02d:%02d", now / 3600, now / 60 % 60, now % 60)
                    : String(format: "%d:%02d", now / 60, now % 60)) + suffix
        case .number(let value, let decimals, let separator, let grouping):
            let scale = pow(10, Double(decimals))
            let raw = Int((value * scale * progress).rounded(.down))
            var whole = String(raw / Int(scale))
            if !grouping.isEmpty && whole.count > 3 {
                var grouped = ""
                for (index, character) in whole.enumerated() {
                    if index > 0 && (whole.count - index).isMultiple(of: 3) { grouped += grouping }
                    grouped.append(character)
                }
                whole = grouped
            }
            guard decimals > 0 else { return whole + suffix }
            return whole + separator + String(format: "%0\(decimals)d", raw % Int(scale)) + suffix
        }
    }
}

/// Everything needed to draw one moment of the video. The preview and the
/// exported file use the same drawing, so they cannot differ.
struct ATHLTHShareVideoScene: Sendable, Identifiable {
    struct Metric: Sendable {
        let title: String
        let counter: ATHLTHShareCounter
    }

    static let size = CGSize(width: 360, height: 640)
    static let duration = 6.4
    private static let drawing = 0.5...4.6

    let id = UUID()
    /// Nil for a video without a background.
    let background: UIImage?
    let brand: UIImage?
    let ink: UIColor
    let shadow: UIColor?
    let title: String
    let metrics: [Metric]
    let notes: [String]
    let line: [CGPoint]
    /// The ground under the line, only for the 3D drawing.
    let base: [CGPoint]
    let efforts: [Double?]
    let onMap: Bool
    let showsEnds: Bool
    private let lengths: [CGFloat]
    private let order: [Int]

    init(background: UIImage?, brand: UIImage?, ink: UIColor, shadow: UIColor?, title: String, metrics: [Metric],
         notes: [String], line: [CGPoint], base: [CGPoint] = [], efforts: [Double?], onMap: Bool, showsEnds: Bool) {
        self.background = background
        self.brand = brand
        self.ink = ink
        self.shadow = shadow
        self.title = title
        self.metrics = metrics
        self.notes = notes
        self.line = line
        self.base = base.count == line.count ? base : []
        self.efforts = efforts.count == line.count ? efforts : Array(repeating: nil, count: line.count)
        self.onMap = onMap
        self.showsEnds = showsEnds
        var total: CGFloat = 0
        var lengths: [CGFloat] = line.isEmpty ? [] : [0]
        for (a, b) in zip(line, line.dropFirst()) {
            total += hypot(b.x - a.x, b.y - a.y)
            lengths.append(total)
        }
        self.lengths = lengths
        let ground = self.base
        order = ground.count >= 2 ? (0..<(ground.count - 1)).sorted {
            ground[$0].y + ground[$0 + 1].y < ground[$1].y + ground[$1 + 1].y
        } : Array(0..<max(0, line.count - 1))
    }

    /// 0 before the route starts and 1 when it is complete, soft at both ends.
    static func progress(at time: Double) -> Double {
        let t = min(max((time - drawing.lowerBound) / (drawing.upperBound - drawing.lowerBound), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Expects a coordinate system of `size` with its origin at the top left.
    func draw(in context: CGContext, at time: Double) {
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        let progress = Self.progress(at: time)
        let bounds = CGRect(origin: .zero, size: Self.size)
        context.saveGState()
        // A slow movement of the picture, finished together with the video.
        let zoom = 1 + 0.05 * CGFloat(1 - min(time / Self.duration, 1))
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: zoom, y: zoom)
        context.translateBy(x: -bounds.midX, y: -bounds.midY)
        background?.draw(in: bounds)
        drawRoute(in: context, progress: progress, time: time)
        context.restoreGState()
        drawText(in: context, progress: progress, alpha: CGFloat(min(max(time / 0.45, 0), 1)))
    }

    /// The part of the picture with something on it.
    var contentBounds: CGRect {
        let bounds = CGRect(origin: .zero, size: Self.size)
        var used = CGRect(x: Self.left - 6, y: Self.size.height - 56 - textHeight, width: Self.textWidth + 12, height: textHeight + 8)
        for point in line + base { used = used.union(CGRect(x: point.x, y: point.y, width: 0.1, height: 0.1).insetBy(dx: -20, dy: -20)) }
        return used.intersection(bounds)
    }

    private func color(_ index: Int) -> UIColor {
        if let a = efforts[index], let b = efforts[index + 1] { return ATHLTHShareEffortColor.uiColor((a + b) / 2) }
        return onMap ? ATHLTHShareEffortColor.route : ink
    }

    private func drawRoute(in context: CGContext, progress: Double, time: Double) {
        guard line.count >= 2, let total = lengths.last, total > 0 else { return }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if !onMap {
            // The whole shape is faintly visible from the start.
            context.setStrokeColor(ink.withAlphaComponent(0.16).cgColor)
            context.setLineWidth(3)
            context.addLines(between: base.isEmpty ? line : base)
            context.strokePath()
        }
        guard progress > 0 else { return }
        let reached = total * CGFloat(progress)
        let segment = min(line.count - 2, max(0, (lengths.firstIndex { $0 >= reached } ?? line.count - 1) - 1))
        let part = (reached - lengths[segment]) / max(lengths[segment + 1] - lengths[segment], 0.0001)
        func along(_ points: [CGPoint]) -> CGPoint {
            let a = points[segment], b = points[segment + 1], t = min(max(part, 0), 1)
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        let head = along(line)
        let width: CGFloat = onMap ? 5.2 : 4.6
        if onMap {
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(width + 3.4)
            context.addLines(between: Array(line[0...segment]) + [head])
            context.strokePath()
        }
        for index in order where index <= segment {
            let end = index == segment ? head : line[index + 1]
            let tint = color(index)
            if !base.isEmpty {
                let ground = index == segment ? along(base) : base[index + 1]
                drawWall([base[index], ground, end, line[index]], color: tint, context: context)
            }
            context.setStrokeColor(tint.cgColor)
            context.setLineWidth(width)
            context.move(to: line[index])
            context.addLine(to: end)
            context.strokePath()
        }
        if progress < 1 {
            let pulse = 10 + 2.5 * CGFloat(sin(time * 7))
            fillCircle(head, radius: pulse, color: UIColor.white.withAlphaComponent(0.32), context: context)
            fillCircle(head, radius: 6, color: .white, context: context)
            fillCircle(head, radius: 3.8, color: color(segment), context: context)
        }
        guard showsEnds else { return }
        let dark = ATHLTHShareVideoScene.midnight
        fillCircle(line[0], radius: 6, color: dark, context: context)
        fillCircle(line[0], radius: 3.8, color: .white, context: context)
        if progress >= 1, let last = line.last {
            // The finish lands with a small bounce.
            let since = min(max((time - Self.drawing.upperBound) / 0.35, 0), 1)
            let size = CGFloat(1 + 0.7 * sin(since * .pi))
            fillCircle(last, radius: 6.5 * size, color: .white, context: context)
            fillCircle(last, radius: 4 * size, color: dark, context: context)
        }
    }

    static let midnight = UIColor(red: 0.10, green: 0.18, blue: 0.27, alpha: 1)

    private func fillCircle(_ center: CGPoint, radius: CGFloat, color: UIColor, context: CGContext) {
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func drawWall(_ corners: [CGPoint], color: UIColor, context: CGContext) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color.withAlphaComponent(0.62).cgColor, color.withAlphaComponent(0.05).cgColor] as CFArray, locations: [0, 1]) else { return }
        context.saveGState()
        context.addLines(between: corners)
        context.closePath()
        context.clip()
        context.drawLinearGradient(gradient, start: CGPoint(x: corners[3].x, y: min(corners[2].y, corners[3].y)),
                                   end: CGPoint(x: corners[3].x, y: max(corners[0].y, corners[1].y)), options: [])
        context.restoreGState()
    }

    // MARK: Text

    private static let left: CGFloat = 26, textWidth: CGFloat = 308

    /// Lead number, then up to three numbers in each row.
    private var textHeight: CGFloat {
        let rows = CGFloat((max(0, metrics.count - 1) + 2) / 3)
        return 64 + (metrics.isEmpty ? 0 : 82) + rows * 52 + CGFloat(notes.count) * 18
    }

    private func drawText(in context: CGContext, progress: Double, alpha: CGFloat) {
        guard alpha > 0 else { return }
        var y = Self.size.height - 52 - textHeight
        brand?.draw(in: CGRect(x: Self.left - 6, y: y - 4, width: 42, height: 42), blendMode: .normal, alpha: alpha)
        write("ATHLTH", at: CGPoint(x: Self.left + 42, y: y + 8), width: 200, size: 15, weight: .semibold, kern: 4, alpha: alpha)
        y += 40
        write(title.uppercased(), at: CGPoint(x: Self.left, y: y), width: Self.textWidth, size: 12, weight: .semibold, kern: 2, alpha: alpha)
        y += 24
        if let lead = metrics.first {
            write(lead.counter.text(at: progress), at: CGPoint(x: Self.left, y: y), width: Self.textWidth, size: 50, weight: .semibold, kern: -1, alpha: alpha)
            write(lead.title, at: CGPoint(x: Self.left, y: y + 58), width: Self.textWidth, size: 12, weight: .medium, alpha: alpha * 0.8)
            y += 82
        }
        let column = (Self.textWidth - 20) / 3
        for (index, metric) in metrics.dropFirst().enumerated() {
            let point = CGPoint(x: Self.left + CGFloat(index % 3) * (column + 10), y: y + CGFloat(index / 3) * 52)
            write(metric.counter.text(at: progress), at: point, width: column, size: 21, weight: .semibold, alpha: alpha)
            write(metric.title, at: CGPoint(x: point.x, y: point.y + 27), width: column, size: 11, weight: .medium, alpha: alpha * 0.8)
        }
        y += CGFloat((max(0, metrics.count - 1) + 2) / 3) * 52
        for (index, note) in notes.enumerated() {
            write(note, at: CGPoint(x: Self.left, y: y + CGFloat(index) * 18), width: Self.textWidth, size: 12, weight: .medium, alpha: alpha * 0.9)
        }
    }

    private func write(_ text: String, at point: CGPoint, width: CGFloat, size: CGFloat, weight: UIFont.Weight,
                       kern: CGFloat = 0, alpha: CGFloat) {
        guard !text.isEmpty else { return }
        func string(_ size: CGFloat) -> NSAttributedString {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                .foregroundColor: ink.withAlphaComponent(alpha), .kern: kern
            ]
            if let shadow {
                let effect = NSShadow()
                effect.shadowColor = shadow.withAlphaComponent(0.45 * alpha)
                effect.shadowBlurRadius = 5
                effect.shadowOffset = .zero
                attributes[.shadow] = effect
            }
            return NSAttributedString(string: text, attributes: attributes)
        }
        let natural = string(size), measured = natural.size()
        guard measured.width > width else { natural.draw(at: point); return }
        // A long value becomes smaller and stays on the same baseline.
        let smaller = string(max(size * 0.5, size * width / measured.width))
        smaller.draw(at: CGPoint(x: point.x, y: point.y + (measured.height - smaller.size().height) * 0.8))
    }
}

/// Plays the scene again and again without making a file.
struct ATHLTHShareVideoPreview: View {
    let scene: ATHLTHShareVideoScene
    let paused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused || reduceMotion)) { timeline in
            let length = ATHLTHShareVideoScene.duration + 0.5
            let time = reduceMotion ? ATHLTHShareVideoScene.duration
                : max(0, timeline.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: length)
            Canvas(opaque: scene.background != nil) { context, size in
                context.withCGContext { graphics in
                    graphics.scaleBy(x: size.width / ATHLTHShareVideoScene.size.width, y: size.height / ATHLTHShareVideoScene.size.height)
                    scene.draw(in: graphics, at: min(time, ATHLTHShareVideoScene.duration))
                }
            }
        }
        .background {
            if scene.background == nil {
                ATHLTHWorkoutSharePreviewMat(lightInk: scene.ink != ATHLTHShareVideoScene.midnight).equatable()
            }
        }
        .onChange(of: scene.id) { _, _ in start = Date() }
        .accessibilityHidden(true)
    }
}

enum ATHLTHShareVideoExporter {
    enum Failure: Error { case notWritten }
    static let framesPerSecond: Int32 = 30

    /// A new folder for each file, so an earlier share is never replaced
    /// while another app is still reading it.
    /// Only a QuickTime file can keep a clear background.
    static func temporaryURL(transparent: Bool = false) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("athlth-share-video", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(transparent ? "ATHLTH.mov" : "ATHLTH.mp4")
    }

    static func removeOldFiles() {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory
            .appendingPathComponent("athlth-share-video", isDirectory: true))
    }

    /// Runs away from the main thread. `pixels` is lower only in tests.
    nonisolated static func export(_ scene: ATHLTHShareVideoScene, to url: URL,
                                   pixels: CGSize = CGSize(width: 1080, height: 1920),
                                   duration: Double = ATHLTHShareVideoScene.duration) async throws {
        let width = Int(pixels.width), height = Int(pixels.height)
        let transparent = scene.background == nil
        let writer = try AVAssetWriter(outputURL: url, fileType: transparent ? .mov : .mp4)
        var compression: [String: Any] = [AVVideoAverageBitRateKey: max(1_000_000, width * height * 5)]
        if !transparent { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let settings: [String: Any] = [
            AVVideoCodecKey: transparent ? AVVideoCodecType.hevcWithAlpha : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression
        ]
        // Some devices cannot write a clear background. Fail, instead of crashing.
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw Failure.notWritten }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw Failure.notWritten }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.notWritten }
        writer.startSession(atSourceTime: .zero)
        do {
            let frames = max(1, Int(duration * Double(framesPerSecond)))
            for frame in 0..<frames {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? Failure.notWritten }
                    try await Task.sleep(for: .milliseconds(4))
                }
                try Task.checkCancellation()
                try autoreleasepool {
                    guard let pool = adaptor.pixelBufferPool else { throw Failure.notWritten }
                    var created: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
                    guard let buffer = created else { throw Failure.notWritten }
                    CVPixelBufferLockBaseAddress(buffer, [])
                    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { throw Failure.notWritten }
                    // The memory is used again, and may hold an earlier picture.
                    if transparent { context.clear(CGRect(x: 0, y: 0, width: width, height: height)) }
                    // Core Graphics counts from the bottom, the scene from the top.
                    context.translateBy(x: 0, y: CGFloat(height))
                    context.scaleBy(x: CGFloat(width) / ATHLTHShareVideoScene.size.width, y: -CGFloat(height) / ATHLTHShareVideoScene.size.height)
                    scene.draw(in: context, at: Double(frame) / Double(framesPerSecond))
                    let time = CMTime(value: CMTimeValue(frame), timescale: framesPerSecond)
                    guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? Failure.notWritten }
                }
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? Failure.notWritten }
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
