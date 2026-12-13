import Foundation

struct TodayEvent: Equatable {
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
}

/// What the calendar icon shows: a dot while something is left today, and bubble lines.
struct CalendarSummary: Equatable {
    var dot: Bool
    var lines: [String]
}

/// Today's events still ahead or under way, in time order, all-day ones first; at most `limit` lines.
func calendarSummary(_ events: [TodayEvent], now: Date, limit: Int = 5) -> CalendarSummary {
    let left = events.filter { $0.end > now }.sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    guard !left.isEmpty else { return CalendarSummary(dot: false, lines: [String(localized: "Nothing more today")]) }
    let time = DateFormatter()
    time.dateStyle = .none
    time.timeStyle = .short
    var lines = left.prefix(limit).map { e in
        let when = e.allDay ? String(localized: "All day") : e.start <= now ? String(localized: "Now") : time.string(from: e.start)
        return "\(when)  \(e.title)"
    }
    if left.count > limit { lines.append(String(localized: "+\(left.count - limit) more")) }
    return CalendarSummary(dot: true, lines: lines)
}
