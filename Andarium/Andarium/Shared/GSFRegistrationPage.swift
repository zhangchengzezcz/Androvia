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
                Button(String(localized: "Check this VM"), systemImage: "stethoscope") { inspect() }
                    .disabled(checking || reading)
                if checking { ProgressView(String(localized: "Checking…")) }
                if let report {
                    status(String(localized: "Play Store"), "package:com.android.vending", report)
                    status(String(localized: "Play services"), "package:com.google.android.gms", report)
                    status(String(localized: "Google Services Framework"), "package:com.google.android.gsf", report)
                    status("NFC", "feature:android.hardware.nfc", report)
                    status(String(localized: "Host card emulation"), "feature:android.hardware.nfc.hce", report)
                    status("GPS", "feature:android.hardware.location.gps", report)
                    status(String(localized: "Bluetooth Low Energy"), "feature:android.hardware.bluetooth_le", report)
                }
                if let notice { Text(notice).font(.callout).foregroundStyle(.secondary) }
            } header: { Text(String(localized: "Downloads and compatibility")) } footer: {
                Text(String(localized: "This checks enabled components and hardware declarations locally. For incompatible apps, check Play Protect certification in Play Store → Settings → About."))
            }
            Section {
                if let verified = model.verifiedBootDisk {
                    LabeledContent(String(localized: "Last preflight check"), value: verified)
                }
                if let report {
                    LabeledContent(String(localized: "Android Verified Boot"), value: property("avb=", in: report))
                    LabeledContent(String(localized: "Bootloader lock"), value: property("lock=", in: report))
                    LabeledContent("dm-verity", value: property("verity=", in: report))
                }
                DisclosureGroup(String(localized: "Check Play Integrity")) {
                    Text(String(localized: "1. In the Play Store, tap your profile → Settings → About. Check Play Protect certification."))
                    Text(String(localized: "2. Tap Play Store version seven times, then open Settings → General → Developer options."))
                    Text(String(localized: "3. Under Play Integrity, tap Check integrity. Google returns the result. Androvia does not read your account or token."))
                    Text(String(localized: "BASIC is a basic check. On Android 13 and later, DEVICE requires hardware proof of a locked bootloader and a certified OS. STRONG has additional requirements."))
                    Button(String(localized: "Open Play Store"), systemImage: "bag") { inspect(openStore: true) }
                        .disabled(checking || reading)
                    Link(String(localized: "Google’s testing guide"), destination: URL(string: "https://developer.android.com/google/play/integrity/additional-tools")!)
                }
            } header: { Text(String(localized: "Boot and integrity")) } footer: {
                Text(String(localized: "The host verifies the read-only disk and boot arguments. Android reports an unlocked state as orange / unlocked. Check Google’s verdict separately in the Play Store."))
            }
            Section {
                storeButton(String(localized: "Google Wallet"), "wallet.bifold", "com.google.android.apps.walletnfcrel")
                storeButton(String(localized: "Find Hub"), "location.circle", "com.google.android.apps.adm")
                Link(destination: URL(string: "https://www.google.com/android/find/")!) {
                    Label(String(localized: "Open Find Hub in a browser"), systemImage: "safari")
                }
            } header: { Text(String(localized: "Google apps")) } footer: {
                Text(String(localized: "Tap to pay requires NFC, HCE and device security checks. Offline finding uses Bluetooth. Use the website to find supported devices. Download restrictions may have other causes. Registering a GSF ID does not certify this device."))
            }
            DisclosureGroup(String(localized: "Uncertified device registration · GSF ID")) {
                registration
            }
        }
        .navigationTitle(String(localized: "Google Play and device registration"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { reset() }
        .onChange(of: model.bootRun) { reset() }
    }

    private func status(_ label: String, _ key: String, _ report: Set<String>) -> some View {
        LabeledContent(label) {
            Text(report.contains(key) ? String(localized: "Detected") : String(localized: "Not detected")).foregroundStyle(.secondary)
        }
    }

    private func storeButton(_ title: String, _ icon: String, _ package: String) -> some View {
        Button { inspect(package) } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(report?.contains("package:" + package) == true ? String(localized: "Installed") : String(localized: "View in store")).font(.subheadline)
            }
        }.disabled(reading || checking)
    }

    private func property(_ prefix: String, in lines: Set<String>) -> String {
        guard let line = lines.first(where: { $0.hasPrefix(prefix) && $0.count > prefix.count }) else { return String(localized: "Not reported") }
        return String(line.dropFirst(prefix.count))
    }

    private func inspect(_ package: String? = nil, openStore: Bool = false) {
        guard !checking, !reading else { return }
        guard let shell = model.driver?.guestShell else { notice = String(localized: "Start Android first."); return }
        let boot = model.bootRun
        notice = nil
        checking = true
        if package == nil && !openStore { report = nil }
        task = Task { @MainActor in
            defer { if !Task.isCancelled { checking = false } }
            do {
                let command = openStore ? "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p com.android.vending" : package.map {
                    "am start -a android.intent.action.VIEW -d market://details?id=" + $0 + " -p com.android.vending"
                } ?? "pm list features && pm list packages -e --user 0 com.google.android && pm list packages -e --user 0 com.android.vending"
                    + " && echo avb=$(getprop ro.boot.verifiedbootstate) && echo lock=$(getprop ro.boot.vbmeta.device_state)"
                    + " && echo verity=$(getprop ro.boot.veritymode)"
                let output = try await shell.run(command, limit: .seconds(15))
                guard !Task.isCancelled, model.bootRun == boot else { return }
                guard output.exitCode == 0, !output.text.contains("Error:") else { throw GSFRegistration.Problem.connection }
                if package == nil && !openStore {
                    let keys = Set(output.text.split(whereSeparator: { $0.isNewline }).map(String.init))
                    guard keys.contains(where: { $0.hasPrefix("feature:") }) else { throw GSFRegistration.Problem.connection }
                    report = keys
                } else { notice = String(localized: "Return to Android to check the Play Store.") }
            } catch {
                if !Task.isCancelled { notice = String(localized: "Couldn’t complete the operation. Check that Android is running.") }
            }
        }
    }

    @ViewBuilder private var registration: some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                if let result {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "GSF ID (decimal)")).font(.subheadline).foregroundStyle(.secondary)
                        Text(verbatim: result.decimal).monospacedDigit().font(.title3.bold())
                            .minimumScaleFactor(0.7).lineLimit(1)
                        Text(String(localized: "Hexadecimal  \(result.hex)")).font(.footnote.monospaced()).foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                    Button(copied ? String(localized: "Decimal ID copied") : String(localized: "Copy GSF ID"),
                           systemImage: copied ? "checkmark" : "doc.on.doc") { copy(result) }
                }
                if reading {
                    HStack { ProgressView(); Text(String(localized: "Reading GSF ID…")) }
                } else {
                    Button(result == nil ? String(localized: "Read GSF ID") : String(localized: "Read again"), systemImage: "arrow.clockwise") {
                        read()
                    }.disabled(checking || model.fileBrowser?.running == true)
                }
                if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
            }
            Group {
                Text(String(localized: "The first read installs Androvia GSF Reader in this VM. It requires neither root nor network access. The copied ID stays on this device for five minutes."))
            }
            Group {
                if let result {
                    Button(String(localized: "Copy and open registration"), systemImage: "safari") {
                        copy(result)
                        visit()
                    }
                } else {
                    Button(String(localized: "Open Google registration"), systemImage: "safari") { visit() }
                }
            }
            Group {
                Text(String(localized: "Sign in at www.google.com, paste your GSF ID and submit it yourself. Androvia does not send it automatically. Registration does not change Play Integrity."))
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
            if !opened { problem = String(localized: "Open www.google.com/android/uncertified/ in your browser.") }
        }
    }

    private func read() {
        guard !reading else { return }
        problem = nil
        result = nil
        copied = false
        guard let driver = model.driver, let shell = driver.guestShell else {
            problem = String(localized: "Start Android to read the ID.")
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
                    guard let url = Bundle.main.url(forResource: "AndroviaReader", withExtension: "apk") else {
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
