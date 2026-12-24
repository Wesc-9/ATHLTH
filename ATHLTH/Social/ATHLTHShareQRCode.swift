import CoreImage.CIFilterBuiltins
import UIKit

/// The ATHLTH code: a complete QR code with the ATHLTH mark drawn inside it.
/// Every module of the code is kept. The mark is only a pale surface behind
/// them and a bronze color on the dark ones, so nothing has to be repaired by
/// error correction when it is scanned.
@MainActor
enum ATHLTHShareQRCode {
    /// Without a quiet zone: the white card around it must leave at least four
    /// modules of space on every side.
    static func image(_ text: String, side: CGFloat = 900) -> UIImage? {
        guard let modules = modules(for: text) else { return nil }
        let count = modules.count
        let unit = side / CGFloat(count)
        let night = UIColor(red: 0.07, green: 0.12, blue: 0.18, alpha: 1)
        let bronze = UIColor(red: 0.50, green: 0.33, blue: 0.10, alpha: 1)
        let sand = UIColor(red: 0.93, green: 0.83, blue: 0.66, alpha: 1)
        let mark = ATHLTHShareBrandMask.cropped(side: 1_000)
        var markFrame = CGRect.zero
        if let mark {
            let width = side * 0.92
            let height = width * CGFloat(mark.height) / CGFloat(mark.width)
            markFrame = CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            if let mark {
                UIImage(cgImage: mark.image).withTintColor(sand).draw(in: markFrame)
            }
            for row in 0..<count {
                for column in 0..<count where modules[row][column] && !isFinder(row, column, count) {
                    let cell = CGRect(x: CGFloat(column) * unit, y: CGFloat(row) * unit, width: unit, height: unit)
                    if let mark, mark.contains(CGPoint(x: (cell.midX - markFrame.minX) / markFrame.width,
                                                       y: (cell.midY - markFrame.minY) / markFrame.height)) {
                        bronze.setFill()
                        UIBezierPath(roundedRect: cell, cornerRadius: unit * 0.3).fill()
                    } else {
                        night.setFill()
                        context.fillEllipse(in: cell.insetBy(dx: unit * 0.01, dy: unit * 0.01))
                    }
                }
            }
            for corner in [(0, 0), (0, count - 7), (count - 7, 0)] {
                let outer = CGRect(x: CGFloat(corner.1) * unit, y: CGFloat(corner.0) * unit, width: 7 * unit, height: 7 * unit)
                night.setFill()
                UIBezierPath(roundedRect: outer, cornerRadius: unit * 1.6).fill()
                UIColor.white.setFill()
                UIBezierPath(roundedRect: outer.insetBy(dx: unit, dy: unit), cornerRadius: unit * 0.9).fill()
                night.setFill()
                UIBezierPath(roundedRect: outer.insetBy(dx: 2 * unit, dy: 2 * unit), cornerRadius: unit * 0.7).fill()
            }
        }
    }

    private static func isFinder(_ row: Int, _ column: Int, _ count: Int) -> Bool {
        (row < 7 && (column < 7 || column >= count - 7)) || (row >= count - 7 && column < 7)
    }

    /// The dark modules, row by row from the top, without the empty border.
    static func modules(for text: String) -> [[Bool]]? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        // The highest level also gives the mark enough modules to be clear.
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
