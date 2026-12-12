// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Testing
@testable import AndariumCore

struct GSFRegistrationTests {
    @Test func preservesAllBits() throws {
        let result = try GSFRegistration(result: GuestShellOutput(
            text: "Row: 0 orbito_gsf=9223372036854775810\r\n", exitCode: 0))
        #expect(result.decimal == "9223372036854775810")
        #expect(result.hex == "8000000000000002")
        #expect(GSFRegistration.page.absoluteString == "https://www.google.com/android/uncertified/")
        #expect(GSFRegistration.page.query == nil)
    }

    @Test(arguments: ["0", "18446744073709551615", "18446744073709551616", "-1", "0xF123",
                      "pending", "unavailable", "denied", "invalid", "123\nRow: 1 orbito_gsf=321", ""])
    func neverCopiesAnInvalidAnswer(_ value: String) {
        #expect(throws: GSFRegistration.Problem.self) {
            try GSFRegistration(result: GuestShellOutput(text: "Row: 0 orbito_gsf=" + value, exitCode: 0))
        }
    }

    @Test func rejectsOtherSources() {
        for output in [GuestShellOutput(text: "1234567890", exitCode: 0),
                       GuestShellOutput(text: "Row: 0 orbito_gsf=123", exitCode: 1),
                       GuestShellOutput(text: "android_id=123", exitCode: 0)] {
            #expect(throws: GSFRegistration.Problem.unavailable) { try GSFRegistration(result: output) }
        }
    }
}
