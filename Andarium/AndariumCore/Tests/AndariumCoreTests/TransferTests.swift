// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Testing
import Synchronization
@testable import AndariumCore

struct TransferTests {
    @Test func limitsAndRecovery() {
        var w = RangeWindow(100)
        #expect(w.width == 1)
        w.completed(retried: false)
        #expect(w.width == 4)
        for _ in 0..<64 { w.completed(retried: false) }
        #expect(w.width == 64)
        w.completed(retried: true)
        #expect(w.width == 32)
        w.completed(retried: false)
        #expect(w.width == 33)
        var single = RangeWindow(-1)
        single.completed(retried: true)
        #expect(single.width == 1)
        var slow = RangeWindow(16)
        slow.completed(retried: true)
        #expect(slow.width == 2)
    }

    @Test func networkCounters() {
        let meter = DownloadMeter()
        meter.start()
        meter.record(1, total: 80)
        meter.record(1, total: 79)
        meter.record(2, total: 100)
        meter.record(1, total: 90)
        #expect(meter.sample.bytes == 190)
        #expect(meter.sample.active == 1)
        meter.finish()
        #expect(meter.sample.active == 0)
        #expect(OrbitoDownload.isTLS(URLError(.serverCertificateUntrusted)))
        #expect(!OrbitoDownload.isTLS(URLError(.timedOut)))
    }

    @Test func onlineAssembly() async throws {
        guard let path = ProcessInfo.processInfo.environment["ANDROVIA_TRANSFER_TEST"] else { return }
        let repo = URL(fileURLWithPath: path)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = try Data(contentsOf: repo.appendingPathComponent("Andarium/Andarium/Shared/AndroviaKey.bin"))
        let store = OrbitoStore(root: folder, base: repo.appendingPathComponent(".build/andarium-system"), key: key)
        let meter = DownloadMeter()
        let verified = Mutex<Double>(0)
        let download = OrbitoDownload(url: OrbitoDownload.play, concurrency: 64, meter: meter) { fraction in
            verified.withLock { $0 = fraction }
        }
        let operation = Task { try await download.install(OrbitoDownload.play, into: store) }
        defer { operation.cancel() }
        if ProcessInfo.processInfo.environment["ANDROVIA_SAMPLE_ONLY"] == "1" {
            var parallel = false
            let deadline = ContinuousClock.now + .seconds(95)
            while ContinuousClock.now < deadline {
                parallel = parallel || meter.sample.active > 1
                if parallel && verified.withLock({ $0 > 0 }) { break }
                try await Task.sleep(for: .milliseconds(200))
            }
            operation.cancel()
            _ = await operation.result
            #expect(parallel)
            #expect(verified.withLock { $0 > 0 })
            #expect(meter.sample.bytes >= 8 * 1024 * 1024)
            #expect(meter.sample.active == 0)
            #expect(OrbitoDownload.canResume(store))
            return
        }
        let id = try await operation.value
        #expect(meter.sample.bytes >= 544284491)
        #expect(meter.sample.active == 0)
        #expect(try store.verifyForBoot(id))
        #expect(!OrbitoDownload.canResume(store))
    }
}
