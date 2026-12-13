// SPDX-License-Identifier: GPL-2.0-or-later

import CryptoKit
import Foundation

/// One record per VM. System selection never overwrites an instance's data or its snapshots.
public struct OrbitoStore: Sendable {
    public enum Problem: String, LocalizedError {
        case format = "Choose a signed .androvia or .orbito package, or the supported MindTheGapps ZIP."
        case zip = "Invalid or damaged ZIP. Use the original MindTheGapps 17.0.0 arm64 20261127_104311 package."
        case migration = "Copy data from a compatible, powered-off system to an empty instance. Existing data cannot be overwritten."
        case signature = "Invalid signature. Select a package signed with the original Androvia key."
        case boot = "Boot verification failed. Switch to a trusted system or reinstall the official app. Your data is safe."
        case corrupt = "Disk size or SHA-256 mismatch. Transfer the file again."
        case incompatible = "This image is incompatible with the Android 17 kernel, boot partition or data layout."
        case selection = "System selection changed. Reopen Androvia."
        public var errorDescription: String? { Bundle.module.localizedString(forKey: rawValue, value: nil, table: nil) }
    }

    public static let factory = "factory"
    public let root: URL
    public let base: URL
    private let key: Data
    private var files: FileManager { .default }
    private var record: URL { root.appendingPathComponent("selection.json") }

    public init(root: URL, base: URL, key: Data) {
        self.root = root
        self.base = base
        self.key = key
    }

    public struct Selection: Codable, Equatable, Sendable {
        public fileprivate(set) var current = OrbitoStore.factory
        public fileprivate(set) var previous: String?
        public fileprivate(set) var trial: String?
        public fileprivate(set) var started = false
        public var selected: String { trial ?? current }
        public init() {}
    }

