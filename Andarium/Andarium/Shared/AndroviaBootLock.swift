// SPDX-License-Identifier: GPL-2.0-or-later
import LocalAuthentication
import Security
import SwiftUI

/// An opt-in host policy. The protected key itself records the locked state.
/// Never write Android boot properties or change the identity of the data disk.
nonisolated enum AndroviaBootLock {
    enum Problem: String, LocalizedError {
        case access = "无法访问启动锁密钥。请解锁设备，并确认应用签名和钥匙串权限。"
        case authentication = "未完成身份验证，启动锁保持原状。"
        case passcode = "请先在系统设置中启用设备密码。"
        case denied = "启动锁已开启。请关闭 Root 并选用内置原版或受信任的 Google Play 版，或在「系统恢复」中解锁。"
        var errorDescription: String? { rawValue }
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
            context.localizedReason = "关闭 Androvia 启动锁"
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
            Toggle("启动锁", systemImage: "lock.shield", isOn: Binding(
                get: { locked == true }, set: { _ in confirm = true }))
                .disabled(locked == nil || pending)
                .accessibilityIdentifier("androvia-boot-lock")
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } footer: {
            Text("开启后仅允许原版和内置签名的 Google Play 镜像启动，禁止 Root 启动。关闭需通过系统身份验证。此锁仅在 Androvia 内生效，不会改变 Android 的认证状态。")
        }
        .task { await refresh() }
        .alert(locked == true ? "关闭启动锁？" : "开启启动锁？", isPresented: $confirm) {
            Button(locked == true ? "验证并关闭" : "开启") {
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
            Button("取消", role: .cancel) {}
        } message: {
            Text("此设置适用于本应用的所有实例。密钥只保存在这台设备的系统钥匙串中。切换不会清除虚拟机数据。")
        }
    }

    private func refresh() async {
        do {
            locked = try await Task.detached { try AndroviaBootLock.locked() }.value
            problem = nil
        } catch { problem = error.localizedDescription }
    }
}
