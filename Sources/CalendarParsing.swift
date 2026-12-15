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
    var events: [TodayEvent] = []   // the same events as the lines, for the drawn bubble
    var more = 0                    // events left beyond those
}

/// "in 2h 15m" before an event, "Now" while it runs, "All day" for one without hours.
func calendarUntil(_ event: TodayEvent, now: Date) -> String {
    if event.allDay { return String(localized: "All day") }
    if event.start <= now { return String(localized: "Now") }
    let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
    let span = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    return String(localized: "in \(span)")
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
    return CalendarSummary(dot: true, lines: lines, events: Array(left.prefix(limit)), more: max(0, left.count - limit))
}
