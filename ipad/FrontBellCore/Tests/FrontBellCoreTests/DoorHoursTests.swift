import Foundation
import Testing
@testable import FrontBellCore

@Test func doorHoursUseConfiguredZoneAndExcludeClosingTime() {
    let settings = DoorSettings(buildingName: "Test", timeZone: "Pacific/Auckland", hours: [.init(day: .mon, from: "08:00", to: "24:00")], companies: [])
    let open = ISO8601DateFormatter().date(from: "2026-01-04T19:00:00Z")! // Monday morning in Auckland
    let close = ISO8601DateFormatter().date(from: "2026-01-05T11:00:00Z")!
    #expect(DoorHours(settings: settings, at: open).mayRing)
    #expect(!DoorHours(settings: settings, at: close).mayRing)
    #expect(DoorHours(settings: settings, at: close).nextOpen == open + 7 * 24 * 60 * 60)
}

@Test func doorHoursHandleDSTAndClosedDates() {
    let settings = DoorSettings(buildingName: "Test", timeZone: "America/New_York", hours: [.init(day: .sun, from: "01:30", to: "03:30")], companies: [])
    let beforeSpringClose = ISO8601DateFormatter().date(from: "2026-03-08T06:45:00Z")!
    #expect(DoorHours(settings: settings, at: beforeSpringClose).mayRing)
    let closed = DoorSettings(buildingName: "Test", timeZone: "Pacific/Auckland", hours: [.init(day: .mon, from: "08:00", to: "17:00")], closedDates: ["2026-01-05"], companies: [])
    let monday = ISO8601DateFormatter().date(from: "2026-01-04T20:00:00Z")!
    #expect(!DoorHours(settings: closed, at: monday).mayRing)
}
