import AppKit
import EventKit

/// Today's events from the user's calendars (EventKit). Reads only after access was granted;
/// access is asked for when the calendar icon is clicked.
@MainActor final class CalendarMonitor {
    private let store = EKEventStore()
    private let onChange: (CalendarSummary?) -> Void   // nil = no access yet
    private var timer: Timer?
    private var lastLog = ""

    init(onChange: @escaping (CalendarSummary?) -> Void) { self.onChange = onChange }

    static var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        read()
    }

    func requestAccess() {
        NSApp.activate()
        store.requestFullAccessToEvents { [weak self] _, _ in
            Task { @MainActor in self?.read() }
        }
    }

    func read() {
        guard Self.authorized else { return onChange(nil) }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .map { TodayEvent(title: $0.title ?? String(localized: "Event"), start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay,
                               link: meetingLink([$0.url?.absoluteString, $0.location, $0.notes])) }
        let counts = "\(events.count) today, \(events.filter { $0.end > now }.count) left, \(store.calendars(for: .event).count) calendars"
        if counts != lastLog { log.info("calendar: \(counts, privacy: .public)"); lastLog = counts }
        onChange(calendarSummary(events, now: now))
    }
}
