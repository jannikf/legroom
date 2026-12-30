import SwiftUI
import LegroomCore
import Testing
@testable import Legroom

@Test func freeSpaceBoundaries() {
    #expect(PassengerStatus(available: 100, total: 100) == .high)
    #expect(PassengerStatus(available: 20, total: 100) == .high)
    #expect(PassengerStatus(available: 20, total: 101) == .medium)
    #expect(PassengerStatus(available: 10, total: 100) == .medium)
    #expect(PassengerStatus(available: 10, total: 101) == .low)
    #expect(PassengerStatus(available: 0, total: 100) == .low)
    #expect(PassengerStatus(available: 0, total: 0) == .unknown)
    #expect(PassengerStatus(available: -1, total: 100) == .unknown)
    #expect(PassengerStatus(available: 101, total: 100) == .unknown)
}

@MainActor
@Test func passengerAlwaysOccupiesTheSameMenuWidth() {
    for status in PassengerStatus.allCases {
        #expect(status.icon.isTemplate)
        #expect(status.icon.size == NSSize(width: 27, height: 18))
    }
}

@Test func menuIncludesPurgeableStorageAndRespectsTheWarningLimit() {
    let gb: Int64 = 1_000_000_000
    let usage = VolumeUsage(total: 100 * gb, free: 5 * gb, dataUsed: 80 * gb, purgeable: 15 * gb)
    #expect(PassengerStatus(usage: usage, warnBelowGB: 20) == .high)
    #expect(PassengerStatus(usage: usage, warnBelowGB: 50) == .low)
    #expect(PassengerStatus(usage: nil, warnBelowGB: 20) == .unknown)
}

@MainActor
@Test func theAmountKeepsItsDistanceFromTheIcon() throws {
    for status in PassengerStatus.allCases {
        #expect(status.icon(beside: nil).size == status.icon.size)
        let image = status.icon(beside: "123,4 GB")
        #expect(image.isTemplate && image.size.height == 18 && image.size.width < 95)
        let data = try #require(image.tiffRepresentation)
        let pixels = try #require(NSBitmapImageRep(data: data))
        let scale = CGFloat(pixels.pixelsWide) / image.size.width
        // Nothing is drawn between the icon and the amount.
        for x in Int(27 * scale)..<Int(33 * scale) {
            for y in 0..<pixels.pixelsHigh { #expect(pixels.colorAt(x: x, y: y)?.alphaComponent ?? 0 == 0) }
        }
    }
}
