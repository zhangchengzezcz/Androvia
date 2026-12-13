// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import Security
import Synchronization
import UniformTypeIdentifiers

private enum RenewalVault {
    static let service = "app.orbito.renewal.binding"
    static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: key]
    }
    static func get(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
    static func save(_ key: String, _ data: Data) -> Bool {
        let attrs: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query(key) as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(query(key).merging(attrs) { _, new in new } as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
    static func forget() -> Bool {
        for key in ["pair", "account"] {
            let status = SecItemDelete(query(key) as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound { return false }
        }
        return true
    }
}

private nonisolated final class Challenge: Sendable, Identifiable {
    let id = UUID()
    let choose: Bool
    let tail: Int32
    let signal = DispatchSemaphore(value: 0)
    let response = Mutex<Int32>(-1)
    init(choose: Bool, tail: Int32) { self.choose = choose; self.tail = tail }
    func reply(_ n: Int32) { response.withLock { $0 = n }; signal.signal() }
}

@Observable private final class RenewalSession {
    static let shared = RenewalSession()
    var busy = false
    var challenge: Challenge?
    var status = ""
    var generation: UInt = 0

    func start(email: String, password: String, peer: String, pairing: Data) {
        guard !busy else { return }
        busy = true
        generation &+= 1
        let token = generation
        status = String(localized: "Preparing a private copy…")
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Self.run(email, password, peer, pairing, token)
            }.value
            busy = false
            challenge = nil
            status = switch result {
            case 0: String(localized: "Installation completed. Reopen Androvia to check the new profile.")
            case 1: String(localized: "Use an Androvia Link installation with a valid development profile and enough free space.")
            case 2: String(localized: "Cannot pair. Connect LocalDevVPN and check this device’s pairing file and tunnel address.")
            case 3: String(localized: "Apple verification failed or was cancelled. Check your account and connection.")
            case 4: String(localized: "The account does not belong to the original signing team.")
            case 5: String(localized: "Signing failed. Check certificate limits and Keychain access. No certificates were revoked.")
            case 6: String(localized: "The team, device, app identifier or memory entitlement did not match.")
            case 7: String(localized: "The new profile would not extend the expiry date. Try again later.")
            case 8: String(localized: "Installation was not confirmed. Check storage and Developer Mode.")
            default: String(localized: "The request timed out. Check the installed profile before retrying.")
            }
        }
    }

    nonisolated static func run(_ email: String, _ password: String, _ peer: String,
                                _ pairing: Data, _ token: UInt) -> Int32 {
        let files = FileManager.default
        let source = Bundle.main.bundleURL
        guard files.fileExists(atPath: source.appendingPathComponent("embedded.mobileprovision").path) else { return 1 }
        let dir = files.temporaryDirectory.appendingPathComponent("AndroviaRenewal", isDirectory: true)
        let app = dir.appendingPathComponent("Androvia.app")
        defer { try? files.removeItem(at: dir) }
        do {
            if files.fileExists(atPath: dir.path) { try files.removeItem(at: dir) }
            try files.createDirectory(at: dir, withIntermediateDirectories: false)
            try files.copyItem(at: source, to: app)
        } catch { return 1 }
        return pairing.withUnsafeBytes { bytes in
            androvia_renew(app.path, peer, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count,
                           email, password, { token, phase, tail in
                let prompt = (phase == 2 || phase == 3) ? Challenge(choose: phase == 3, tail: tail) : nil
                Task { @MainActor in
                    let state = RenewalSession.shared
                    guard state.busy, state.generation == token else { prompt?.reply(-1); return }
                    state.challenge = prompt
                    switch phase {
                    case 1: state.status = String(localized: "Verifying Apple Account…")
                    case 4: state.status = String(localized: "Signing with the original team…")
                    case 5: state.status = String(localized: "Installing… Androvia may close automatically.")
                    default: state.status = String(localized: "Two-factor authentication")
                    }
                }
                guard let prompt else { return 0 }
                guard prompt.signal.wait(timeout: .now() + 180) == .success else { return -1 }
                return prompt.response.withLock { $0 }
            }, token)
        }
    }
}

struct RenewalView: View {
    @State private var session = RenewalSession.shared
    @State private var email = ""
    @State private var password = ""
    @State private var peer = ""
    @State private var paired = false
    @State private var picking = false
    @State private var confirm = false
    @State private var code = ""

    private static let expiry: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let timestamp = data.withUnsafeBytes {
            androvia_profile_expiry($0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        return timestamp > 0 ? Date(timeIntervalSince1970: Double(timestamp)) : nil
    }()

    static var busy: Bool { RenewalSession.shared.busy }

    static func cleanUp() {
        guard !busy else { return }
        let files = FileManager.default
        try? files.removeItem(at: files.temporaryDirectory.appendingPathComponent("AndroviaRenewal"))
    }

    private var valid: Bool {
        Self.expiry != nil && paired && email.contains("@") && !password.isEmpty && !peer.isEmpty && !session.busy
    }

    var body: some View {
        Form {
            if let prompt = session.challenge {
                Section("Two-factor authentication") {
                    if !prompt.choose {
                        TextField("Verification code", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                        Button("Verify") { reply(Int32(code) ?? -1) }
                            .disabled(code.count != 6 || !code.allSatisfy { $0.isASCII && $0.isNumber })
                    }
                    Button("Send to trusted devices") { reply(-2) }
                    if prompt.tail >= 0 {
                        Button("Text ••\(String(format: "%02d", prompt.tail))") { reply(-3) }
                    }
                    Button("Cancel", role: .cancel) { reply(-1) }
                }
            }
            if !session.status.isEmpty {
                Section {
                    if session.busy { ProgressView() }
                    Text(session.status)
                }
            }
            Section {
                if let expiry = Self.expiry {
                    LabeledContent("Profile expires", value: expiry.formatted())
                } else {
                    Text("Use an Androvia Link installation with a valid development profile and enough free space.")
                }
                TextField("Apple Account", text: $email)
                    .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $password).textContentType(.password)
                Button("Remember account on this device") {
                    session.status = RenewalVault.save("account", Data(email.utf8))
                        ? String(localized: "Account saved. The password is not stored.") : String(localized: "Keychain unavailable.")
                }.disabled(!email.contains("@"))
            } footer: {
                Text("Use the Apple Account you used in Androvia Link. Only your account name and pairing record are saved here. Signing keys and Anisette state also use Keychain.")
            }.disabled(session.busy)
            Section {
                Button(paired ? String(localized: "Replace pairing file") : String(localized: "Import pairing file")) { picking = true }
                TextField("Tunnel peer IPv4 address", text: $peer).keyboardType(.decimalPad)
                Button("Detect tunnel address") { detect() }
            } header: { Text("LocalDevVPN") } footer: {
                Text("Import this device’s pairing file from your trusted computer. Connect LocalDevVPN before renewing. If another VPN is active, switch to LocalDevVPN first.")
            }.disabled(session.busy)
            Section {
                Button("Renew Androvia") { confirm = true }.disabled(!valid)
                Button("Forget account and pairing file", role: .destructive) {
                    if RenewalVault.forget() { email = ""; password = ""; paired = false; session.status = "" }
                    else { session.status = String(localized: "Keychain unavailable.") }
                }.disabled(session.busy)
            } footer: {
                Text("Apple handles sign-in. The third-party service ani.iloader.app supplies Anisette data. You may need a new certificate. Keep the app open and back up your VM first.")
            }
        }
        .navigationTitle("App renewal")
        .navigationBarBackButtonHidden(session.busy)
        .interactiveDismissDisabled(session.busy)
        .onAppear {
            Self.cleanUp()
            email = RenewalVault.get("account").flatMap { String(data: $0, encoding: .utf8) } ?? ""
            paired = RenewalVault.get("pair") != nil
            peer = TunnelInterface.peer ?? ""
        }
        .onDisappear { password = ""; code = "" }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            do {
                let file = try result.get()
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                guard let data = try handle.read(upToCount: 65537), data.count <= 65536,
                      let record = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      ["HostPrivateKey", "HostCertificate", "DeviceCertificate", "RootPrivateKey", "RootCertificate"].allSatisfy({ record[$0] is Data }),
                      record["HostID"] is String, record["SystemBUID"] is String else { throw CocoaError(.fileReadCorruptFile) }
                guard RenewalVault.save("pair", data) else { session.status = String(localized: "Keychain unavailable."); return }
                paired = true
                session.status = String(localized: "Pairing file saved. The connection will be verified before sign-in.")
            } catch { session.status = String(localized: "Cannot read this pairing file.") }
        }
        .alert("Renew using this account?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Renew Androvia") {
                guard !TunnelInterface.active.isEmpty, let data = RenewalVault.get("pair") else { detect(); return }
                session.start(email: email, password: password, peer: peer, pairing: data)
                password = ""
            }
        } message: {
            Text("This replaces the installed app after checking its team and device. The app may close during installation.")
        }
    }
    private func reply(_ value: Int32) {
        code = ""
        session.challenge?.reply(value)
        session.challenge = nil
    }
    private func detect() {
        peer = TunnelInterface.peer ?? ""
        session.status = peer.isEmpty ? String(localized: "Connect LocalDevVPN or enter its tunnel peer address.") : ""
    }
}
