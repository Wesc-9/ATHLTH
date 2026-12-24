import CoreImage.CIFilterBuiltins
import UIKit

/// The ATHLTH code: a QR code with the whole ATHLTH mark in gold at its center.
/// Modules under and right beside the mark are left out, and the highest error
/// correction level restores them when the code is scanned. The mark must not
/// grow past `markShare` without new scanning tests: at 0.72 reading got worse.
@MainActor
enum ATHLTHShareQRCode {
    /// The width of the mark as a share of the code.
    private static let markShare: CGFloat = 0.66

    /// Without a quiet zone: the white card around it must leave at least four
    /// modules of space on every side.
    static func image(_ text: String, side: CGFloat = 984) -> UIImage? {
        guard let modules = modules(for: text) else { return nil }
        let count = modules.count
        let unit = side / CGFloat(count)
        let night = UIColor(red: 0.055, green: 0.095, blue: 0.15, alpha: 1)
        let gold = UIColor(red: 0.79, green: 0.60, blue: 0.30, alpha: 1)
        let bronze = UIColor(red: 0.55, green: 0.37, blue: 0.13, alpha: 1)
        let mark = ATHLTHShareBrandMask.cropped(side: 1_000)
        var markFrame = CGRect.zero
        if let mark {
            let width = side * markShare
            let height = width * CGFloat(mark.height) / CGFloat(mark.width)
            markFrame = CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height)
        }
        let visible = visibleModules(modules, unit: unit, mark: mark, markFrame: markFrame)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            night.setFill()
            for column in 0..<count {
                var row = 0
                while row < count {
                    guard visible[row][column] else { row += 1; continue }
                    let start = row
                    while row < count, visible[row][column] { row += 1 }
                    // Modules that touch vertically become one rounded line.
                    let line = CGRect(x: (CGFloat(column) + 0.1) * unit, y: (CGFloat(start) + 0.1) * unit,
                                      width: 0.8 * unit, height: (CGFloat(row - start) - 0.2) * unit)
                    UIBezierPath(roundedRect: line, cornerRadius: 0.4 * unit).fill()
                }
            }
            for corner in [(0, 0), (0, count - 7), (count - 7, 0)] {
                let outer = CGRect(x: CGFloat(corner.1) * unit, y: CGFloat(corner.0) * unit, width: 7 * unit, height: 7 * unit)
                night.setFill()
                UIBezierPath(roundedRect: outer, cornerRadius: unit * 2).fill()
                UIColor.white.setFill()
                UIBezierPath(roundedRect: outer.insetBy(dx: unit, dy: unit), cornerRadius: unit * 1.2).fill()
                bronze.setFill()
                UIBezierPath(roundedRect: outer.insetBy(dx: 2 * unit, dy: 2 * unit), cornerRadius: unit * 0.9).fill()
            }
            if let mark {
                goldMark(mark, size: markFrame.size, from: gold, to: bronze).draw(in: markFrame)
            }
        }
    }

    /// The mark filled with a gradient from the top left to the bottom right.
    private static func goldMark(_ mark: ATHLTHShareBrandMask.Cropped, size: CGSize,
                                 from first: UIColor, to last: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let bounds = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let colors = [first.cgColor, last.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            // Keeps the gradient only where the mark is filled.
            UIImage(cgImage: mark.image).draw(in: bounds, blendMode: .destinationIn, alpha: 1)
        }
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
