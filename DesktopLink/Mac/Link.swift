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
        .windowResizability(.contentSize)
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
        p.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("orbito-engine")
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

struct LinkView: View {
    @State private var model = Model()
    @State private var about = false
    private let release = URL(string: "https://github.com/zhangchengzezcz/Orbito/releases/tag/v1.4.0")!

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 68, height: 68)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Androvia Link").font(.system(size: 27, weight: .semibold, design: .rounded))
                    Text("iPhone 与 iPad  ·  Androvia 1.4.0 (23)").foregroundStyle(.secondary)
                }
                Spacer()
                Button { about = true } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.glass).controlSize(.large).help("许可与致谢")
            }
            if model.verifying || !model.teams.isEmpty {
                ScrollView { challenge }
            } else {
                VStack(spacing: 16) {
                    HStack {
                        Label("设备", systemImage: "iphone")
                        Picker("设备", selection: $model.selected) {
                            Text("选择 USB 设备").tag("")
                            ForEach(model.devices, id: \.self) { id in
                                Text("USB  ·  \(id.suffix(6))").tag(id)
                            }
                        }.labelsHidden()
                        Spacer()
                        Button("开启 JIT") { Task { await model.run(jit: true) } }
                            .disabled(model.selected.isEmpty).buttonStyle(.glass)
                            .help("USB 直连，在手机首页确认使用 StikDebug")
                        Button { Task { await model.run() } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.glass).help("刷新设备")
                    }
                    Divider()
                    HStack {
                        Label("应用", systemImage: "shippingbox")
                        Text(model.ipa?.lastPathComponent ?? "请选择原始 IPA").lineLimit(1)
                            .foregroundStyle(.secondary).help(model.ipa?.path ?? "")
                        Spacer()
                        if let ipa = model.ipa {
                            Button("校验") { Task { await model.run(check: ipa) } }
                                .buttonStyle(.glass).help("在本地校验 SHA-256 和系统镜像")
                        }
                        Button("选择…") { model.choose() }.buttonStyle(.glass)
                    }
                }.card().disabled(model.busy)
                VStack(alignment: .leading, spacing: 13) {
                    Label("Apple 账户", systemImage: "person.crop.circle").font(.headline)
                    TextField("邮箱地址", text: $model.email).textContentType(.username)
                    SecureField("密码，仅本次使用", text: $model.password)
                    Text("账户由 Apple 验证，使用 ani.iloader.app 的 Anisette 服务。签名私钥和验证状态存入系统钥匙串。")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Toggle("允许注册所选设备、申请开发签名并安装 Androvia", isOn: $model.consent)
                }.textFieldStyle(.roundedBorder).controlSize(.large).card().disabled(model.busy)
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.status).foregroundStyle(model.failed ? Color.red : .secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 16) {
                HStack {
                    Link("下载原始 IPA", destination: release)
                    Spacer()
                    Button { Task { await model.run(sign: true) } } label: {
                        Label("签名并安装 / 续签", systemImage: "arrow.down.to.line").padding(.horizontal, 12)
                    }.buttonStyle(.glassProminent).controlSize(.extraLarge).disabled(!model.ready)
                }
            }
        }
        .padding(26).frame(width: 508, height: 595)
        .background {
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(colors: [.cyan.opacity(0.19), .clear, .blue.opacity(0.13)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }.ignoresSafeArea()
        }
        .task { await model.run() }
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
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}
