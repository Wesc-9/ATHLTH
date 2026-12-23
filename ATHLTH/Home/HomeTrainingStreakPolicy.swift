import Foundation

/// Consecutive calendar weeks with at least one training day. The current
/// week adds to the streak once trained, and never breaks it before it ends.
enum HomeTrainingStreakPolicy {
    static func weeks(activeDays: [Date], now: Date = Date(), calendar base: Calendar = .current) -> Int {
        var calendar = base
        calendar.firstWeekday = 2
        func week(_ date: Date) -> Date? { calendar.dateInterval(of: .weekOfYear, for: date)?.start }
        let active = Set(activeDays.filter { $0 <= now }.compactMap(week))
        guard var cursor = week(now) else { return 0 }
        if !active.contains(cursor) {
            guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) else { return 0 }
            cursor = previous
        }
        var count = 0
        while active.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }
}
