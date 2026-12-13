// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import UniformTypeIdentifiers

@main
struct AndroviaLink: App {
    init() { signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        Window("Androvia Link", id: "main") {
            LinkView()
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
    }
}

struct SMSChoice: Identifiable, Decodable {
    let id: UInt32
    let tail: String
}

struct Message: Decodable {
    let numbers: [SMSChoice]?
    let sms, choose, retry: Bool?
    let devices: [String]?
    let status, error, done: String?
    let verify: Bool?
    let teams: [String]?
}

@Observable @MainActor
final class Model {
    var checking = false
    var updateVersion = ""
    var updateNotes = ""
    var offerUpdate = false

    func update(install: Bool = false, automatic: Bool = false) async {
        guard !busy, !checking else { return }
        checking = true
        if install { busy = true; status = "正在下载并校验 Androvia Link…" }
        defer {
            checking = false
            if install { busy = false }
        }
        let process = Process()
        let output = Pipe()
        process.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("androvia-engine")
        process.arguments = install ? ["--update", updateVersion] : ["--update"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            for try await line in output.fileHandleForReading.bytes.lines {
                let reply = try JSONDecoder().decode([String:String].self, from: Data(line.utf8))
                if !install && busy { return }
                if let version = reply["version"], !install {
                    updateVersion = version
                    updateNotes = reply["notes"] ?? ""
                    offerUpdate = true
                } else if let path = reply["installer"], install {
                    let file = URL(fileURLWithPath: path)
                    guard file.lastPathComponent == "Androvia-Link-\(updateVersion)-macOS-arm64.dmg",
                          NSWorkspace.shared.open(file) else { throw CocoaError(.fileReadUnknown) }
                    status = "校验通过。退出 Link 后，将新版本拖入「应用程序」替换旧版。"
                    failed = false
                } else if !automatic {
                    failed = reply["error"] != nil
                    status = reply["error"] ?? reply["done"] ?? "更新失败。"
                }
                return
            }
            throw CocoaError(.fileReadUnknown)
        } catch {
            if !automatic && (install || !busy) { failed = true; status = "无法完成更新，请稍后重试。" }
        }
    }

    var devices = [String]()
    var selected = ""
    var ipa: URL? = {
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Androvia.ipa")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }()
    var email = ""
    var password = ""
    var consent = false
    var busy = false
    var status = "正在检测设备…"
    var failed = false
    var verifying = false
    var teams = [String]()
    var code = ""
    var methods = [SMSChoice]()
    var sms = false
    var choosing = false
    var pipe: Pipe?
    var ready: Bool {
        !busy && consent && !selected.isEmpty && ipa != nil &&
            !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]
        if panel.runModal() == .OK { ipa = panel.url }
    }
    func write(_ text: String) throws {
        var data = try JSONEncoder().encode(text)
        data.append(10)
        try pipe?.fileHandleForWriting.write(contentsOf: data)
    }
    func answer(_ text: String) {
        do { try write(text) } catch { status = "验证会话已结束。" }
        code = ""
        verifying = false
        teams = []
    }
    func run(sign: Bool = false, check: URL? = nil, jit: Bool = false) async {
        guard !busy, !sign || ready else { return }
        busy = true
        failed = false
        status = sign || check != nil ? "正在校验安装包…" : "正在检测设备…"
        if jit { status = "请在 Androvia 首页确认使用 StikDebug。" }
        if !sign && check == nil && !jit { selected = ""; devices = [] }
        let p = Process()
        let output = Pipe()
        let input = Pipe()
        pipe = input
        p.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("androvia-engine")
        p.arguments = check.map { ["--check", $0.path] } ?? [jit ? "--jit" : sign ? "--sign" : "--devices"]
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        defer {
            try? input.fileHandleForWriting.close()
            pipe = nil
            verifying = false
            code = ""
            teams = []
            busy = false
            if sign { consent = false; password = "" }
        }
        do {
            try p.run()
            if jit { try write(selected) }
            if sign, let ipa {
                try write(selected)
                try write(ipa.path)
                try write(email)
                try write(password)
                password = ""
            }
            var finished = false
            for try await line in output.fileHandleForReading.bytes.lines {
                let message = try JSONDecoder().decode(Message.self, from: Data(line.utf8))
                if let list = message.devices {
                    devices = list
                    selected = list.count == 1 ? list[0] : ""
                    status = list.isEmpty ? "请用 USB 连接设备，解锁并信任电脑后刷新。" :
                        (list.count == 1 ? "设备已连接。续签请沿用原账户和团队。" : "请选择目标设备。")
                    finished = true
                }
                if let s = message.status { status = s }
                if let s = message.error { failed = true; status = s; finished = true }
                if let s = message.done { status = s; finished = true }
                if let list = message.teams { teams = list }
                if message.verify == true {
                    methods = message.numbers ?? []
                    sms = message.sms == true
                    choosing = message.choose == true
                    status = message.retry == true ? "上次验证未通过，请重试或切换方式。" : "请在三分钟内完成验证。"
                    verifying = true
                }
            }
            if !finished { failed = true; status = "服务意外结束，请重新连接设备。" }
        } catch {
            failed = true
            status = "无法连接签名服务，请检查应用是否完整。"
        }
    }
}

private struct LinkModePicker: View {
    @Binding var jit: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var indicator

