// SPDX-License-Identifier: GPL-2.0-or-later
import AndariumCore
import SwiftUI
import Charts

struct AndroidGlassMark: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 320, y: size.height / 200)
            var head = Path()
            head.move(to: CGPoint(x: 2, y: 190))
            head.addCurve(to: CGPoint(x: 318, y: 190), control1: CGPoint(x: 8, y: -12), control2: CGPoint(x: 312, y: -12))
            head.closeSubpath()
            var antenna = Path()
            for sign in [-1, 1] {
                antenna.move(to: CGPoint(x: 160 + sign * 90, y: 78))
                antenna.addLine(to: CGPoint(x: 160 + sign * 130, y: 12))
                head.addEllipse(in: CGRect(x: 144 + sign * 74, y: 120, width: 32, height: 32))
            }
            let ink = GraphicsContext.Shading.color(scheme == .dark ? .mint : Color(red: 0, green: 0.48, blue: 0.29))
            context.stroke(antenna, with: ink, style: StrokeStyle(lineWidth: 20, lineCap: .round))
            context.fill(head, with: ink, style: FillStyle(eoFill: true))
        }
        .frame(width: 46, height: 29)
        .frame(width: 64, height: 64)
        .glassEffect(.regular.tint(.mint.opacity(0.12)), in: .rect(cornerRadius: 16))
        .accessibilityHidden(true)
    }
}

struct TransferView: View {
    let meter: DownloadMeter
    @State private var speeds = [Double]()
    @State private var sample = DownloadMeter.Sample()
    @State private var tunnel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text((speeds.last ?? 0) / 1_000_000, format: .number.precision(.fractionLength(1)))
                    .font(.title2.bold()).monospacedDigit()
                Text("MB/s").foregroundStyle(.secondary)
                Spacer()
                Label("\(sample.active)", systemImage: "arrow.down.circle")
                    .monospacedDigit().accessibilityLabel("Active transfers: \(sample.active)")
            }
            Chart(speeds.indices, id: \.self) { index in
                AreaMark(x: .value("Time", index), y: .value("Speed", speeds[index]))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", index), y: .value("Speed", speeds[index]))
                    .interpolationMethod(.monotone).foregroundStyle(Color.accentColor)
            }
            .chartXScale(domain: 0...59).chartYScale(domain: 0...max(1, speeds.max() ?? 0))
            .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 72).accessibilityHidden(true)
            Group {
                if sample.proxy { Label("System proxy in use", systemImage: "network") }
                else if tunnel { Label("Tunnel detected · System routing", systemImage: "network") }
                else { Label("System routing", systemImage: "network") }
            }.font(.footnote).foregroundStyle(.secondary)
        }
        .task {
            var time = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { break }
                let now = ProcessInfo.processInfo.systemUptime
                let next = meter.sample
                speeds.append(Double(next.bytes - sample.bytes) / max(0.01, now - time))
                if speeds.count > 60 { speeds.removeFirst() }
                sample = next
                time = now
                tunnel = !TunnelInterface.active.isEmpty
            }
        }
    }
}

enum TunnelInterface {
    static var peer: String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(first) }
        let names = active
        var peers = Set<String>()
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let info = ptr.pointee
            guard names.contains(String(cString: info.ifa_name)),
                  let remote = info.ifa_dstaddr, remote.pointee.sa_family == sa_family_t(AF_INET),
                  let local = info.ifa_addr, local.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            func ip(_ p: UnsafeMutablePointer<sockaddr>) -> String? {
                var address = p.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var value = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                guard inet_ntop(AF_INET, &address, &value, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
                return String(decoding: value.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
            if let address = ip(remote), let own = ip(local), address != own { peers.insert(address) }
        }
        return peers.count == 1 ? peers.first : nil
    }
    static var active: [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var names = Set<String>()
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let info = ptr.pointee
            guard info.ifa_flags & UInt32(IFF_UP) != 0, info.ifa_addr?.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let name = String(cString: info.ifa_name)
            if name.hasPrefix("utun") || name.hasPrefix("ipsec") { names.insert(name) }
        }
        return names.sorted()
    }
}