    private func valid(_ id: String) -> Bool {
        id == Self.factory || (id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) })
    }

    public func read() throws -> Selection {
        guard files.fileExists(atPath: record.path) else { return Selection() }
        let state = try JSONDecoder().decode(Selection.self, from: Data(contentsOf: record))
        guard [state.current, state.previous, state.trial].compactMap({ $0 }).allSatisfy(valid),
              !state.started || state.trial != nil else { throw Problem.selection }
        return state
    }

    private func save(_ state: Selection) throws {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: record, options: .atomic)
    }

    public func system(_ id: String) -> URL {
        precondition(valid(id))
        return id == Self.factory ? base : root.appendingPathComponent("Systems/" + id)
    }

    public func guest(_ id: String) -> URL {
        precondition(valid(id))
        return root.appendingPathComponent("Instances/" + id)
    }

    public func installed() throws -> [String] {
        let directory = root.appendingPathComponent("Systems")
        guard files.fileExists(atPath: directory.path) else { return [Self.factory] }
        return [Self.factory] + (try files.contentsOfDirectory(atPath: directory.path)).filter {
            $0 != Self.factory && valid($0)
        }.sorted()
    }

    public func select(_ id: String) throws {
        guard valid(id), try installed().contains(id) else { throw Problem.selection }
        var state = try read()
        state.trial = id == state.current ? nil : id
        state.started = false
        try save(state)
    }

    /// Called once when constructing the live process. A visit to Recovery doesn't consume a trial.
    public func open() throws -> Selection {
        for kind in ["Systems", "Instances"] {
            clearStaging(in: root.appendingPathComponent(kind))
        }
        var state = try read()
        if state.started || (state.trial != nil && !files.fileExists(atPath: system(state.selected).path)) {
            state.trial = nil
            state.started = false
            try save(state)
        }
        return state
    }

    private func clearStaging(in directory: URL) {
        for name in (try? files.contentsOfDirectory(atPath: directory.path)) ?? []
        where name.hasPrefix(".stage-") && UUID(uuidString: String(name.dropFirst(7))) != nil {
            try? files.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    public func begin(_ id: String) throws {
        var state = try read()
        guard state.selected == id else { throw Problem.selection }
        if state.trial != nil {
            state.started = true
            try save(state)
        }
    }

    public func completed(_ id: String) throws {
        var state = try read()
        guard state.started, state.trial == id else { return }
        state.previous = state.current
        state.current = id
        state.trial = nil
        state.started = false
        try save(state)
    }

    private struct Layout: Decodable {
        struct Disk: Decodable {
            struct Part: Decodable {
                let name: String
                let sha256: String
            }
            let size_bytes: Int
            let sha256: String
            let partitions: [Part]
        }
        let system_disk: Disk
        let schema_version: Int
    }

    private func checked(_ data: Data, signature: Data) throws -> Layout.Disk {
        let signer = try Curve25519.Signing.PublicKey(rawRepresentation: key)
        guard signer.isValidSignature(signature, for: data) else { throw Problem.signature }
        let original = try Data(contentsOf: base.appendingPathComponent("guest/partition-layout.json"))
        let reference = try JSONDecoder().decode(Layout.self, from: original).system_disk
        let layout = try JSONDecoder().decode(Layout.self, from: data)
        let disk = layout.system_disk
        let old = try JSONSerialization.jsonObject(with: original) as? NSDictionary
        let new = try JSONSerialization.jsonObject(with: data) as? NSDictionary
        guard layout.schema_version == 2, valid(disk.sha256), disk.sha256 != Self.factory,
              (1...8_589_934_592).contains(disk.size_bytes),
              let template = old?["data_disk"] as? NSDictionary, template.isEqual(new?["data_disk"]),
              disk.partitions.map({ $0.name }).sorted() == reference.partitions.map({ $0.name }).sorted()
        else { throw Problem.incompatible }
        for part in reference.partitions where !["product", "system_ext"].contains(part.name) {
            guard disk.partitions.contains(where: { $0.name == part.name && $0.sha256 == part.sha256 })
            else { throw Problem.incompatible }
        }
        return disk
    }

    /// Check the signed metadata against the current app before presenting a stored disk to the runtime.
    public func validate(_ id: String) throws {
        guard valid(id) else { throw Problem.selection }
        guard id != Self.factory else { return }
        let folder = system(id)
        let layout = try Data(contentsOf: folder.appendingPathComponent("guest/partition-layout.json"))
        let signature = try Data(contentsOf: folder.appendingPathComponent("layout.sig"))
        let disk = try checked(layout, signature: signature)
        let image = folder.appendingPathComponent("guest/system.img")
        guard disk.sha256 == id,
              try image.resourceValues(forKeys: [.fileSizeKey]).fileSize == disk.size_bytes else { throw Problem.corrupt }
    }

    /// Check every host launch, including Recovery. The app bundle supplies the trust anchor.
    /// Other signed .orbito releases use their Ed25519 layout without an AVB claim.
    @discardableResult
    public func verifyForBoot(_ id: String) throws -> Bool {
        try validate(id)
        let folder = system(id)
        let layout = try Data(contentsOf: folder.appendingPathComponent("guest/partition-layout.json"))
        let disk: Layout.Disk
        if id == Self.factory {
            disk = try JSONDecoder().decode(Layout.self, from: layout).system_disk
            guard disk.sha256 == BootTrust.factory else { throw Problem.boot }
        } else {
            disk = try checked(layout, signature: Data(contentsOf: folder.appendingPathComponent("layout.sig")))
            guard disk.sha256 == id else { throw Problem.boot }
            let manifest = try Data(contentsOf: folder.appendingPathComponent("release-manifest.json"))
            guard let info = try JSONSerialization.jsonObject(with: manifest) as? [String: Any],
                  info["root"] == nil else { throw Problem.boot }
        }
        let command = try Data(contentsOf: folder.appendingPathComponent("boot/kernel-command-line.txt"))
        guard BootTrust.hex(SHA256.hash(data: command)) == "4204d28f1ef1f71a869830c86f2d0547477e8220e682769f084fa24e31ff85fa"
        else { throw Problem.boot }
        let hasAVB = BootTrust.releases.contains(disk.sha256)
        if hasAVB {
            try BootTrust.authenticate(BootTrust.resource(disk.sha256 + ".vbmeta"),
                                       disk: disk.sha256, size: disk.size_bytes)
        }
        let image = folder.appendingPathComponent("guest/system.img")
        guard try image.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
              try image.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw Problem.boot }
        let file = try FileHandle(forReadingFrom: image)
        defer { try? file.close() }
        var hash = SHA256()
        var count = 0
        while let bytes = try file.read(upToCount: 4 * 1024 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            count += bytes.count
            guard count <= disk.size_bytes else { throw Problem.boot }
            hash.update(data: bytes)
        }
        guard count == disk.size_bytes, BootTrust.hex(hash.finalize()) == disk.sha256 else { throw Problem.boot }
        return hasAVB
    }

    /// The signed layout commits to the full disk. No archive paths, scripts or boot arguments are imported.
    public func install(_ file: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> String {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        func take(_ size: Int) throws -> Data {
            guard let data = try input.read(upToCount: size), data.count == size else { throw Problem.format }
            return data
        }
        let magic = try take(8)
        if magic.starts(with: [0x50, 0x4b, 0x03, 0x04]) {
            let recipe = try OrbitoRecipe(base: base)
            try recipe.verify(input, progress: progress)
            return try publish(header: recipe.header, progress: { progress(0.2 + $0 * 0.8) }) { emit in
                try recipe.assemble(input, emit: emit)
            }
        }
        guard magic == Data("ORBITO01".utf8) else { throw Problem.format }
        let length = try take(4)
        let count = length.reduce(0) { ($0 << 8) | Int($1) }
        guard (1...65536).contains(count) else { throw Problem.format }
        return try publish(header: magic + length + take(count + 64), progress: progress) { emit in
            while let chunk = try input.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
                try emit(chunk)
            }
        }
    }

    private func publish(header: Data, progress: @escaping (Double) -> Void,
                         stream: (_ emit: (Data) throws -> Void) throws -> Void) throws -> String {
        guard header.count > 76, header.count <= 65536 + 76, header.prefix(8) == Data("ORBITO01".utf8),
              header[8..<12].reduce(0, { ($0 << 8) | Int($1) }) == header.count - 76 else { throw Problem.format }
        let signature = header.subdata(in: 12..<76)
        let layout = header.subdata(in: 76..<header.count)
        let disk = try checked(layout, signature: signature)
        let dest = system(disk.sha256)
        let stage = dest.deletingLastPathComponent().appendingPathComponent(".stage-" + UUID().uuidString)
        let folder = stage.appendingPathComponent("guest")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: stage) }
        let image = folder.appendingPathComponent("system.img")
        try Data().write(to: image)
        let output = try FileHandle(forWritingTo: image)
        var sha = SHA256()
        var copied = 0
        try stream { chunk in
            try Task.checkCancellation()
            guard chunk.count <= disk.size_bytes - copied else { throw Problem.corrupt }
            try output.write(contentsOf: chunk)
            sha.update(data: chunk)
            copied += chunk.count
            progress(Double(copied) / Double(disk.size_bytes))
        }
        try output.synchronize()
        try output.close()
        guard copied == disk.size_bytes,
              sha.finalize().map({ String(format: "%02x", $0) }).joined() == disk.sha256
        else { throw Problem.corrupt }
        try layout.write(to: folder.appendingPathComponent("partition-layout.json"))
        try signature.write(to: stage.appendingPathComponent("layout.sig"))
        try files.copyItem(at: base.appendingPathComponent("boot"), to: stage.appendingPathComponent("boot"))
        let original = try Data(contentsOf: base.appendingPathComponent("release-manifest.json"))
        guard var info = try JSONSerialization.jsonObject(with: original) as? [String: Any] else { throw Problem.format }
        info["root"] = nil
        info["acceptance"] = "orbito-local"
        info["release_id"] = "orbito-" + String(disk.sha256.prefix(16))
        info["directory_name"] = disk.sha256
        info["inventory"] = nil
        info["producer"] = nil
        try JSONSerialization.data(withJSONObject: info, options: .sortedKeys)
            .write(to: stage.appendingPathComponent("release-manifest.json"))
        try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: image.path)
        if files.fileExists(atPath: dest.path) {
            try validate(disk.sha256)
        } else {
            try files.moveItem(at: stage, to: dest)
        }
        return disk.sha256
    }
}
