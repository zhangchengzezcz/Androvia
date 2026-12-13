// SPDX-License-Identifier: GPL-2.0-or-later
import AndariumCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct GSFRegistrationPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var report: Set<String>?
    @State private var checking = false
    @State private var notice: String?
    @State private var result: GSFRegistration?
    @State private var problem: String?
    @State private var reading = false
    @State private var helperReady = false
    @State private var copied = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        List {
            Section {
                Button("检查当前虚拟机", systemImage: "stethoscope") { inspect() }
                    .disabled(checking || reading)
                if checking { ProgressView("正在检查…") }
                if let report {
                    status("Play 商店", "package:com.android.vending", report)
                    status("Play 服务", "package:com.google.android.gms", report)
                    status("NFC", "feature:android.hardware.nfc", report)
                    status("主机卡模拟", "feature:android.hardware.nfc.hce", report)
                    status("GPS", "feature:android.hardware.location.gps", report)
                    status("低功耗蓝牙", "feature:android.hardware.bluetooth_le", report)
                }
                if let notice { Text(notice).font(.callout).foregroundStyle(.secondary) }
            } header: { Text("下载与兼容性") } footer: {
                Text("仅在本机检查已启用的组件与硬件声明。商店提示不兼容时，请在 Play 商店的「设置 → 关于」查看 Play 保护机制认证。")
            }
            Section {
                storeButton("Google 钱包", "wallet.bifold", "com.google.android.apps.walletnfcrel")
                storeButton("查找中心", "location.circle", "com.google.android.apps.adm")
                Link(destination: URL(string: "https://www.google.com/android/find/")!) {
                    Label("在浏览器打开查找中心", systemImage: "safari")
                }
            } header: { Text("Google 应用") } footer: {
                Text("钱包碰一碰支付需要 NFC、HCE 和符合要求的设备安全状态。查找中心的离线查找依赖蓝牙，网页版可查找账号下的受支持设备。这些功能要求无法单独解释商店的下载限制。注册 GSF ID 不能替代设备认证。")
            }
            DisclosureGroup("未认证设备注册 · GSF ID") {
                registration
            }
        }
        .navigationTitle("Google Play 与设备注册")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { reset() }
        .onChange(of: model.bootRun) { reset() }
    }

    private func status(_ label: String, _ key: String, _ report: Set<String>) -> some View {
        LabeledContent(label) {
            Text(report.contains(key) ? "已检测到" : "未检测到").foregroundStyle(.secondary)
        }
    }

    private func storeButton(_ title: String, _ icon: String, _ package: String) -> some View {
        Button { inspect(package) } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(report?.contains("package:" + package) == true ? "已安装" : "查看商店").font(.subheadline)
            }
        }.disabled(reading || checking)
    }

    private func inspect(_ package: String? = nil) {
        guard !checking, !reading else { return }
        guard let shell = model.driver?.guestShell else { notice = "请先启动 Android。"; return }
        let boot = model.bootRun
        notice = nil
        checking = true
        if package == nil { report = nil }
        task = Task { @MainActor in
            defer { if !Task.isCancelled { checking = false } }
            do {
                let command = package.map {
                    "am start -a android.intent.action.VIEW -d market://details?id=" + $0 + " -p com.android.vending"
                } ?? "pm list features && pm list packages -e --user 0 com.google.android && pm list packages -e --user 0 com.android.vending"
                let output = try await shell.run(command, limit: .seconds(15))
                guard !Task.isCancelled, model.bootRun == boot else { return }
                guard output.exitCode == 0, !output.text.contains("Error:") else { throw GSFRegistration.Problem.connection }
                if package == nil {
                    let keys = Set(output.text.split(whereSeparator: { $0.isNewline }).map(String.init))
                    guard keys.contains(where: { $0.hasPrefix("feature:") }) else { throw GSFRegistration.Problem.connection }
                    report = keys
                } else { notice = "已请求打开商店，请返回 Android 查看下载状态。" }
            } catch {
                if !Task.isCancelled { notice = "操作未完成，请确认 Android 已启动且 Play 商店可用。" }
            }
        }
    }

    @ViewBuilder private var registration: some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                if let result {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("GSF ID（十进制）").font(.subheadline).foregroundStyle(.secondary)
                        Text(verbatim: result.decimal).monospacedDigit().font(.title3.bold())
                            .minimumScaleFactor(0.7).lineLimit(1)
                        Text("十六进制  \(result.hex)").font(.footnote.monospaced()).foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                    Button(copied ? "已复制十进制 ID" : "复制 GSF ID",
                           systemImage: copied ? "checkmark" : "doc.on.doc") { copy(result) }
                }
                if reading {
                    HStack { ProgressView(); Text("正在读取 GSF ID…") }
                } else {
                    Button(result == nil ? "读取 GSF ID" : "重新读取", systemImage: "arrow.clockwise") {
                        read()
                    }.disabled(checking || model.fileBrowser?.running == true)
                }
                if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
            }
            Group {
                Text("首次读取会在当前虚拟机中安装 Orbito GSF Reader。它无需 Root 和网络权限。复制的 ID 仅保留在本机剪贴板，5 分钟后过期。")
            }
            Group {
                if let result {
                    Button("复制并打开注册页", systemImage: "safari") {
                        copy(result)
                        visit()
                    }
                } else {
                    Button("打开 Google 注册页", systemImage: "safari") { visit() }
                }
            }
            Group {
                Text("在 www.google.com 登录，粘贴 GSF ID 并自行提交。Androvia 不会自动发送 ID。注册不会改变设备的 Play Integrity 状态。")
            }
        }
        .buttonStyle(.borderless)
    }

    private func reset() {
        task?.cancel()
        report = nil
        notice = nil
        checking = false
        task = nil
        reading = false
        copied = false
        helperReady = false
        problem = nil
        result = nil
    }

    private func copy(_ id: GSFRegistration) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: id.decimal]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        copied = true
    }

    private func visit() {
        openURL(GSFRegistration.page) { opened in
            if !opened { problem = "无法打开浏览器，请访问 https://www.google.com/android/uncertified/" }
        }
    }

    private func read() {
        guard !reading else { return }
        problem = nil
        result = nil
        copied = false
        guard let driver = model.driver, let shell = driver.guestShell else {
            problem = "仅在 Android 虚拟机运行时可读取。"
            return
        }
        let boot = model.bootRun
        reading = true
        task = Task { @MainActor in
            defer { if !Task.isCancelled { reading = false } }
            do {
                let app = try await shell.run(GSFRegistration.services, limit: .seconds(10))
                try Task.checkCancellation()
                guard app.text.hasPrefix("package:") else {
                    throw app.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? GSFRegistration.Problem.missing : GSFRegistration.Problem.connection
                }
                guard model.bootRun == boot else { return }
                if !helperReady {
                    guard let url = Bundle.main.url(forResource: "OrbitoReader", withExtension: "apk") else {
                        throw GSFRegistration.Problem.install
                    }
                    do {
                        _ = try await driver.installApk(at: url, bypassLowTargetSdkBlock: false, update: { _ in })
                    } catch { throw GSFRegistration.Problem.install }
                    try Task.checkCancellation()
                    guard model.bootRun == boot else { return }
                    helperReady = true
                }
                let output = try await shell.run(GSFRegistration.query, limit: .seconds(20))
                guard !Task.isCancelled, model.bootRun == boot else { return }
                result = try GSFRegistration(result: output)
            } catch {
                guard !Task.isCancelled, model.bootRun == boot else { return }
                problem = ((error as? GSFRegistration.Problem) ?? .connection).localizedDescription
            }
        }
    }
}
