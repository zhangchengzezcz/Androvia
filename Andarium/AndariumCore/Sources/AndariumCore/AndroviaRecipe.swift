// SPDX-License-Identifier: GPL-2.0-or-later

import Compression
import CryptoKit
import Foundation

/// A trusted, app-bundled map of flat EROFS extents. No paths or instructions from the ZIP are interpreted.
struct OrbitoRecipe {
    private struct Recipe: Decodable {
        struct Extent: Decodable {
            enum Source: String, Decodable { case base, template, zip }
            let source: Source
            let offset, size, compressed: Int
        }
        let chunks: [String]
        let header: Data
        let digest: String
        let length: Int
        let plan: [Extent]
    }

    private let recipe: Recipe
    private let base: URL
    private let folder: URL
    var chunks: [String] { recipe.chunks }
    var header: Data { recipe.header }

    init(base: URL) throws {
        self.base = base
        folder = base.deletingLastPathComponent().appendingPathComponent("androvia-recipe")
        recipe = try JSONDecoder().decode(Recipe.self, from: Data(contentsOf: folder.appendingPathComponent("recipe.json")))
    }

    func verify(_ zip: FileHandle, progress: (Double) -> Void) throws {
        guard try zip.seekToEnd() == recipe.length else { throw OrbitoStore.Problem.zip }
        try zip.seek(toOffset: 0)
        var sha = SHA256()
        var count = 0
        while let chunk = try zip.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            sha.update(data: chunk)
            count += chunk.count
            progress(0.2 * Double(count) / Double(recipe.length))
        }
        guard sha.finalize().map({ String(format: "%02x", $0) }).joined() == recipe.digest else {
            throw OrbitoStore.Problem.zip
        }
    }

    func assemble(_ zip: FileHandle, emit: (Data) throws -> Void) throws {
        let system = try FileHandle(forReadingFrom: base.appendingPathComponent("guest/system.img"))
        defer { try? system.close() }
        let blocks = try FileHandle(forReadingFrom: folder.appendingPathComponent("blocks.bin"))
        defer { try? blocks.close() }
        for extent in recipe.plan {
            try Task.checkCancellation()
            let source = switch extent.source {
            case .base: system
            case .template: blocks
            case .zip: zip
            }
            guard extent.offset >= 0, extent.size > 0 else { throw OrbitoStore.Problem.corrupt }
            try source.seek(toOffset: UInt64(extent.offset))
            var remaining = extent.size
            let chunk = 1024 * 1024
            if extent.source == .zip {
                var available = extent.compressed
                let filter = try InputFilter<Data>(.decompress, using: .zlib, bufferCapacity: chunk) { requested in
                    guard available > 0 else { return nil }
                    guard let data = try zip.read(upToCount: min(available, requested)), !data.isEmpty else {
                        throw OrbitoStore.Problem.zip
                    }
                    available -= data.count
                    return data
                }
                while let data = try filter.readData(ofLength: chunk), !data.isEmpty {
                    guard data.count <= remaining else { throw OrbitoStore.Problem.zip }
                    try emit(data)
                    remaining -= data.count
                }
                guard remaining == 0, available == 0 else { throw OrbitoStore.Problem.zip }
            } else {
                while remaining > 0 {
                    guard let data = try source.read(upToCount: min(remaining, chunk)), !data.isEmpty else {
                        throw OrbitoStore.Problem.corrupt
                    }
                    try emit(data)
                    remaining -= data.count
                }
            }
        }
    }
}
