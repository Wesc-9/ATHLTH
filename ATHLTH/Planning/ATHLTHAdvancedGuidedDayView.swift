import SwiftUI

/// Local, draft-scoped drag identity. Never accepts a foreign plan's payload.
struct ATHLTHPlanDragPayload {
    let dateKey: Int
    let workout: Int
    let block: UUID?

    static func encode(scope: String, key: Int, workout: Int, block: UUID? = nil) -> String {
        "\(scope)|\(key)|\(workout)|\(block?.uuidString ?? "-")"
    }

    static func insertionIndex(from source: Int, before boundary: Int, count: Int) -> Int? {
        guard count > 0, (0..<count).contains(source), (0...count).contains(boundary) else { return nil }
        let insertion = boundary > source ? boundary - 1 : boundary
        return insertion == source ? nil : insertion
    }

    static func decode(_ value: String, scope: String) -> Self? {
        let fields = value.split(separator: "|")
        guard fields.count == 4, fields[0] == scope,
              let key = Int(fields[1]), let workout = Int(fields[2]), workout >= 0 else { return nil }
        let block = UUID(uuidString: String(fields[3]))
        guard fields[3] == "-" || block != nil else { return nil }
        return Self(dateKey: key, workout: workout, block: block)
    }
}

struct ATHLTHPlanDropHighlight: ViewModifier {
    var insertion = false
    let action: (String) -> Bool
    @State private var targeted = false

    init(insertion: Bool = false, action: @escaping (String) -> Bool) {
        self.insertion = insertion
        self.action = action
    }

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .dropDestination(for: String.self, action: { items, _ in
                items.first.map(action) ?? false
            }, isTargeted: { targeted = $0 })
            .overlay(alignment: .top) {
                if targeted && insertion {
                    Capsule().fill(ATHLTHTrainDesign.bronze)
                        .frame(height: 3)
                        .offset(y: -2)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if targeted && !insertion {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(ATHLTHTrainDesign.bronze, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
    }
}

