// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI

struct AndroviaHighlights: View {
    @Environment(\.dismiss) private var dismiss
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static let key = "androvia.lastHighlightsVersion"

    static func shouldShow(existing: Bool, defaults: UserDefaults) -> Bool {
        guard !version.isEmpty else { return false }
        if let previous = defaults.string(forKey: key) {
            return version.compare(previous, options: .numeric) == .orderedDescending
        }
        if existing { return true }
        defaults.set(version, forKey: key)
        return false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 8) {
                    AndroidGlassMark()
                    Text("What’s New in Androvia").font(.largeTitle.bold())
                        .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Text("Version \(Self.version)").foregroundStyle(.secondary)
                }.padding(.vertical, 10)
                feature("signature", "Renew on this device", "Use your Androvia Link account and LocalDevVPN to renew before your profile expires.")
                feature("chart.xyaxis.line", "See download speeds", "Watch the live speed graph and choose up to 64 parallel downloads in Recovery.")
                feature("arrow.right.circle", "Slide to install", "Check the selected package, then slide right to start the installation.")
            }
            .frame(maxWidth: 460).padding(.horizontal, 28).padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button { dismiss() } label: {
                Text("Continue").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent).controlSize(.large)
            .frame(maxWidth: 460).padding(.horizontal, 28).padding(.vertical, 16)
            .accessibilityIdentifier("highlights-continue")
        }
        .presentationSizing(.form)
    }

    private func feature(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(.blue).frame(width: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}
