import SwiftUI

/// A TimelineView schedule that ticks every `every` seconds (on the minute for 60), or not at all while `paused`
/// (2.67: behind the full-screen player the guide clocks stop, so nothing redraws there; they catch up when it
/// closes, because the view is redrawn with a new schedule).
struct QuietSchedule: TimelineSchedule {
    var every: TimeInterval = 60
    var paused = false

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        if paused {
            var done = false
            return AnyIterator {
                if done { return nil }
                done = true
                return startDate
            }
        }
        let step = max(every, 1)
        let aligned = Date(timeIntervalSinceReferenceDate: (startDate.timeIntervalSinceReferenceDate / step).rounded(.down) * step)
        var next = aligned
        return AnyIterator {
            defer { next = next.addingTimeInterval(step) }
            return next
        }
    }
}
