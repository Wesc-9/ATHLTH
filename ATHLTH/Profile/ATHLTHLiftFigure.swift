import SwiftUI

/// Original ATHLTH symbols for the strength lifts, so each record shows the
/// lift itself instead of the same dumbbell. Drawn in a unit square.
enum ATHLTHLift: CaseIterable {
    case benchPress, backSquat, frontSquat, deadlift, shoulderPress, pullUp, chinUp, dip

    fileprivate enum Part {
        case line(CGFloat, [(CGFloat, CGFloat)])
        case dot(CGFloat, CGFloat, CGFloat)
        case ring(CGFloat, CGFloat, CGFloat, CGFloat)
        case plate(CGFloat, CGFloat, CGFloat, CGFloat)
    }

    fileprivate var parts: [Part] {
        switch self {
        case .benchPress:
            return [
                .ring(0.36, 0.2, 0.12, 0.07),
                .dot(0.36, 0.2, 0.035),
                .line(0.082, [(0.36, 0.33), (0.36, 0.55)]),
                .dot(0.17, 0.555, 0.078),
                .line(0.082, [(0.31, 0.585), (0.62, 0.585)]),
                .line(0.082, [(0.62, 0.585), (0.77, 0.52), (0.8, 0.86)]),
                .line(0.05, [(0.1, 0.7), (0.68, 0.7)]),
                .line(0.05, [(0.2, 0.7), (0.2, 0.9)]),
                .line(0.05, [(0.58, 0.7), (0.58, 0.9)])
            ]
        case .backSquat:
            return [
                .line(0.05, [(0.05, 0.35), (0.95, 0.35)]),
                .plate(0.115, 0.2, 0.075, 0.3),
                .plate(0.81, 0.2, 0.075, 0.3),
                .dot(0.5, 0.19, 0.083),
                .line(0.082, [(0.5, 0.39), (0.5, 0.62)]),
                .line(0.066, [(0.4, 0.41), (0.3, 0.5), (0.29, 0.37)]),
                .line(0.066, [(0.6, 0.41), (0.7, 0.5), (0.71, 0.37)]),
                .line(0.082, [(0.5, 0.62), (0.25, 0.66), (0.31, 0.93)]),
                .line(0.082, [(0.5, 0.62), (0.75, 0.66), (0.69, 0.93)])
            ]
        case .frontSquat:
            return [
                .line(0.05, [(0.05, 0.42), (0.95, 0.42)]),
                .plate(0.115, 0.27, 0.075, 0.3),
                .plate(0.81, 0.27, 0.075, 0.3),
                .dot(0.5, 0.2, 0.083),
                .line(0.082, [(0.5, 0.36), (0.5, 0.64)]),
                .line(0.066, [(0.4, 0.34), (0.34, 0.52), (0.58, 0.43)]),
                .line(0.066, [(0.6, 0.34), (0.66, 0.52), (0.42, 0.43)]),
                .line(0.082, [(0.5, 0.64), (0.25, 0.68), (0.31, 0.94)]),
                .line(0.082, [(0.5, 0.64), (0.75, 0.68), (0.69, 0.94)])
            ]
        case .deadlift:
            return [
                .dot(0.27, 0.2, 0.083),
                .line(0.082, [(0.36, 0.3), (0.66, 0.45)]),
                .line(0.082, [(0.66, 0.45), (0.54, 0.65), (0.64, 0.91), (0.53, 0.91)]),
                .line(0.07, [(0.37, 0.32), (0.36, 0.7)]),
                .ring(0.36, 0.77, 0.135, 0.07),
                .dot(0.36, 0.77, 0.035)
            ]
        case .shoulderPress:
            return [
                .line(0.05, [(0.05, 0.15), (0.95, 0.15)]),
                .plate(0.115, 0.025, 0.075, 0.25),
                .plate(0.81, 0.025, 0.075, 0.25),
                .dot(0.5, 0.32, 0.083),
                .line(0.082, [(0.5, 0.47), (0.5, 0.69)]),
                .line(0.072, [(0.5, 0.47), (0.32, 0.43), (0.32, 0.17)]),
                .line(0.072, [(0.5, 0.47), (0.68, 0.43), (0.68, 0.17)]),
                .line(0.082, [(0.5, 0.69), (0.38, 0.95)]),
                .line(0.082, [(0.5, 0.69), (0.62, 0.95)])
            ]
        case .pullUp:
            return [
                .line(0.06, [(0.06, 0.09), (0.94, 0.09)]),
                .dot(0.5, 0.21, 0.083),
                .line(0.082, [(0.5, 0.37), (0.5, 0.64)]),
                .line(0.072, [(0.5, 0.37), (0.27, 0.34), (0.2, 0.11)]),
                .line(0.072, [(0.5, 0.37), (0.73, 0.34), (0.8, 0.11)]),
                .line(0.082, [(0.5, 0.64), (0.42, 0.79), (0.47, 0.94)]),
                .line(0.082, [(0.5, 0.64), (0.58, 0.79), (0.53, 0.94)])
            ]
        case .chinUp:
            return [
                .line(0.06, [(0.06, 0.09), (0.94, 0.09)]),
                .dot(0.5, 0.22, 0.083),
                .line(0.082, [(0.5, 0.38), (0.5, 0.65)]),
                .line(0.072, [(0.5, 0.38), (0.31, 0.42), (0.36, 0.11)]),
                .line(0.072, [(0.5, 0.38), (0.69, 0.42), (0.64, 0.11)]),
                .line(0.082, [(0.5, 0.65), (0.42, 0.8), (0.47, 0.95)]),
                .line(0.082, [(0.5, 0.65), (0.58, 0.8), (0.53, 0.95)])
            ]
        case .dip:
            return [
                .dot(0.5, 0.14, 0.083),
                .line(0.082, [(0.5, 0.3), (0.5, 0.58)]),
                .line(0.072, [(0.5, 0.3), (0.31, 0.27), (0.2, 0.47)]),
                .line(0.072, [(0.5, 0.3), (0.69, 0.27), (0.8, 0.47)]),
                .line(0.06, [(0.09, 0.51), (0.31, 0.51)]),
                .line(0.06, [(0.69, 0.51), (0.91, 0.51)]),
                .line(0.05, [(0.2, 0.51), (0.2, 0.94)]),
                .line(0.05, [(0.8, 0.51), (0.8, 0.94)]),
                .line(0.082, [(0.5, 0.58), (0.42, 0.72), (0.48, 0.86)]),
                .line(0.082, [(0.5, 0.58), (0.58, 0.72), (0.52, 0.86)])
            ]
        }
    }
}

