import CoreImage.CIFilterBuiltins
import UIKit

/// The ATHLTH code: a black and gold weight plate with the profile's QR code in
/// white on its dial. The plate, the gold ring and the gold mark are a finished
/// picture; only the code is drawn for each profile.
/// The real code is the square in the middle. The same pattern continues out to
/// the gold ring as decoration, one empty module away from the code, which kept
/// it as easy to read as without decoration.
/// Modules under and right beside the mark are left out, and the highest error
/// correction level restores them when the code is scanned. Do not change these
/// proportions, the corners or the color without new scanning tests.
@MainActor
enum ATHLTHShareQRCode {
    /// Shares of the width of the plate. They match the picture of the plate.
    private static let codeShare: CGFloat = 0.5
    private static let dialRadiusShare: CGFloat = 121.0 / 344.0
    /// The width of the mark in the picture as a share of the code.
    private static let markShare: CGFloat = 0.66

    /// The finished plate with clear corners.
    static func image(_ text: String, side: CGFloat = 1_032) -> UIImage? {
        guard let modules = modules(for: text), let plate = UIImage(named: "ATHLTHShareWeightPlate") else { return nil }
        let count = modules.count
        let codeSide = side * codeShare
        let unit = codeSide / CGFloat(count)
        var markFrame = CGRect.zero
        let mark = ATHLTHShareBrandMask.cropped(side: 1_000)
        if let mark {
            let width = codeSide * markShare
            let height = width * CGFloat(mark.height) / CGFloat(mark.width)
            markFrame = CGRect(x: (codeSide - width) / 2, y: (codeSide - height) / 2, width: width, height: height)
        }
        let visible = visibleModules(modules, unit: unit, mark: mark, markFrame: markFrame)
        let pattern = decoration(count: count, radius: side * dialRadiusShare / unit)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            let bounds = CGRect(x: 0, y: 0, width: side, height: side)
            context.saveGState()
            UIBezierPath(ovalIn: bounds).addClip()
            plate.draw(in: bounds)
            context.restoreGState()

            context.translateBy(x: (side - codeSide) / 2, y: (side - codeSide) / 2)
            UIColor.white.setFill()
            fillLines(visible, firstIndex: 0, unit: unit)
            fillLines(pattern.modules, firstIndex: -pattern.margin, unit: unit)
            for corner in [(0, 0), (0, count - 7), (count - 7, 0)] {
                let outer = CGRect(x: CGFloat(corner.1) * unit, y: CGFloat(corner.0) * unit, width: 7 * unit, height: 7 * unit)
                let frame = UIBezierPath(roundedRect: outer, cornerRadius: unit * 2.3)
                frame.append(UIBezierPath(roundedRect: outer.insetBy(dx: unit, dy: unit), cornerRadius: unit * 1.45))
                frame.usesEvenOddFillRule = true
                frame.fill()
                UIBezierPath(roundedRect: outer.insetBy(dx: 2 * unit, dy: 2 * unit), cornerRadius: unit).fill()
            }
        }
    }

    /// Modules that touch vertically become one rounded line.
    private static func fillLines(_ modules: [[Bool]], firstIndex: Int, unit: CGFloat) {
        let count = modules.count
        for column in 0..<count {
            var row = 0
            while row < count {
                guard modules[row][column] else { row += 1; continue }
                let start = row
                while row < count, modules[row][column] { row += 1 }
                let line = CGRect(x: (CGFloat(column + firstIndex) + 0.1) * unit, y: (CGFloat(start + firstIndex) + 0.1) * unit,
                                  width: 0.8 * unit, height: (CGFloat(row - start) - 0.2) * unit)
                UIBezierPath(roundedRect: line, cornerRadius: 0.4 * unit).fill()
            }
        }
    }

    /// The pattern between the code and the gold ring. It carries no data and
    /// is the same for everyone. The radius is counted in modules.
    private static func decoration(count: Int, radius: CGFloat) -> (modules: [[Bool]], margin: Int) {
        let margin = max(0, Int((radius - CGFloat(count) / 2).rounded(.up)))
        let size = count + 2 * margin
        let center = CGFloat(size) / 2
        var state: UInt64 = 21
        var result = Array(repeating: Array(repeating: false, count: size), count: size)
        for row in 0..<size {
            for column in 0..<size {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let filled = (state >> 40) & 1 == 1
                let besideCode = row >= margin - 1 && row <= margin + count
                    && column >= margin - 1 && column <= margin + count
                let distance = hypot(CGFloat(column) + 0.5 - center, CGFloat(row) + 0.5 - center)
                result[row][column] = filled && !besideCode && distance + 0.5 <= radius
            }
        }
        return (result, margin)
    }

    /// Dark modules outside the finder patterns with clear air to the mark.
    private static func visibleModules(_ modules: [[Bool]], unit: CGFloat,
                                       mark: ATHLTHShareBrandMask.Cropped?, markFrame: CGRect) -> [[Bool]] {
        let count = modules.count
        var offsets: [CGPoint] = [.zero]
        for radius in [CGFloat(0.3), 0.6, 0.9] {
            for step in 0..<16 {
                let angle = CGFloat(step) * CGFloat.pi / 8
                offsets.append(CGPoint(x: cos(angle) * radius * unit, y: sin(angle) * radius * unit))
            }
        }
        var result = modules
        for row in 0..<count {
            for column in 0..<count where modules[row][column] {
                if isFinder(row, column, count) { result[row][column] = false; continue }
                guard let mark else { continue }
                let x = (CGFloat(column) + 0.5) * unit - markFrame.minX
                let y = (CGFloat(row) + 0.5) * unit - markFrame.minY
                for offset in offsets {
                    let point = CGPoint(x: (x + offset.x) / markFrame.width, y: (y + offset.y) / markFrame.height)
                    if mark.contains(point) { result[row][column] = false; break }
                }
            }
        }
        return result
    }

    private static func isFinder(_ row: Int, _ column: Int, _ count: Int) -> Bool {
        (row < 7 && (column < 7 || column >= count - 7)) || (row >= count - 7 && column < 7)
    }

    /// The dark modules, row by row from the top, without the empty border.
    static func modules(for text: String) -> [[Bool]]? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        // The mark covers modules, so the highest level is required.
        filter.correctionLevel = "H"
        guard let output = filter.outputImage,
              let code = CIContext().createCGImage(output, from: output.extent) else { return nil }
        let width = code.width, height = code.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(code, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        // Finder patterns reach three corners, so the dark area is the code.
        let dark = pixels.indices.filter { pixels[$0] < 128 }
        guard let top = dark.first.map({ $0 / width }), let bottom = dark.last.map({ $0 / width }),
              let left = dark.map({ $0 % width }).min() else { return nil }
        let count = bottom - top + 1
        guard count >= 21, (count - 17) % 4 == 0, left + count <= width else { return nil }
        return (0..<count).map { row in
            (0..<count).map { column in pixels[(top + row) * width + left + column] < 128 }
        }
    }
}
