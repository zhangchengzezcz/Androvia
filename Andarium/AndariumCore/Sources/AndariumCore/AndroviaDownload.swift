// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import CryptoKit

public final class OrbitoDownload: NSObject, URLSessionDownloadDelegate {
    public static let play = URL(string: "https://github.com/MindTheGapps/17.0.0-arm64/releases/download/MindTheGapps-17.0.0-arm64-20261127_104311/MindTheGapps-17.0.0-arm64-20261127_104311.zip")!
    private let progress: @Sendable (Double) -> Void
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

    public init(url: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
        limit = url == Self.play ? 544284491 : 8_590_000_000
    }

    public func install(_ url: URL, into store: OrbitoStore) async throws -> String {
        guard Self.allowed(url) else { throw URLError(.unsupportedURL) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = url == Self.play ? 75 : 3600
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
        progress(0.6 * Double(all.count - ranges.count) / Double(all.count))
        try await withThrowingTaskGroup(of: (Int64, Data).self) { group in
            var queued = 0
            var completed = 0
            while queued < ranges.count || !group.isEmpty {
                while queued < min(ranges.count, completed + 4) {
                    let range = ranges[queued]
                    let digest = chunks[Int(range.lowerBound) / Self.step]
                    group.addTask { [self] in
                        (range.lowerBound, try await part(range, digest: digest, using: session))
                    }
                    queued += 1
                }
                if let (offset, chunk) = try await group.next() {
                    try Task.checkCancellation()
                    try output.seek(toOffset: UInt64(offset))
                    try output.write(contentsOf: chunk)
                    completed += 1
                    progress(0.6 * Double(all.count - ranges.count + completed) / Double(all.count))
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

    private func part(_ range: Range<Int64>, digest: String, using session: URLSession) async throws -> Data {
        let span = "\(range.lowerBound)-\(range.upperBound - 1)"
        var request = URLRequest(url: Self.play)
        request.setValue("bytes=" + span, forHTTPHeaderField: "Range")
        for attempt in 0...3 {
            try Task.checkCancellation()
            do {
                let (url, response) = try await session.download(for: request)
                defer { try? FileManager.default.removeItem(at: url) }
                guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                      http.value(forHTTPHeaderField: "Content-Range") == "bytes " + span + "/" + String(limit),
                      try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == range.count else {
                    throw URLError(.badServerResponse)
                }
                let chunk = try Data(contentsOf: url, options: .mappedIfSafe)
                guard Self.digest(chunk) == digest else { throw OrbitoStore.Problem.zip }
                return chunk
            } catch {
                if attempt == 3 { throw error }
                try await Task.sleep(for: .seconds(1 << attempt))
            }
        }
        throw URLError(.cannotLoadFromNetwork)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(Self.allowed) == true ? request : nil)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                           totalBytesWritten total: Int64, totalBytesExpectedToWrite expected: Int64) {
        if downloadTask.originalRequest?.url == Self.play {
            if expected > Self.step || total > Self.step { downloadTask.cancel() }
            return
        }
        if expected > limit || total > limit { downloadTask.cancel(); return }
        progress(min(0.6, 0.6 * Double(total) / Double(expected > 0 ? expected : limit)))
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