struct ATHLTHLiftFigure: Shape {
    let lift: ATHLTHLift

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * side, y: origin.y + y * side)
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
            let center = point(x, y)
            let r = radius * side
            return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
        }
        var result = Path()
        for part in lift.parts {
            switch part {
            case .line(let width, let points):
                var line = Path()
                line.addLines(points.map { point($0.0, $0.1) })
                let style = StrokeStyle(lineWidth: width * side, lineCap: .round, lineJoin: .round)
                result.addPath(line.strokedPath(style))
            case .dot(let x, let y, let radius):
                result.addPath(circle(x, y, radius))
            case .ring(let x, let y, let radius, let width):
                result.addPath(circle(x, y, radius - width / 2).strokedPath(StrokeStyle(lineWidth: width * side)))
            case .plate(let x, let y, let width, let height):
                let frame = CGRect(origin: point(x, y), size: CGSize(width: width * side, height: height * side))
                result.addPath(Path(roundedRect: frame, cornerRadius: 0.025 * side))
            }
        }
        return result
    }
}

extension ProfileFeaturedRecordKind {
    var lift: ATHLTHLift? {
        switch self {
        case .strengthBenchPress: return .benchPress
        case .strengthBackSquat: return .backSquat
        case .strengthFrontSquat: return .frontSquat
        case .strengthDeadlift: return .deadlift
        case .strengthShoulderPress: return .shoulderPress
        case .strengthPullUps: return .pullUp
        case .strengthChinUps: return .chinUp
        case .strengthDips: return .dip
        default: return nil
        }
    }
}
