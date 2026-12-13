// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import SwiftUI
import UniformTypeIdentifiers

enum OrbitoPage: String, Identifiable {
    case recovery, play, files, factory
    var id: String { rawValue }
}

private let playID = "b3154c328399ed4375816f02be610248d0ffeffac762c00db3283ee83c900d5d"
private let classicID = "3e2d5cb238a8b89a759262ac8eae5760a50a04c11aaadf51228b7ececc5999cd"

private func systemName(_ id: String) -> String {
    if id == OrbitoStore.factory { return "LineageOS 24 · 原版" }
    if id == playID || id == classicID {
        return "LineageOS 24 · Google Play"
    }
    return "本地镜像 · " + String(id.prefix(10))
}

struct OrbitoRecoveryButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button("系统恢复", systemImage: "externaldrive.badge.plus") { model.orbitoPage = .recovery }
            .accessibilityIdentifier("orbito-recovery")
            .disabled(!model.orbitoIdle)
    }
}

struct OrbitoPanel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Android 17", systemImage: "cpu").font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text(systemName(model.orbitoID)).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            if model.orbitoNeedsRestart {
                Label("请重新打开 Androvia 以完成系统切换。", systemImage: "arrow.clockwise")
            } else if model.orbitoReturned {
                Label("试启动未完成，已恢复原系统和数据盘。", systemImage: "arrow.uturn.backward")
            } else {
                Label(model.orbitoTrial ? "试启动 · 独立数据盘" : "只读系统 · 独立数据盘",
                      systemImage: model.orbitoTrial ? "clock" : "internaldrive")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button { model.orbitoPage = .recovery } label: {
                Label("系统恢复与安装", systemImage: "externaldrive.badge.plus")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.glass)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .disabled(!model.orbitoIdle)
    }
}

