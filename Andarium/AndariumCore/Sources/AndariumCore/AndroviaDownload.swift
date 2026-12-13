// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import CryptoKit

public final class OrbitoDownload: NSObject, URLSessionDownloadDelegate {
    public static let play = URL(string: "https://github.com/MindTheGapps/17.0.0-arm64/releases/download/MindTheGapps-17.0.0-arm64-20261127_104311/MindTheGapps-17.0.0-arm64-20261127_104311.zip")!
    private let progress: @Sendable (Double) -> Void
    private let meter: DownloadMeter
    private let concurrency: Int
    private let limit: Int64
    private static let step = 8 * 1024 * 1024

    private static func partial(_ store: OrbitoStore) -> URL {
        store.root.appendingPathComponent(".play-20261127.partial")
    }

    public static func canResume(_ store: OrbitoStore) -> Bool {
        FileManager.default.fileExists(atPath: partial(store).path)
    }

    public static func discardPartial(_ store: OrbitoStore) throws {
        try FileManager.default.removeItem(at: partial(store))
    }

    public static func allowed(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    public init(url: URL, concurrency: Int = 16, meter: DownloadMeter = DownloadMeter(),
                progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
        self.meter = meter
        self.concurrency = RangeWindow(concurrency).maximum
        limit = url == Self.play ? 544284491 : 8_590_000_000
    }

    public func install(_ url: URL, into store: OrbitoStore) async throws -> String {
        guard Self.allowed(url) else { throw URLError(.unsupportedURL) }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = concurrency
        config.timeoutIntervalForResource = url == Self.play ? 300 : 3600
        config.timeoutIntervalForRequest = 30
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        if url == Self.play {
            return try await installPlay(using: session, into: store)
        }
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let final = response.url, Self.allowed(final),
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { throw URLError(.badServerResponse) }
        return try store.install(file) { [progress] in progress(0.6 + 0.4 * $0) }
    }

    // GitHub release assets support byte ranges. Retry a lost range rather than discarding a large transfer.
    private func installPlay(using session: URLSession, into store: OrbitoStore) async throws -> String {
        let file = Self.partial(store)
        let files = FileManager.default
        try files.createDirectory(at: store.root, withIntermediateDirectories: true)
        if !files.fileExists(atPath: file.path) { try Data().write(to: file) }
        var location = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? location.setResourceValues(values)
        let output = try FileHandle(forUpdating: file)
        defer { try? output.close() }
        let chunks = try OrbitoRecipe(base: store.base).chunks
        let all = stride(from: Int64(0), to: limit, by: Self.step).map { $0..<min(limit, $0 + Int64(Self.step)) }
        guard chunks.count == all.count else { throw OrbitoStore.Problem.zip }
        var ranges: [Range<Int64>] = []
        for (index, range) in all.enumerated() {
            try Task.checkCancellation()
            try output.seek(toOffset: UInt64(range.lowerBound))
            if let data = try output.read(upToCount: range.count),
               data.count == range.count, Self.digest(data) == chunks[index] { continue }
            ranges.append(range)
        }
        var verified = limit - ranges.reduce(Int64(0)) { $0 + Int64($1.count) }
        progress(0.6 * Double(verified) / Double(limit))
        // Schedule network slices independently so one slow connection cannot
        // block the whole window. Only complete recipe blocks are resumable.
        var remaining = all.map(\.count)
        let slices = ranges.flatMap { block in
            stride(from: block.lowerBound, to: block.upperBound, by: 2 * 1024 * 1024).map {
                $0..<min(block.upperBound, $0 + 2 * 1024 * 1024)
            }
        }
        var window = RangeWindow(concurrency)
        try await withThrowingTaskGroup(of: (Int, Bool).self) { group in
            var queued = 0
            var active = 0
            while queued < slices.count || active > 0 {
                while queued < slices.count, active < window.width {
                    try Task.checkCancellation()
                    let index = queued
                    let range = slices[index]
                    group.addTask { [self] in
                        let retry = try await part(range, using: session, file: file)
                        return (index, retry)
                    }
                    queued += 1
                    active += 1
                }
                if let (index, retried) = try await group.next() {
                    active -= 1
                    window.completed(retried: retried)
                    let slice = slices[index]
                    let block = Int(slice.lowerBound) / Self.step
                    remaining[block] -= slice.count
                    guard remaining[block] == 0 else { continue }
                    let range = all[block]
                    try output.seek(toOffset: UInt64(range.lowerBound))
                    guard let data = try output.read(upToCount: range.count),
                          Self.digest(data) == chunks[block] else { throw OrbitoStore.Problem.zip }
                    verified += Int64(range.count)
                    progress(0.6 * Double(verified) / Double(limit))
                }
            }
        }
        try output.truncate(atOffset: UInt64(limit))
        try output.close()
        try Task.checkCancellation()
        let id = try store.install(file) { [progress] in progress(0.6 + 0.4 * $0) }
        try? files.removeItem(at: file)
        return id
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func part(_ range: Range<Int64>, using session: URLSession, file: URL) async throws -> Bool {
        // Keep short requests independently retryable. The recipe still authenticates
        // the entire block before we count it as progress or resume from it.
        let writer = try FileHandle(forUpdating: file)
        defer { try? writer.close() }
        try writer.seek(toOffset: UInt64(range.lowerBound))
        var cursor = range.lowerBound
        var retries = 0
        var size: Int64 = 2 * 1024 * 1024
        while cursor < range.upperBound {
            try Task.checkCancellation()
            let end = min(cursor + size, range.upperBound)
            do {
                let data = try await fetch(cursor..<end, using: session)
                try Task.checkCancellation()
                try writer.write(contentsOf: data)
                cursor = end
            } catch {
                try Task.checkCancellation()
                guard retries < 6, let failure = error as? URLError,
                      !Self.isTLS(error), failure.code != .cancelled else { throw error }
                if failure.code == .badServerResponse { meter.asset = nil }
                size = max(512 * 1024, size / 2)
                retries += 1
                try await Task.sleep(for: .seconds(min(8, 1 << (retries - 1))))
            }
        }
        return retries != 0
    }

    private func fetch(_ range: Range<Int64>, using session: URLSession) async throws -> Data {
        let span = "\(range.lowerBound)-\(range.upperBound - 1)"
        var request = URLRequest(url: meter.asset ?? Self.play)
        request.setValue("bytes=" + span, forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        meter.start()
        defer { meter.finish() }
        let (url, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 206,
              http.value(forHTTPHeaderField: "Content-Range") == "bytes " + span + "/" + String(limit),
              try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == range.count else {
            throw URLError(.badServerResponse)
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url, Self.allowed(url) else { completionHandler(nil); return }
        var next = request
        if let range = task.originalRequest?.value(forHTTPHeaderField: "Range") {
            next.setValue(range, forHTTPHeaderField: "Range")
            next.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            if url.host == "release-assets.githubusercontent.com" { meter.asset = url }
        }
        completionHandler(next)
    }

    public static func isTLS(_ error: Error) -> Bool {
        guard let url = error as? URLError else { return false }
        return (-1206 ... -1200).contains(url.errorCode)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        if metrics.transactionMetrics.contains(where: { $0.isProxyConnection }) { meter.proxyUsed() }
        meter.record(task.taskIdentifier, total: task.countOfBytesReceived)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                           totalBytesWritten total: Int64, totalBytesExpectedToWrite expected: Int64) {
        meter.record(downloadTask.taskIdentifier, total: total)
        if downloadTask.originalRequest?.value(forHTTPHeaderField: "Range") != nil {
            if expected > Self.step || total > Self.step { downloadTask.cancel() }
            return
        }
        if expected > limit || total > limit { downloadTask.cancel(); return }
        progress(min(0.6, 0.6 * Double(total) / Double(expected > 0 ? expected : limit)))
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
