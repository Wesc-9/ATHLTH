import Foundation

/// Which plates go on each side of the bar. Counts in quarter kilograms, so
/// 1.25 kg plates never pick up rounding errors.
enum StrengthPlateLoading {
    struct Stack: Equatable, Identifiable {
        let kilograms: Double
        let count: Int
        var id: Double { kilograms }
    }

    struct Load: Equatable {
        /// Heaviest first, the order they go on the bar.
        let stacks: [Stack]
        /// Bar and plates on both sides.
        let totalKilograms: Double
        /// What the chosen plates cannot reach.
        let missingKilograms: Double

        var isExact: Bool { missingKilograms < 0.01 }
        var isBarOnly: Bool { stacks.isEmpty }
    }

    static let allPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25, 0.5]
    static let standardPlates: Set<Double> = [25, 20, 15, 10, 5, 2.5, 1.25]
    static let maximumKilograms: Double = 600

    /// The heaviest load that does not pass the target, with as few plates as
    /// possible. Nil when the target is lighter than the bar.
    static func load(
        totalKilograms: Double, barKilograms: Double, available: Set<Double>
    ) -> Load? {
        guard totalKilograms.isFinite, barKilograms.isFinite, barKilograms >= 0,
              totalKilograms + 0.001 >= barKilograms else { return nil }
        let perSide = (min(totalKilograms, maximumKilograms) - barKilograms) / 2
        let target = max(0, Int((perSide * 4 + 0.001).rounded(.down)))
        let plates = allPlates
            .filter(available.contains)
            .map { (kilograms: $0, units: Int(($0 * 4).rounded())) }

        // fewest[n] is the number of plates that make exactly n units, and
        // last[n] the plate that was added to get there.
        var fewest = [Int?](repeating: nil, count: target + 1)
        var last = [Int](repeating: -1, count: target + 1)
        fewest[0] = 0
        if target > 0 {
            for amount in 1...target {
                for (index, plate) in plates.enumerated() where plate.units <= amount {
                    guard let before = fewest[amount - plate.units] else { continue }
                    if fewest[amount].map({ before + 1 < $0 }) ?? true {
                        fewest[amount] = before + 1
                        last[amount] = index
                    }
                }
            }
        }

        let reached = fewest.lastIndex { $0 != nil } ?? 0
        var counts = [Int](repeating: 0, count: plates.count)
        var remaining = reached
        while remaining > 0 {
            let index = last[remaining]
            counts[index] += 1
            remaining -= plates[index].units
        }

        let loaded = barKilograms + Double(reached) / 2
        return Load(
            stacks: zip(plates, counts).compactMap { plate, count in
                count > 0 ? Stack(kilograms: plate.kilograms, count: count) : nil
            },
            totalKilograms: loaded,
            missingKilograms: max(0, totalKilograms - loaded)
        )
    }

    /// "25 + 5 + 1,25", or "2 × 25 + 10" when a plate is used more than once.
    static func perSideText(_ stacks: [Stack]) -> String {
        stacks.map { stack in
            let plate = kilogramsText(stack.kilograms)
            return stack.count == 1 ? plate : "\(stack.count) × \(plate)"
        }
        .joined(separator: " + ")
    }

    static func kilogramsText(_ value: Double) -> String {
        value.formatted(
            .number.precision(.fractionLength(0...2)).locale(ATHLTHMetricText.locale)
        )
    }
}