    var body: some View {
        if #available(macOS 27, *) {
            LinkTabs(jit: $jit).controlSize(.large).frame(width: 256, height: 38)
        } else {
            GlassEffectContainer(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach([false, true], id: \.self) { item in
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) { jit = item }
                        } label: {
                            Text(item ? "开启 JIT" : "安装与续签")
                                .font(.body.weight(item == jit ? .semibold : .regular))
                                .foregroundStyle(item == jit ? .primary : .secondary)
                                .frame(width: 122, height: 32)
                                .contentShape(Capsule())
                                .background {
                                    if item == jit {
                                        Capsule().fill(.clear)
                                            .glassEffect(.regular.interactive(), in: .capsule)
                                            .glassEffectID("selection", in: indicator)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item == jit ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(.quaternary.opacity(0.6), in: .capsule)
            }
        }
    }
}

@available(macOS 27, *)
private struct LinkTabs: NSViewRepresentable {
    @Binding var jit: Bool
    @Environment(\.isEnabled) private var enabled

    @MainActor final class Handler: NSObject {
        var value: Binding<Bool>
        init(_ value: Binding<Bool>) { self.value = value }
        @objc func selectTab(_ sender: NSSegmentedControl) {
            guard sender.isEnabled, sender.selectedSegment >= 0 else { return }
            value.wrappedValue = sender.selectedSegment == 1
        }
    }

