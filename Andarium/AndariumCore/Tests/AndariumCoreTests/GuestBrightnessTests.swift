// SPDX-License-Identifier: GPL-2.0-or-later
import Testing
@testable import AndariumCore

struct GuestBrightnessTests {
    @Test func samples() {
        #expect(GuestBrightness("82.837105 0\r\n")?.automatic == false)
        #expect(GuestBrightness("65.0 1")?.level == 0.65)
        for bad in ["", "NaN 1", "-1 0", "101 1", "75 null", "80 1 0", "error"] {
            #expect(GuestBrightness(bad) == nil)
        }
    }
    @Test func manualThenAutomatic() throws {
        var state = BrightnessSession()
        #expect(state.update(try #require(GuestBrightness("20 0")), screen: 0.7) == 0.2)
        #expect(state.update(try #require(GuestBrightness("65 0")), screen: 0.2) == 0.65)
        #expect(state.update(try #require(GuestBrightness("65 1")), screen: 0.65) == 0.7)
        #expect(state.update(try #require(GuestBrightness("40 1")), screen: 0.8) == nil)
        #expect(state.restore(screen: 0.8) == nil)
    }
    @Test func respectsControlCenter() throws {
        var state = BrightnessSession()
        let low = try #require(GuestBrightness("0 0"))
        #expect(state.update(low, screen: 0.4) == 0.03)
        #expect(state.update(low, screen: 0.75) == nil)
        #expect(state.restore(screen: 0.75) == nil)
        #expect(state.update(low, screen: 0.75) == 0.03)
        #expect(state.restore(screen: 0.03) == 0.75)
    }
}
