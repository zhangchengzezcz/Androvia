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
        case pending = "未读到 GSF ID。Google 服务可能仍在初始化，也可能限制读取。商店能正常使用时无需注册。"
        case denied = "Google 服务拒绝了读取请求。请检查 Play 服务是否已启用。"
        case unavailable = "无法访问 Google 服务。请等 Android 完成启动，确认已安装并启用 Play 服务后重试。"
        case invalid = "返回值不是有效的 GSF ID，未复制任何内容。"
        case missing = "当前用户没有安装 Play 服务。请先切换到带 Google Play 的镜像。"
        case install = "无法安装读取组件。请检查 Android 的可用空间并重试。"
        case connection = "与虚拟机的连接不可用。请等 Android 启动完成后重试。"
        public var errorDescription: String? { rawValue }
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
