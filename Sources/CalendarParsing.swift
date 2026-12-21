import Foundation

struct TodayEvent: Equatable {
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var link: URL? = nil   // video call in the event (Meet, Zoom, Teams, Webex, FaceTime)
}

/// The first video call link in an event's URL, location or notes.
func meetingLink(_ texts: [String?]) -> URL? {
    let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    for text in texts.compactMap({ $0 }) {
        for match in detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let url = match.url, url.scheme == "https", let host = url.host()?.lowercased() else { continue }
            if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
        }
    }
    return nil
}

/// The call to join now: an event with a link that starts within 10 minutes or is under way; of several, the one whose start is nearest.
func joinableEvent(_ events: [TodayEvent], now: Date) -> TodayEvent? {
    events.filter { $0.link != nil && !$0.allDay && $0.start.timeIntervalSince(now) <= 600 && $0.end > now }
        .min { abs($0.start.timeIntervalSince(now)) < abs($1.start.timeIntervalSince(now)) }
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
