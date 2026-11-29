import SwiftUI

/// Small, consistent anatomical pictograms for muscle-group choices.
/// A muted body outline and a highlighted muscle region are more precise
/// than unrelated workout symbols (or a hand icon for forearms).
struct ATHLTHMuscleGroupIcon: View {
    let group: ExerciseMuscleGroup
    var size: CGFloat = 30
    var tint: Color = ATHLTHPlanDesign.accentInk

    var body: some View {
        Canvas { context, canvasSize in
            let sx = canvasSize.width / 40
            let sy = canvasSize.height / 40
            let base = tint.opacity(0.25)

            func ellipse(_ x: CGFloat, _ y: CGFloat,
                         _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(
                    x: x * sx, y: y * sy, width: w * sx, height: h * sy
                ))
            }

            // Filled anatomical silhouette with distinct torso, limbs and joints.
            func shape(_ points: [(CGFloat, CGFloat)], color: Color) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: CGPoint(x: first.0 * sx, y: first.1 * sy))
                for point in points.dropFirst() {
                    path.addLine(to: CGPoint(x: point.0 * sx, y: point.1 * sy))
                }
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            context.fill(ellipse(16.5, 0.5, 7, 8), with: .color(base))
            shape([(18,8),(22,8),(23,11),(27,12),(26,19),(24,24),(25,27),(20,29),(15,27),(16,24),(14,19),(13,12),(17,11)], color: base)
            shape([(13,12),(10,13),(8,19),(5,29),(7,32),(10,29),(13,21),(16,15)], color: base)
            shape([(27,12),(30,13),(32,19),(35,29),(33,32),(30,29),(27,21),(24,15)], color: base)
            shape([(15,26),(20,28),(19,33),(17,39),(12,39),(14,33)], color: base)
            shape([(25,26),(20,28),(21,33),(23,39),(28,39),(26,33)], color: base)

            func muscle(_ x: CGFloat, _ y: CGFloat,
                        _ w: CGFloat, _ h: CGFloat) {
                context.fill(ellipse(x, y, w, h), with: .color(tint))
            }

            switch group {
            case .chest:
                muscle(14.5, 13, 5.2, 6)
                muscle(20.3, 13, 5.2, 6)
            case .back:
                shape([(14,13),(19,15),(19,24),(16,21)], color: tint)
                shape([(26,13),(21,15),(21,24),(24,21)], color: tint)
            case .shoulders:
                muscle(11, 12, 5.5, 5.5)
                muscle(23.5, 12, 5.5, 5.5)
            case .biceps:
                muscle(10, 17, 4.5, 6.2)
                muscle(25.5, 17, 4.5, 6.2)
            case .triceps:
                muscle(9.2, 19.5, 3.6, 5.6)
                muscle(27.2, 19.5, 3.6, 5.6)
            case .forearms:
                muscle(6.1, 25, 4.3, 6.8)
                muscle(29.6, 25, 4.3, 6.8)
            case .core:
                for y in [19.0, 22.0, 25.0] {
                    muscle(17, y, 2.7, 2.6)
                    muscle(20.3, y, 2.7, 2.6)
                }
            case .glutes:
                muscle(15.2, 25, 5, 4.6)
                muscle(19.8, 25, 5, 4.6)
            case .quads:
                muscle(14.5, 27, 4.8, 7)
                muscle(20.7, 27, 4.8, 7)
            case .hamstrings:
                muscle(16.2, 29.7, 3.6, 6.7)
                muscle(20.2, 29.7, 3.6, 6.7)
            case .calves:
                muscle(12.4, 34.8, 4.5, 4.3)
                muscle(23.1, 34.8, 4.5, 4.3)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(group.title)
    }
}
