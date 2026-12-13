// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// Android's slider is perceptual. The raw display setting is non-linear.
public struct GuestBrightness: Equatable, Sendable {
    public let level: Double
    public let automatic: Bool

    public init?(_ sample: String) {
        let fields = sample.split(whereSeparator: { $0.isWhitespace })
        guard fields.count == 2, let percent = Double(fields[0]), (0...100).contains(percent),
              fields[1] == "0" || fields[1] == "1" else { return nil }
        level = percent / 100
        automatic = fields[1] == "1"
    }
}

/// Own a temporary brightness change only until the user or iOS takes over.
public struct BrightnessSession: Sendable {
    private var previous: Double?
    private var applied: Double?
    private var last: GuestBrightness?
    private let tolerance = 0.005

    public init() {}

    public mutating func update(_ sample: GuestBrightness, screen: Double) -> Double? {
        if let applied, abs(screen - applied) > tolerance {
            previous = nil
            self.applied = nil
        }
        guard last != sample else { return nil }
        last = sample
        if sample.automatic { return restore(screen: screen) }
        let target = max(0.03, sample.level)
        guard abs(target - screen) > tolerance else { return nil }
        if previous == nil { previous = screen }
        applied = target
        return target
    }

    public mutating func restore(screen: Double) -> Double? {
        defer { self = BrightnessSession() }
        guard let applied, abs(screen - applied) <= tolerance else { return nil }
        return previous
    }
}
