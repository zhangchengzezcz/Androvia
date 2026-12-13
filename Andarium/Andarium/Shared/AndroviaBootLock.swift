// SPDX-License-Identifier: GPL-2.0-or-later
import LocalAuthentication
import Security
import SwiftUI

/// An opt-in host policy. The protected key itself records the locked state.
/// Never write Android boot properties or change the identity of the data disk.
nonisolated enum AndroviaBootLock {
    enum Problem: String, LocalizedError {
        case access = "Cannot access the boot key. Unlock your device and check the signing and Keychain permissions."
        case authentication = "Authentication was cancelled. Boot lock is unchanged."
        case passcode = "Set a passcode in Settings first."
        case denied = "Boot lock is on. Disable root and select a trusted image, or unlock it in System Recovery."
        var errorDescription: String? { Bundle.main.localizedString(forKey: rawValue, value: nil, table: nil) }
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "Androvia.BootLock.v1",
         kSecAttrAccount as String: "host-policy"]
    }

    static func locked() throws -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        var match = query
        match[kSecUseAuthenticationContext as String] = context
        match[kSecReturnAttributes as String] = true
        switch SecItemCopyMatching(match as CFDictionary, nil) {
        case errSecSuccess, errSecInteractionNotAllowed: return true
        case errSecItemNotFound: return false
        default: throw Problem.access
        }
    }

    static func change(to enable: Bool) throws {
        if enable {
            guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw Problem.passcode }
            guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                            .userPresence, nil) else { throw Problem.access }
            var bytes = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, 32, &bytes) == errSecSuccess else { throw Problem.access }
            var item = query
            item[kSecAttrAccessControl as String] = acl
            item[kSecValueData as String] = Data(bytes)
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Problem.access }
        } else {
            let context = LAContext()
            context.localizedReason = String(localized: "Turn off Androvia boot lock")
            var match = query
            match[kSecUseAuthenticationContext as String] = context
            match[kSecReturnData as String] = true
            var result: CFTypeRef?
            guard SecItemCopyMatching(match as CFDictionary, &result) == errSecSuccess,
                  (result as? Data)?.count == 32 else { throw Problem.authentication }
            match.removeValue(forKey: kSecReturnData as String)
            guard SecItemDelete(match as CFDictionary) == errSecSuccess else { throw Problem.access }
        }
    }
}

struct AndroviaBootLockSection: View {
    @State private var locked: Bool?
    @State private var pending = false
    @State private var confirm = false
    @State private var problem: String?

    var body: some View {
        Section {
            Toggle(String(localized: "Boot lock"), systemImage: "lock.shield", isOn: Binding(
                get: { locked == true }, set: { _ in confirm = true }))
                .disabled(locked == nil || pending)
                .accessibilityIdentifier("androvia-boot-lock")
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } footer: {
            Text(String(localized: "Allow only trusted base and Google Play images and block root access. Turning this off requires authentication. This setting does not change Android certification."))
        }
        .task { await refresh() }
        .alert(locked == true ? String(localized: "Turn off boot lock?") : String(localized: "Turn on boot lock?"), isPresented: $confirm) {
            Button(locked == true ? String(localized: "Authenticate and turn off") : String(localized: "Turn on")) {
                let enable = locked == false
                pending = true
                Task {
                    defer { pending = false }
                    do {
                        try await Task.detached { try AndroviaBootLock.change(to: enable) }.value
                        await refresh()
                    } catch { problem = error.localizedDescription }
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This applies to all instances. The key stays in this device’s Keychain. Your data is preserved."))
        }
    }

    private func refresh() async {
        do {
            locked = try await Task.detached { try AndroviaBootLock.locked() }.value
            problem = nil
        } catch { problem = error.localizedDescription }
    }
}
