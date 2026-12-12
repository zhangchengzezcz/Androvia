// SPDX-License-Identifier: GPL-2.0-or-later
import AndariumCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct GSFRegistrationPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var result: GSFRegistration?
    @State private var problem: String?
    @State private var reading = false
    @State private var helperReady = false
    @State private var copied = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        List {
            Section {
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
                    }.disabled(model.fileBrowser?.running == true)
                }
                if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
            } header: {
                Text("Google 服务框架")
            } footer: {
                Text("首次读取会在当前虚拟机中安装 Orbito GSF Reader。它无需 Root 和网络权限。复制的 ID 仅保留在本机剪贴板，5 分钟后过期。")
            }
            Section {
                if let result {
                    Button("复制并打开注册页", systemImage: "safari") {
                        copy(result)
                        visit()
                    }
                } else {
                    Button("打开 Google 注册页", systemImage: "safari") { visit() }
                }
            } header: {
                Text("未认证设备注册")
            } footer: {
                Text("在 www.google.com 登录，粘贴 GSF ID 并自行提交。Androvia 不会自动发送 ID。注册不会改变设备的 Play Integrity 状态。")
            }
        }
        .navigationTitle("Google 设备注册")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { reset() }
        .onChange(of: model.bootRun) { reset() }
    }

    private func reset() {
        task?.cancel()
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