    func makeCoordinator() -> Handler { Handler($jit) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let tabs = NSSegmentedControl(labels: ["安装与续签", "开启 JIT"], trackingMode: .selectOne,
                                      target: context.coordinator, action: #selector(Handler.selectTab(_:)))
        tabs.role = .tabs
        tabs.borderShape = .capsule
        tabs.controlSize = .large
        tabs.segmentStyle = .automatic
        tabs.segmentDistribution = .fillEqually
        tabs.setAccessibilityLabel("操作")
        return tabs
    }

    func updateNSView(_ tabs: NSSegmentedControl, context: Context) {
        context.coordinator.value = $jit
        let index = jit ? 1 : 0
        if tabs.selectedSegment != index { tabs.selectedSegment = index }
        if tabs.isEnabled != enabled { tabs.isEnabled = enabled }
    }
}

struct LinkView: View {
    @State private var model = Model()
    @State private var about = false
    @State private var jitMode = false
    @Environment(\.colorScheme) private var scheme
    private var brand: NSImage {
        guard let url = Bundle.main.url(forResource: scheme == .dark ? "Dark" : "Light", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return NSApp.applicationIconImage }
        return image
    }
    private let release = URL(string: "https://github.com/zhangchengzezcz/Androvia/releases/tag/v1.7.0")!

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: brand).resizable().frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Androvia Link").font(.system(size: 27, weight: .semibold, design: .rounded))
                    Text("iPhone 与 iPad  ·  Androvia 1.7.0 (30)").foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await model.update() } } label: {
                    Image(systemName: "arrow.down.circle")
                }.buttonStyle(.glass).controlSize(.large).help("检查 Link 更新")
                    .accessibilityLabel("检查 Link 更新").disabled(model.checking || model.busy)
                Button { about = true } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.glass).controlSize(.large).help("许可与致谢").accessibilityLabel("许可与致谢")
            }
            if model.verifying || !model.teams.isEmpty {
                ScrollView { challenge }
            } else {
                HStack(spacing: 12) {
                    Label("设备", systemImage: "iphone")
                    Picker("设备", selection: $model.selected) {
                        Text("选择 USB 设备").tag("")
                        ForEach(model.devices, id: \.self) { id in
                            Text("USB  ·  \(id.suffix(6))").tag(id)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                    Button("刷新", systemImage: "arrow.clockwise") { Task { await model.run() } }
                        .buttonStyle(.glass)
                }.controlSize(.large).disabled(model.busy)
                LinkModePicker(jit: $jitMode)
                    .disabled(model.busy)
                .onChange(of: jitMode) {
                    model.password = ""
                    model.consent = false
                    model.failed = false
                    model.status = model.selected.isEmpty ? "请连接设备，解锁并信任电脑后刷新。" :
                        (jitMode ? "请在手机首页确认本次请求。" : "续签请使用原账户和团队。")
                }
                ScrollView {
                    if jitMode {
                        VStack(alignment: .leading, spacing: 18) {
                            Label("通过 USB 开启 JIT", systemImage: "bolt.fill").font(.title2.weight(.semibold))
                            Text("无需输入 Apple 账户，也无需连接同一 Wi-Fi。").foregroundStyle(.secondary)
                            Divider()
                            Label("打开开发者模式，完成 StikDebug 配对和本地隧道配置。", systemImage: "1.circle")
                            Label("打开 Androvia，停留在虚拟机首页。", systemImage: "2.circle")
                            Label("点下方「开启 JIT」，在手机上确认请求。", systemImage: "3.circle")
                            Text("仅本次运行有效。退出应用后需要重新开启。").foregroundStyle(.secondary)
                        }.card()
                    } else {
                        signing
                    }
                }.scrollBounceBehavior(.basedOnSize).disabled(model.busy)
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                else if model.failed { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                else { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                Text(model.status).foregroundStyle(model.failed ? Color.red : .secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            if !model.verifying && model.teams.isEmpty {
            GlassEffectContainer(spacing: 16) {
                HStack {
                    if jitMode {
                        Spacer()
                        Button("开启 JIT", systemImage: "bolt.fill") { Task { await model.run(jit: true) } }
                            .buttonStyle(.glassProminent).controlSize(.extraLarge)
                            .disabled(model.selected.isEmpty || model.busy)
                    } else {
                    Link("下载原始 IPA", destination: release)
                    Spacer()
                    Button { Task { await model.run(sign: true) } } label: {
                        Label("签名并安装 / 续签", systemImage: "arrow.down.to.line").padding(.horizontal, 12)
                    }.buttonStyle(.glassProminent).controlSize(.extraLarge).disabled(!model.ready)
                    }
                }
            }
        }
        }
        .padding(25).frame(minWidth: 500, idealWidth: 536, minHeight: 520, idealHeight: 650)
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        .task { await model.run(); await model.update(automatic: true) }
        .alert("Androvia Link \(model.updateVersion) 可用", isPresented: $model.offerUpdate) {
            Button("下载并打开磁盘映像") { Task { await model.update(install: true) } }
            Button("稍后", role: .cancel) {}
        } message: { Text(verbatim: model.updateNotes) }
        .interactiveDismissDisabled(model.busy)
        .sheet(isPresented: $about) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Androvia Link · GPL 2.0+").font(.title2.bold())
                Text("感谢 Kernarium / Andarium、isideload、iLoader、idevice、apple-codesign-quick、StikDebug、AltStore 和 SideStore。")
                ForEach(["README.md", "LICENSE", "NOTICES.txt"], id: \.self) { file in
                    Button(file) {
                        if let url = Bundle.main.url(forResource: file, withExtension: nil) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                }
                Button("完成") { about = false }.buttonStyle(.glassProminent)
            }.padding(28).frame(width: 420)
        }
    }
    var signing: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "shippingbox").foregroundStyle(.secondary)
                Text(model.ipa?.lastPathComponent ?? "请选择原始 IPA").lineLimit(1)
                    .truncationMode(.middle).help(model.ipa?.path ?? "")
                Spacer()
                if let ipa = model.ipa {
                    Button("校验") { Task { await model.run(check: ipa) } }
                        .help("在本地校验 SHA-256 和系统镜像")
                }
                Button("选择…") { model.choose() }
            }
            Divider()
            Label("Apple 账户", systemImage: "person.crop.circle").font(.headline)
            TextField("邮箱地址", text: $model.email).textContentType(.username)
            SecureField("密码，仅本次使用", text: $model.password)
            Text("Apple 验证账户，ani.iloader.app 提供 Anisette 服务。签名私钥和验证状态保存在系统钥匙串。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("允许注册所选设备、申请开发签名并安装 Androvia", isOn: $model.consent)
        }.textFieldStyle(.roundedBorder).controlSize(.large).card()
    }
    var challenge: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.verifying {
                Text("Apple 双重认证").font(.title2)
                if !model.choosing {
                    Text(model.sms ? "请输入短信验证码" : "请输入受信任设备上的验证码")
                    SecureField("六位验证码", text: $model.code)
                HStack {
                    Button("验证") { model.answer(model.code) }.buttonStyle(.glassProminent)
                        .disabled(model.code.count != 6 || !model.code.allSatisfy(\.isNumber))
                    Button("重新发送") { model.answer("resend") }
                }
                }
                if model.choosing || model.sms {
                    Button("发送到受信任设备") { model.answer("devices") }
                }
                ForEach(model.methods) { number in
                    Button("短信验证 · 尾号 " + number.tail) { model.answer("sms:" + String(number.id)) }
                }
            } else {
                Text("选择开发团队").font(.title2)
                Text("续签请使用原团队，切换团队可能另装副本。")
                ForEach(model.teams.indices, id: \.self) { i in
                    Button(model.teams[i]) { model.answer(String(i)) }
                }
            }
            Button("取消", role: .cancel) { model.answer("") }
        }.controlSize(.large).card()
    }
}

extension View {
    func card() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
    }
}
