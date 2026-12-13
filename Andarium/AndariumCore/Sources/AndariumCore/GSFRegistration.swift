// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The GServices check-in identifier. Never substitute Settings.Secure.ANDROID_ID (SSAID).
public struct GSFRegistration: Sendable, Equatable {
    public static let page = URL(string: "https://www.google.com/android/uncertified/")!
    public static let query = "content query --user 0 --uri content://app.orbito.gsfreader/id"
    public static let services = "pm path --user 0 com.google.android.gms"
    public let decimal: String
    public let hex: String

    public enum Problem: String, Error, LocalizedError {
        case pending = "GSF ID unavailable. Google services may still be starting or may restrict access. No registration is needed if the Play Store works."
        case denied = "Google services denied access. Check that Play services are enabled."
        case unavailable = "Wait for Android to start and check that Play services are installed and enabled."
        case invalid = "Invalid GSF ID. Nothing was copied."
        case missing = "Play services are missing for this user. Switch to a Google Play image."
        case install = "Couldn’t install the reader. Check free space in Android and try again."
        case connection = "The VM is disconnected. Wait for Android to start and try again."
        public var errorDescription: String? { Bundle.module.localizedString(forKey: rawValue, value: nil, table: nil) }
    }

    public init(result: GuestShellOutput) throws {
        let prefix = "Row: 0 orbito_gsf="
        let line = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.exitCode == 0, line.hasPrefix(prefix) else { throw Problem.unavailable }
        let value = String(line.dropFirst(prefix.count))
        switch value {
        case "pending": throw Problem.pending
        case "denied": throw Problem.denied
        case "unavailable": throw Problem.unavailable
        default: break
        }
        guard (1...20).contains(value.utf8.count), let number = UInt64(value),
              number > 0, number != UInt64.max, String(number) == value else { throw Problem.invalid }
        decimal = value
        hex = String(number, radix: 16)
    }
}
