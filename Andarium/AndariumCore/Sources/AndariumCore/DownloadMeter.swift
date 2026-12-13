// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Synchronization

/// Keeps network traffic (including retries) separate from verified disk progress.
public final class DownloadMeter: Sendable {
    public struct Sample: Sendable {
        public var bytes: Int64 = 0
        public var active = 0
        public var proxy = false
        public init() {}
    }
    private struct State {
        var sample = Sample()
        var counts: [Int: Int64] = [:]
        var asset: URL?
    }
    private let state = Mutex(State())
    public init() {}
    public var sample: Sample { state.withLock { $0.sample } }
    func start() { state.withLock { $0.sample.active += 1 } }
    func finish() { state.withLock { $0.sample.active -= 1 } }
    func record(_ task: Int, total: Int64) {
        state.withLock { s in
            let old = s.counts[task] ?? 0
            if total > old {
                s.sample.bytes += total - old
                s.counts[task] = total
            }
        }
    }
    func proxyUsed() { state.withLock { $0.sample.proxy = true } }
    var asset: URL? {
        get { state.withLock { $0.asset } }
        set { state.withLock { $0.asset = newValue } }
    }
}

struct RangeWindow {
    let maximum: Int
    private(set) var width: Int
    init(_ requested: Int) {
        maximum = min(64, max(1, requested))
        width = 1
    }
    mutating func completed(retried: Bool) {
        width = min(maximum, retried ? max(2, width / 2) : max(4, width + 1))
    }
}