struct OrbitoSetup: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("选择系统版本").font(.title.bold())
            Text("Android 17  ·  LineageOS 24  ·  ARM64")
                .font(.subheadline).foregroundStyle(.secondary)
            if model.orbitoReturned {
                Label("上次试启动未完成，已回到原系统。", systemImage: "arrow.uturn.backward.circle")
                    .font(.callout).foregroundStyle(.orange)
            }
            VStack(spacing: 0) {
                choice("原版", "内置系统，无需下载", "cpu", .blue, model.orbitoID == OrbitoStore.factory) {
                    model.orbitoPage = .factory
                }
                Divider().padding(.leading, 64)
                let play = [playID, classicID].contains(model.orbitoID)
                choice("Google Play 版", play ? "已安装 · 无需 Root" : "Play 商店和 Google 服务", "bag", .teal, play) {
                    model.orbitoPage = .play
                }
                Divider().padding(.leading, 64)
                choice("从文件安装", "签名镜像或指定的 GApps ZIP", "folder", .indigo, false) {
                    model.orbitoPage = .files
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
            Label(systemName(model.orbitoID), systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
            if [playID, classicID].contains(model.orbitoID) {
                Text("首次设置建议先跳过 Google 登录，进入桌面后再打开 Play 商店登录。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if model.orbitoNeedsRestart { Text("请重新打开 Androvia 以完成切换。").font(.callout) }
            Button {
                model.sheet = .create
            } label: {
                Text("创建虚拟机").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("orbito-create")
            .disabled(model.orbitoNeedsRestart || !model.host.runsGuestGraphics)
        }
        .disabled(!model.orbitoIdle)
    }

    private func choice(_ title: String, _ detail: String, _ symbol: String, _ color: Color,
                        _ selected: Bool, action: @escaping () -> Void) -> some View {
        Button { if !selected { action() } } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol).font(.title3.weight(.medium)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(color.gradient, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                } else {
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
            }.padding(16).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("orbito-" + symbol)
    }
}

/// Only normal Android has a guest shell. Recovery uses physical-key events.
private enum OrbitoPowerAction: String, Identifiable, CaseIterable {
    case system, recovery, shutdown
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: "重启系统"
        case .recovery: "重启到 Recovery"
        case .shutdown: "关机"
        }
    }
    var symbol: String {
        switch self {
        case .system: "arrow.clockwise"
        case .recovery: "wrench.and.screwdriver"
        case .shutdown: "power"
        }
    }
    var command: String {
        switch self {
        case .system: "reboot"
        case .recovery: "reboot recovery"
        case .shutdown: "reboot -p"
        }
    }
}

struct OrbitoPowerMenu: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var pending: OrbitoPowerAction?
    @State private var sending = false
    @State private var problem: String?

    private var available: Bool {
        model.phase == .running(.normal) && model.busy == nil && model.spacePause == nil
            && model.fileBrowser?.busy != true && !sending
    }

    var body: some View {
        List {
            Section {
                ForEach(OrbitoPowerAction.allCases) { action in
                    Button {
                        pending = action
                    } label: {
                        HStack(spacing: 14) {
                            IconTile(symbol: action.symbol, color: action == .shutdown ? .red : .accentColor)
                            Text(action.label).font(.headline).foregroundStyle(.primary)
                        }.frame(minHeight: 48)
                    }.accessibilityIdentifier("orbito-power-" + action.rawValue)
                }
            } footer: {
                Text("仅影响当前虚拟机。请先保存 Android 内的工作。关机后可在首页安装镜像或备份数据。")
            }.disabled(!available)
            if sending { ProgressView("正在发送请求…") }
            if let problem { Text(problem).foregroundStyle(.secondary) }
        }
        .navigationTitle("重启与关机")
        .navigationBarTitleDisplayMode(.inline)
        .alert("确认操作", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { action in
            Button(action.label, role: .destructive) { perform(action) }
            Button("取消", role: .cancel) {}
        } message: { action in
            Text("即将对当前 Android 虚拟机执行「" + action.label + "」。未保存的内容可能丢失。")
        }
    }

    private func perform(_ action: OrbitoPowerAction) {
        guard available, let shell = model.driver?.guestShell else {
            problem = "当前没有可用的 Android 连接。"
            return
        }
        let boot = model.bootRun
        sending = true
        problem = nil
        Task { @MainActor in
            defer { sending = false }
            guard model.bootRun == boot, model.phase == .running(.normal) else { return }
            do {
                let result = try await shell.run(action.command, limit: .seconds(30))
                guard model.bootRun == boot else { return }
                if let code = result.exitCode, code != 0 {
                    problem = "Android 拒绝了请求（" + String(code) + "）。"
                } else {
                    close()
                }
            } catch {
                // A restart may tear down adbd before it returns the exit code.
                try? await Task.sleep(for: .seconds(3))
                if model.bootRun == boot, model.phase == .running(.normal) {
                    problem = "未收到 Android 的确认。请先查看虚拟机状态，再决定是否重试。"
                }
            }
        }
    }
}

struct OrbitoRecoveryPad: View {
    let actions: SideKeyActions
    @State private var collapsed = false
    @State private var help = false

    var body: some View {
        VStack(spacing: 6) {
            if !collapsed {
                HStack {
                    Text("Lineage Recovery").font(.subheadline.bold())
                    Spacer()
                    Button("操作说明", systemImage: "questionmark.circle") { help = true }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                    collapseButton
                }
                HStack(spacing: 8) {
                    Button("上移", systemImage: "chevron.up", action: actions.volumeUp)
                    Button("下移", systemImage: "chevron.down", action: actions.volumeDown)
                    Button("确认", systemImage: "checkmark", action: actions.power)
                        .buttonStyle(.borderedProminent).tint(.teal)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .labelStyle(.iconOnly).font(.headline).buttonSizing(.flexible)
            } else {
                collapseButton
            }
        }
        .frame(maxWidth: collapsed ? 48 : 340)
        .foregroundStyle(.white).tint(.white)
        .padding(.horizontal, collapsed ? 0 : 12).padding(.bottom, collapsed ? 0 : 12)
        .background(Color(red: 0.04, green: 0.09, blue: 0.17).opacity(0.96),
                    in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .alert("恢复模式操作", isPresented: $help) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("用上下箭头选中菜单项，点对勾执行。选 Reboot system now 返回 Android。安装系统包和备份数据请先关机，再打开首页的「系统恢复与安装」。Factory reset 会清空当前数据。")
        }
    }

    private var collapseButton: some View {
        Button(collapsed ? "展开按键" : "收起按键", systemImage: collapsed ? "gamecontroller" : "chevron.down.circle") {
            collapsed.toggle()
        }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
    }
}

private struct InstallRequest: Identifiable {
    let id = UUID()
    let url: URL
    var copies: PickedCopies? = nil
}

private struct InstallConfirmation: View {
    let request: InstallRequest
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: CGFloat = 0
    @State private var submitted = false
    @State private var accessiblePrompt = false

    var body: some View {
        NavigationStack {
            List {
                Section("安装来源") {
                    Label(request.url.lastPathComponent.isEmpty ? "系统包" : request.url.lastPathComponent,
                          systemImage: "shippingbox")
                    Text(request.url.host ?? "本机文件").foregroundStyle(.secondary)
                }
                Section("安装后") {
                    Text("校验通过后生成独立的只读系统镜像。原系统和数据会保留，完成后再选择是否切换。")
                    Text("请预留至少 3 GB 空间并保持应用在前台。").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("确认安装")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                GeometryReader { geo in
                    let travel = max(1, geo.size.width - 56)
                    let x = min(travel, max(0, drag))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Text("向右滑动安装").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 54).frame(maxWidth: .infinity)
                            .opacity(1 - min(1, x / travel * 3))
                        Image(systemName: "chevron.right.2").font(.headline.bold())
                            .foregroundStyle(.white).frame(width: 48, height: 48)
                            .background(Color.accentColor, in: Circle())
                            .contentShape(Circle())
                            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                                .updating($drag) { value, state, _ in state = value.translation.width }
                                .onEnded { value in
                                    if value.translation.width >= travel * 0.92 { submit() }
                                })
                            .offset(x: 4 + x)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .animation(reduceMotion || drag != 0 ? nil : .snappy, value: drag)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("确认安装")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("orbito-slide")
                    .accessibilityAction { accessiblePrompt = true }
                }
                .frame(height: 56).padding()
            }
            .alert("确认安装此系统包？", isPresented: $accessiblePrompt) {
                Button("安装") { submit() }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func submit() {
        guard !submitted else { return }
        submitted = true
        confirm()
    }
}

struct OrbitoRecovery: View {
    @State private var pendingInstall: InstallRequest?
    @State private var approvedInstall: InstallRequest?
    @Environment(\.dynamicTypeSize) private var typeSize
    let page: OrbitoPage
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var systems: [String] = []
    @State private var state = OrbitoStore.Selection()
    @State private var progress = 0.0
    @State private var errorText: String?
    @State private var candidate: String?
    @State private var message: String?
    @State private var address = ""
    @State private var addingURL = false
    @State private var remote = false
    @State private var canResume = false
    @State private var operation: Task<String, Error>?

    private var existingPlay: String? {
        [playID, classicID].first(where: systems.contains)
    }

    var body: some View {
        NavigationStack {
            List {
                if model.orbitoIsInstalling {
                    Section {
                        ProgressView(remote && progress < 0.6 ? "正在下载" : "正在校验并安装", value: progress)
                        Button("取消安装", role: .cancel) { operation?.cancel() }
                    } footer: { Text("请保持 Androvia 在前台。取消安装不会修改现有镜像。") }
                }
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
                Group {
                    if page == .recovery { dashboard }
                    if page == .play { playSection }
                    filesSection
                    if page != .play && (existingPlay == nil || canResume) { playSection }
                    systemSection
                    if page == .recovery { AndroviaBootLockSection() }
                    if page != .recovery { toolsSection }
                }.disabled(!model.orbitoIdle || model.orbitoStore == nil)
            }
            .navigationTitle(page == .play ? "Google Play 版" : "系统恢复")
            .toolbar { Button("完成") { dismiss() }.disabled(model.orbitoIsInstalling) }
            .onAppear { refresh() }
            .task {
                guard model.orbitoStore != nil else { return }
                if page == .files { picking = true }
                if page == .factory { candidate = OrbitoStore.factory }
                if page == .play, let id = existingPlay, id != state.selected { candidate = id }
            }
            .documentCopyPicker(isPresented: $picking, types: [.item]) { result in
                do {
                    let copies = try result.get()
                    if let url = copies.urls.first { pendingInstall = InstallRequest(url: url, copies: copies) }
                } catch { errorText = error.localizedDescription }
            }
            .sheet(item: $pendingInstall, onDismiss: {
                guard let approved = approvedInstall else { return }
                approvedInstall = nil
                install(approved.url, copies: approved.copies)
            }) { request in
                InstallConfirmation(request: request) {
                    approvedInstall = request
                    pendingInstall = nil
                }
            }
            .alert("从网址安装", isPresented: $addingURL) {
                TextField("https://", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("下一步") {
                    guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
                          OrbitoDownload.allowed(url) else { errorText = "请输入 HTTPS 下载地址。"; return }
                    pendingInstall = InstallRequest(url: url)
                    address = ""
                }
                Button("取消", role: .cancel) { address = "" }
            } message: { Text("输入签名系统包或指定 ZIP 的 HTTPS 直链。") }
            .alert("切换到此系统？", isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
                   presenting: candidate) { id in
                Button("切换系统") { select(id) }
                if offersCopy(id) {
                    Button("复制当前数据并切换") { select(id, copy: true) }
                }
                Button("取消", role: .cancel) {}
            } message: { id in
                Text(systemName(id) + (offersCopy(id)
                    ? " 默认使用全新数据盘。可选择复制应用、账号和设备身份，原系统及快照会保留。"
                    : " 将使用自己的数据盘和快照。"))
            }
            .alert("无法完成操作", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(errorText ?? "") }
        }.interactiveDismissDisabled(model.orbitoIsInstalling)
    }

    private var playSection: some View {
        Section {
            if let id = existingPlay, page == .play {
                Button(id == state.selected ? "Google Play 版已选用" : "选用已安装的 Google Play 版",
                       systemImage: "bag") { candidate = id }.disabled(id == state.selected)
            } else if existingPlay == nil {
                Button(canResume ? "继续下载 Google Play 版" : "下载并安装 Google Play 版", systemImage: "arrow.down.circle") {
                    pendingInstall = InstallRequest(url: OrbitoDownload.play)
                }.accessibilityIdentifier("orbito-download")
            }
            if canResume, let store = model.orbitoStore {
                Button("清除未完成的下载", systemImage: "trash") {
                    do {
                        try OrbitoDownload.discardPartial(store)
                        canResume = false
                    } catch { errorText = error.localizedDescription }
                }
            }
        } footer: {
            if existingPlay == nil {
                Text("从 GitHub 下载 MindTheGapps 17.0.0 arm64（20261127_104311，544 MB）。使用内置系统在本机生成只读镜像，建议预留 3 GB 空间。")
            }
        }
    }

    private var filesSection: some View {
        Section {
            Button("从「文件」安装", systemImage: "folder.badge.plus") { picking = true }
            Button("从网址安装更新", systemImage: "link") { addingURL = true }
            DisclosureGroup("如何导入 GApps？") {
                Text("1. 将下方指定的 MindTheGapps 原始 ZIP 保存到「文件」，不要解压或改包。")
                Link("下载 Android 17 · ARM64 原包", destination: OrbitoDownload.play)
                Text("2. 关闭 Android，点「从『文件』安装」，选中 ZIP，核对文件名后向右滑动安装。")
                Text("3. 校验完成后点「切换系统」，创建或启动虚拟机。无需进入 Lineage Recovery，也无需开启 Root。")
            }
        } footer: {
            Text("支持 Androvia 签名的 .androvia 或旧版 .orbito 包或 MindTheGapps 17 arm64（20261127_104311）原始 ZIP。安装保留原系统。")
        }
    }

    private var systemSection: some View {
        Section {
            ForEach(systems, id: \.self) { id in
                Button { if id != state.selected { candidate = id } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(systemName(id)).foregroundStyle(.primary)
                            Text(subtitle(id)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if id == state.selected { Image(systemName: "checkmark.circle.fill") }
                    }.contentShape(Rectangle())
                }.accessibilityAddTraits(id == state.selected ? .isSelected : [])
                .accessibilityIdentifier("orbito-system-" + String(id.prefix(8)))
            }
        } header: { Text("启动镜像") } footer: {
            Text("各系统的数据和快照互相独立。若试启动未完成，重新打开应用会自动回退。")
        }
    }

    private var dashboard: some View {
        Section {
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                tile("安装系统", "folder.fill", .blue) { picking = true }
                tile("备份与恢复", "clock.arrow.circlepath", .teal) {
                    model.orbitoShowSnapshots = true
                    dismiss()
                }.disabled(model.guest == nil || model.orbitoNeedsRestart)
                tile("启动系统", "play.fill", .indigo) {
                    dismiss()
                    model.start(.normal, withoutRoot: true)
                }.disabled(!canBoot)
                tile("进入恢复模式", "wrench.and.screwdriver.fill", .orange) {
                    dismiss()
                    model.start(.recovery, withoutRoot: true)
                }.disabled(!canBoot)
            }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        } header: {
            Text(systemName(model.orbitoID)).textCase(nil)
        } footer: {
            Text(model.guest == nil ? "先创建虚拟机，即可启动、备份或进入 Lineage Recovery。" :
                 "恢复模式使用 Lineage Recovery。备份只包含当前实例的数据，切换系统请在下方选择启动镜像。")
        }
    }

    private var canBoot: Bool {
        model.guest != nil && !model.orbitoNeedsRestart && model.plan.allowsStart && model.host.runsGuestGraphics
    }

    private func tile(_ title: String, _ symbol: String, _ color: Color,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(color)
                Text(title).font(.headline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }.padding(16).frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain).accessibilityIdentifier("orbito-tile-" + symbol)
    }

    private var toolsSection: some View {
        Section {
            Button("备份与恢复数据", systemImage: "clock.arrow.circlepath") {
                model.orbitoShowSnapshots = true
                dismiss()
            }.disabled(model.guest == nil || model.orbitoNeedsRestart)
            Button("进入 Lineage Recovery", systemImage: "wrench.and.screwdriver") {
                dismiss()
                model.start(.recovery, withoutRoot: true)
            }.disabled(model.guest == nil || model.orbitoNeedsRestart || !model.plan.allowsStart || !model.host.runsGuestGraphics)
        } footer: {
            Text("创建虚拟机后可用。在 Recovery 中，点底部箭头移动，再点确认。")
        }
    }

    private func subtitle(_ id: String) -> String {
        let version = id == classicID ? " · 预制版" : (id == playID ? " · ZIP 版" : "")
        if id == model.orbitoID { return (model.orbitoTrial ? "待试启动" : "当前系统") + version }
        if id == state.previous || id == state.current { return "回退到此系统及其数据" + version }
        return "可切换" + version + " · " + String(id.prefix(10))
    }

    private func refresh() {
        guard let store = model.orbitoStore else {
            systems = [OrbitoStore.factory]
            message = "未连接系统存储。"
            return
        }
        do {
            canResume = OrbitoDownload.canResume(store)
            systems = try store.installed()
            state = try store.read()
        } catch { errorText = error.localizedDescription }
    }

    private func offersCopy(_ id: String) -> Bool {
        guard let store = model.orbitoStore, model.guest != nil, state.trial == nil else { return false }
        return !FileManager.default.fileExists(atPath: store.guest(id).path)
    }

    private func select(_ id: String, copy: Bool = false) {
        guard model.orbitoIdle, let store = model.orbitoStore else { return }
        do {
            try store.validate(id)
            if copy { try store.cloneData(from: model.orbitoID, to: id) }
            try store.select(id)
            model.orbitoNeedsRestart = id != model.orbitoID
            dismiss()
        } catch { errorText = error.localizedDescription }
    }

    private func install(_ url: URL, copies: PickedCopies? = nil) {
        guard model.orbitoIdle, let store = model.orbitoStore else { return }
        progress = 0
        remote = !url.isFileURL
        message = nil
        model.orbitoIsInstalling = true
        let update: @Sendable (Double) -> Void = { value in
            Task { @MainActor in progress = max(progress, value) }
        }
        let worker = Task.detached(priority: .userInitiated) {
            if url.isFileURL { return try store.install(url, progress: update) }
            return try await OrbitoDownload(url: url, progress: update).install(url, into: store)
        }
        operation = worker
        Task {
            defer {
                withExtendedLifetime(copies) {}
                operation = nil
                canResume = OrbitoDownload.canResume(store)
                model.orbitoIsInstalling = false
            }
            do {
                let id = try await worker.value
                refresh()
                message = "校验通过，安装完成。"
                if id != state.selected { candidate = id }
            } catch {
                if worker.isCancelled { message = "已取消安装。" }
                else if url == OrbitoDownload.play { errorText = error.localizedDescription + " 可重新下载续传，或从文件安装。" }
                else { errorText = error.localizedDescription }
            }
        }
    }
}
