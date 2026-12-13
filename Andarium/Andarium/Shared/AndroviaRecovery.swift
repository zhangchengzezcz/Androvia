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
    if id == OrbitoStore.factory { return String(localized: "LineageOS 24 · Base") }
    if id == playID || id == classicID {
        return "LineageOS 24 · Google Play"
    }
    return String(localized: "Local image · ") + String(id.prefix(10))
}

struct OrbitoRecoveryButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button(String(localized: "System Recovery"), systemImage: "externaldrive.badge.plus") { model.orbitoPage = .recovery }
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
                Label(String(localized: "Reopen Androvia to finish switching systems."), systemImage: "arrow.clockwise")
            } else if model.orbitoReturned {
                Label(String(localized: "The trial boot did not finish. The previous system and data disk were restored."), systemImage: "arrow.uturn.backward")
            } else {
                Label(model.orbitoTrial ? String(localized: "Trial boot · Separate data disk") : String(localized: "Read-only system · Separate data disk"),
                      systemImage: model.orbitoTrial ? "clock" : "internaldrive")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button { model.orbitoPage = .recovery } label: {
                Label(String(localized: "System Recovery and Installation"), systemImage: "externaldrive.badge.plus")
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
            Text(String(localized: "Choose a system")).font(.title.bold())
            Text("Android 17  ·  LineageOS 24  ·  ARM64")
                .font(.subheadline).foregroundStyle(.secondary)
            if model.orbitoReturned {
                Label(String(localized: "The previous system was restored after an incomplete trial boot."), systemImage: "arrow.uturn.backward.circle")
                    .font(.callout).foregroundStyle(.orange)
            }
            VStack(spacing: 0) {
                choice(String(localized: "Base"), String(localized: "Built in, no download needed"), "cpu", .blue, model.orbitoID == OrbitoStore.factory) {
                    model.orbitoPage = .factory
                }
                Divider().padding(.leading, 64)
                let play = [playID, classicID].contains(model.orbitoID)
                choice(String(localized: "Google Play edition"), play ? String(localized: "Installed · No root required") : String(localized: "Play Store and Google services"), "bag", .teal, play) {
                    model.orbitoPage = .play
                }
                Divider().padding(.leading, 64)
                choice(String(localized: "Install from Files"), String(localized: "Signed image or supported GApps ZIP"), "folder", .indigo, false) {
                    model.orbitoPage = .files
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
            Label(systemName(model.orbitoID), systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
            if [playID, classicID].contains(model.orbitoID) {
                Text(String(localized: "You can skip sign-in during setup and sign in through the Play Store later."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if model.orbitoNeedsRestart { Text(String(localized: "Reopen Androvia to finish switching.")).font(.callout) }
            Button {
                model.sheet = .create
            } label: {
                Text(String(localized: "Create virtual machine")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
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
        case .system: String(localized: "Restart Android")
        case .recovery: String(localized: "Restart in Recovery")
        case .shutdown: String(localized: "Shut down")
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
                Text(String(localized: "Save your work in Android. This affects only the current VM. After shutdown you can install images and back up data from Home."))
            }.disabled(!available)
            if sending { ProgressView(String(localized: "Sending request…")) }
            if let problem { Text(problem).foregroundStyle(.secondary) }
        }
        .navigationTitle(String(localized: "Restart and shut down"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(String(localized: "Confirm action"), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { action in
            Button(action.label, role: .destructive) { perform(action) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { action in
            Text(String(localized: "Run “") + action.label + String(localized: "” on this VM? Unsaved changes may be lost."))
        }
    }

    private func perform(_ action: OrbitoPowerAction) {
        guard available, let shell = model.driver?.guestShell else {
            problem = String(localized: "Android is not connected.")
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
                    problem = String(localized: "Android declined the request (") + String(code) + ")."
                } else {
                    close()
                }
            } catch {
                // A restart may tear down adbd before it returns the exit code.
                try? await Task.sleep(for: .seconds(3))
                if model.bootRun == boot, model.phase == .running(.normal) {
                    problem = String(localized: "No confirmation from Android. Check the VM before retrying.")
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
                    Button(String(localized: "Instructions"), systemImage: "questionmark.circle") { help = true }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                    collapseButton
                }
                HStack(spacing: 8) {
                    Button(String(localized: "Move up"), systemImage: "chevron.up", action: actions.volumeUp)
                    Button(String(localized: "Move down"), systemImage: "chevron.down", action: actions.volumeDown)
                    Button(String(localized: "Confirm"), systemImage: "checkmark", action: actions.power)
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
        .alert(String(localized: "Recovery controls"), isPresented: $help) {
            Button(String(localized: "Got it"), role: .cancel) {}
        } message: {
            Text(String(localized: "Use the arrows to select an item and the checkmark to confirm. Choose Reboot system now to return to Android. Shut down before installing or backing up. Factory reset erases all data."))
        }
    }

    private var collapseButton: some View {
        Button(collapsed ? String(localized: "Show controls") : String(localized: "Hide controls"), systemImage: collapsed ? "gamecontroller" : "chevron.down.circle") {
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
                Section(String(localized: "Installation source")) {
                    Label(request.url.lastPathComponent.isEmpty ? String(localized: "System package") : request.url.lastPathComponent,
                          systemImage: "shippingbox")
                    Text(request.url.host ?? String(localized: "Local file")).foregroundStyle(.secondary)
                }
                Section(String(localized: "After installation")) {
                    Text(String(localized: "Verification creates a separate read-only image. You can switch to it later. Your system and data are preserved."))
                    Text(String(localized: "Keep Androvia open and allow at least 3 GB of free space.")).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(String(localized: "Confirm installation"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                GeometryReader { geo in
                    let travel = max(1, geo.size.width - 56)
                    let x = min(travel, max(0, drag))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
                        Text(String(localized: "Slide to install")).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 54).frame(maxWidth: .infinity)
                            .opacity(1 - min(1, x / travel * 3))
                        Image(systemName: "chevron.right.2").font(.headline.bold())
                            .foregroundStyle(.white).frame(width: 48, height: 48)
                            .glassEffect(.regular.tint(.accentColor).interactive(), in: .circle)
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
                    .accessibilityLabel(String(localized: "Confirm installation"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("orbito-slide")
                    .accessibilityAction { accessiblePrompt = true }
                }
                .frame(height: 56).padding()
            }
            .alert(String(localized: "Install this system package?"), isPresented: $accessiblePrompt) {
                Button(String(localized: "Install")) { submit() }
                Button(String(localized: "Cancel"), role: .cancel) {}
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
    @AppStorage("downloadConcurrency") private var concurrency = 16
    @State private var meter = DownloadMeter()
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
                        ProgressView(remote && progress < 0.6 ? String(localized: "Downloading") : String(localized: "Verifying and installing"), value: progress)
                        if remote && progress < 0.6 { TransferView(meter: meter) }
                        Button(String(localized: "Cancel installation"), role: .cancel) { operation?.cancel() }
                    } footer: { Text(String(localized: "Keep Androvia open. Cancelling leaves existing images unchanged.")) }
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
            .navigationTitle(page == .play ? String(localized: "Google Play edition") : String(localized: "System Recovery"))
            .toolbar { Button(String(localized: "Done")) { dismiss() }.disabled(model.orbitoIsInstalling) }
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
            .alert(String(localized: "Install from URL"), isPresented: $addingURL) {
                TextField("https://", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(String(localized: "Next")) {
                    guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
                          OrbitoDownload.allowed(url) else { errorText = String(localized: "Enter an HTTPS download URL."); return }
                    pendingInstall = InstallRequest(url: url)
                    address = ""
                }
                Button(String(localized: "Cancel"), role: .cancel) { address = "" }
            } message: { Text(String(localized: "Enter a direct HTTPS link to a signed system package or supported ZIP.")) }
            .alert(String(localized: "Switch to this system?"), isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
                   presenting: candidate) { id in
                Button(String(localized: "Switch system")) { select(id) }
                if offersCopy(id) {
                    Button(String(localized: "Copy current data and switch")) { select(id, copy: true) }
                }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: { id in
                Text(systemName(id) + (offersCopy(id)
                    ? String(localized: " A fresh data disk is used by default. You can copy apps, accounts and device identity. The original system and snapshots are preserved.")
                    : String(localized: " This system uses its own data disk and snapshots.")))
            }
            .alert(String(localized: "Couldn’t complete the operation"), isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button(String(localized: "OK"), role: .cancel) {}
            } message: { Text(errorText ?? "") }
        }.interactiveDismissDisabled(model.orbitoIsInstalling)
    }

    private var playSection: some View {
        Section {
            if let id = existingPlay, page == .play {
                Button(id == state.selected ? String(localized: "Google Play edition selected") : String(localized: "Use installed Google Play edition"),
                       systemImage: "bag") { candidate = id }.disabled(id == state.selected)
            } else if existingPlay == nil {
                Button(canResume ? String(localized: "Resume Google Play download") : String(localized: "Download and install Google Play"), systemImage: "arrow.down.circle") {
                    pendingInstall = InstallRequest(url: OrbitoDownload.play)
                }.accessibilityIdentifier("orbito-download")
            }
            if existingPlay == nil {
                Picker("Parallel downloads", selection: $concurrency) {
                    ForEach([1, 4, 8, 16, 32, 64], id: \.self) { n in Text(verbatim: String(n)).tag(n) }
                }
            }
            if canResume, let store = model.orbitoStore {
                Button(String(localized: "Clear partial download"), systemImage: "trash") {
                    do {
                        try OrbitoDownload.discardPartial(store)
                        canResume = false
                    } catch { errorText = error.localizedDescription }
                }
            }
        } footer: {
            if existingPlay == nil {
                Text(String(localized: "Download MindTheGapps 17.0.0 arm64 (20261127_104311, 544 MB) from GitHub. Assembly uses the built-in image on this device. Allow at least 3 GB of free space."))
            }
        }
    }

    private var filesSection: some View {
        Section {
            Button(String(localized: "Install from the Files app"), systemImage: "folder.badge.plus") { picking = true }
            Button(String(localized: "Install update from URL"), systemImage: "link") { addingURL = true }
            DisclosureGroup(String(localized: "How to import GApps")) {
                Text(String(localized: "1. Save the original MindTheGapps ZIP to Files. Do not extract or modify it."))
                Link(String(localized: "Download the Android 17 ARM64 ZIP"), destination: OrbitoDownload.play)
                Text(String(localized: "2. Shut down Android, choose Install from Files, select the ZIP and slide to confirm."))
                Text(String(localized: "3. After verification, switch systems and create or start the VM. No root access or Recovery required."))
            }
        } footer: {
            Text(String(localized: "Use a signed .androvia or legacy .orbito package, or the original MindTheGapps 17 arm64 ZIP (20261127_104311). Your current system is preserved."))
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
        } header: { Text(String(localized: "Boot image")) } footer: {
            Text(String(localized: "Each system has separate data and snapshots. Reopening the app after an incomplete trial boot restores the previous system."))
        }
    }

    private var dashboard: some View {
        Section {
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                tile(String(localized: "Install system"), "folder.fill", .blue) { picking = true }
                tile(String(localized: "Backup and restore"), "clock.arrow.circlepath", .teal) {
                    model.orbitoShowSnapshots = true
                    dismiss()
                }.disabled(model.guest == nil || model.orbitoNeedsRestart)
                tile(String(localized: "Start system"), "play.fill", .indigo) {
                    dismiss()
                    model.start(.normal, withoutRoot: true)
                }.disabled(!canBoot)
                tile(String(localized: "Enter Recovery"), "wrench.and.screwdriver.fill", .orange) {
                    dismiss()
                    model.start(.recovery, withoutRoot: true)
                }.disabled(!canBoot)
            }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        } header: {
            Text(systemName(model.orbitoID)).textCase(nil)
        } footer: {
            Text(model.guest == nil ? String(localized: "Create a VM to start Android, back it up or enter Lineage Recovery.") :
                 String(localized: "Recovery uses Lineage Recovery. Backups contain only the current instance’s data. Choose a boot image below to switch systems."))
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
            Button(String(localized: "Back up and restore data"), systemImage: "clock.arrow.circlepath") {
                model.orbitoShowSnapshots = true
                dismiss()
            }.disabled(model.guest == nil || model.orbitoNeedsRestart)
            Button(String(localized: "Enter Lineage Recovery"), systemImage: "wrench.and.screwdriver") {
                dismiss()
                model.start(.recovery, withoutRoot: true)
            }.disabled(model.guest == nil || model.orbitoNeedsRestart || !model.plan.allowsStart || !model.host.runsGuestGraphics)
        } footer: {
            Text(String(localized: "Available after creating a VM. In Recovery, navigate with the arrows and tap Confirm."))
        }
    }

    private func subtitle(_ id: String) -> String {
        let version = id == classicID ? String(localized: " · Prebuilt") : (id == playID ? String(localized: " · ZIP") : "")
        if id == model.orbitoID { return (model.orbitoTrial ? String(localized: "Trial boot pending") : String(localized: "Current system")) + version }
        if id == state.previous || id == state.current { return String(localized: "Restore this system and its data") + version }
        return String(localized: "Available") + version + " · " + String(id.prefix(10))
    }

    private func refresh() {
        guard let store = model.orbitoStore else {
            systems = [OrbitoStore.factory]
            message = String(localized: "System storage unavailable.")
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
        let current = DownloadMeter()
        meter = current
        let maximum = concurrency
        let worker = Task.detached(priority: .userInitiated) {
            if url.isFileURL { return try store.install(url, progress: update) }
            return try await OrbitoDownload(url: url, concurrency: maximum, meter: current, progress: update).install(url, into: store)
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
                message = String(localized: "Verified and installed.")
                if id != state.selected { candidate = id }
            } catch {
                if worker.isCancelled { message = String(localized: "Installation cancelled.") }
                else if OrbitoDownload.isTLS(error) {
                    errorText = String(localized: "TLS verification failed. Check the system clock and VPN rules for github.com and release-assets.githubusercontent.com. Disable HTTPS inspection for these hosts or import the original ZIP.")
                }
                else if url == OrbitoDownload.play { errorText = error.localizedDescription + String(localized: " Resume the download or install from Files.") }
                else { errorText = error.localizedDescription }
            }
        }
    }
}
