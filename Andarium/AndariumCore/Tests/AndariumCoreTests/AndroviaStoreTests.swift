// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import CryptoKit
import Testing
@testable import AndariumCore

struct OrbitoStoreTests {
    @Test func installAndTrial() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = FileManager.default
        defer { try? files.removeItem(at: temp) }
        let base = temp.appendingPathComponent("base")
        let key = Curve25519.Signing.PrivateKey()
        let store = OrbitoStore(root: temp.appendingPathComponent("vm"), base: base, key: key.publicKey.rawRepresentation)
        for dir in ["guest", "boot"] {
            try files.createDirectory(at: base.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        let data = Data("android-disk".utf8)
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let parts = ["init_boot", "recovery", "system", "system_ext", "product", "vendor", "odm"]
        func layout(_ version: Int) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "schema_version": 2, "data_disk": ["layout_version": version],
                "system_disk": ["size_bytes": data.count, "sha256": id,
                                "partitions": parts.map { ["name": $0, "sha256": id] }]
            ] as [String: Any])
        }
        try layout(1).write(to: base.appendingPathComponent("guest/partition-layout.json"))
        try Data("{}".utf8).write(to: base.appendingPathComponent("release-manifest.json"))
        let package = temp.appendingPathComponent("test.orbito")
        func make(_ version: Int = 1) throws -> Data {
            let json = try layout(version)
            var size = UInt32(json.count).bigEndian
            let header = Data("ORBITO01".utf8) + withUnsafeBytes(of: &size) { Data($0) }
            return try header + key.signature(for: json) + json + data
        }
        let blob = try make()
        var badSignature = blob
        badSignature[12] ^= 1
        var corrupt = blob
        corrupt[blob.count-1] ^= 1
        for invalid in [badSignature, corrupt, blob.dropLast(), blob + Data([1]), try make(2), Data("PK".utf8)] {
            try invalid.write(to: package)
            #expect(throws: (any Error).self) { try store.install(package) }
            #expect(try store.installed() == [OrbitoStore.factory])
        }
        try blob.write(to: package)
        #expect(try store.install(package) == id)
        try store.validate(id)
        #expect(try store.install(package) == id)
        #expect(try store.read().current == OrbitoStore.factory)
        #expect(store.guest(id) != store.guest(OrbitoStore.factory))
        try store.select(id)
        #expect(try store.open().trial == id)
        #expect(try store.open().trial == id)
        try store.begin(id)
        #expect(try store.open().selected == OrbitoStore.factory)
        try store.select(id)
        try store.begin(id)
        try store.completed(id)
        #expect(try store.open().current == id)
        #expect(try store.read().previous == OrbitoStore.factory)
        try store.select(OrbitoStore.factory)
        try store.begin(OrbitoStore.factory)
        try store.completed(OrbitoStore.factory)
        #expect(try store.open().current == OrbitoStore.factory)
        #expect(try store.read().previous == id)
        #expect(throws: OrbitoStore.Problem.selection) { try store.select("../other") }
    }

    @Test func downloadURLs() throws {
        #expect(OrbitoDownload.allowed(OrbitoDownload.play))
        for text in ["http://example.com", "file:///test", "https://x:y@example.org/test", "https:///test"] {
            #expect(!OrbitoDownload.allowed(try #require(URL(string: text))))
        }
    }

    @Test func signedBootMetadata() throws {
        let id = BootTrust.factory
        let original = try BootTrust.resource(id + ".vbmeta")
        try BootTrust.authenticate(original, disk: id, size: 1098817536)
        for offset in [0, 120, 256, 291, 850, 975, 1032] {
            var damaged = original
            damaged[offset] ^= 1
            #expect(throws: OrbitoStore.Problem.boot) {
                try BootTrust.authenticate(damaged, disk: id, size: 1098817536)
            }
        }
        #expect(throws: OrbitoStore.Problem.boot) {
            try BootTrust.authenticate(original, disk: id, size: 1)
        }
    }

    @Test func localImage() async throws {
        guard let path = ProcessInfo.processInfo.environment["ORBITO_LOCAL_TEST"] else { return }
        let repo = URL(fileURLWithPath: path)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let base = repo.appendingPathComponent(".build/andarium-system")
        let key = try Data(contentsOf: repo.appendingPathComponent("Andarium/Andarium/Shared/AndroviaKey.bin"))
        let store = OrbitoStore(root: temp, base: base, key: key)
        let id = try store.install(repo.appendingPathComponent("Androvia-Android17-Play.androvia"))
        try store.select(id)
        let system = store.system(try store.open().selected)
        let manifest = try Data(contentsOf: system.appendingPathComponent("release-manifest.json"))
        let layout = try Data(contentsOf: system.appendingPathComponent("guest/partition-layout.json"))
        let identity = try ReleaseIdentity(manifest: manifest, layout: layout)
        #expect(identity.systemDiskSHA256 == id)
        #expect(try SystemInfo(manifest: manifest, appVersion: "test").version == "17")
        let storage = TwoDiskStorage(locations: GuestLocations(directory: store.guest(id)),
                                     release: identity, releaseDirectory: system)
        let host = HostDevice(name: "iPhone", processorCount: 6, memory: MemoryPolicy(maximumsMiB: [4096]),
                              freeStorageBytes: 40_000_000_000)
        let guest = try await storage.create(Guest.fresh(on: host))
        try await storage.prepareStart(guest)
        #expect(try storage.load() != nil)
        #expect(!FileManager.default.fileExists(atPath: store.guest(OrbitoStore.factory).path))
        let zip = repo.appendingPathComponent(".build/MindTheGapps.zip")
        let target = try store.install(zip)
        #expect(target == "b3154c328399ed4375816f02be610248d0ffeffac762c00db3283ee83c900d5d")
        try store.validate(target)
        for release in [OrbitoStore.factory, id, target] {
            #expect(try store.verifyForBoot(release))
        }
        if let mode = ProcessInfo.processInfo.environment["ORBITO_DOWNLOAD_TEST"] {
            if mode == "resume" {
                let part = store.root.appendingPathComponent(".play-20261127.partial")
                try FileManager.default.copyItem(at: zip, to: part)
                let handle = try FileHandle(forWritingTo: part)
                try handle.seek(toOffset: 32 * 1024 * 1024)
                try handle.write(contentsOf: Data([0x80, 0x80, 0x80]))
                try handle.truncate(atOffset: 528_000_000)
                try handle.close()
            }
            let download = OrbitoDownload(url: OrbitoDownload.play) { _ in }
            let online = try await download.install(OrbitoDownload.play, into: store)
            #expect(online == target)
        }
        try store.begin(id)
        try store.completed(id)
        let source = InstanceFiles(directory: store.guest(id))
        try Data("test-data".utf8).write(to: source.data)
        #expect(throws: OrbitoStore.Problem.migration) { try store.cloneData(from: id, to: target) }
        try source.complete(release: identity)
        try Data("test-identity".utf8).write(to: source.identity)
        try store.cloneData(from: id, to: target)
        let clone = InstanceFiles(directory: store.guest(target))
        #expect(try clone.readState()?.systemDiskSHA256 == target)
        #expect(try source.readState()?.systemDiskSHA256 == id)
        #expect(try Data(contentsOf: clone.identity) == Data(contentsOf: source.identity))
        #expect(throws: OrbitoStore.Problem.migration) { try store.cloneData(from: id, to: target) }
        try store.select(target)
        try store.begin(target)
        #expect(try store.open().selected == id)
        // Only mutate the disposable copy, never the user's image.
        let folder = store.system(target)
        let command = folder.appendingPathComponent("boot/kernel-command-line.txt")
        let original = try Data(contentsOf: command)
        try Data("changed".utf8).write(to: command, options: .atomic)
        #expect(throws: OrbitoStore.Problem.boot) { try store.verifyForBoot(target) }
        try original.write(to: command, options: .atomic)
        let image = folder.appendingPathComponent("guest/system.img")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: image.path)
        let handle = try FileHandle(forUpdating: image)
        let byte = try #require(handle.read(upToCount: 1)?.first)
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: Data([byte ^ 1]))
        try handle.close()
        try store.validate(target)
        #expect(throws: OrbitoStore.Problem.boot) { try store.verifyForBoot(target) }
        let bad = temp.appendingPathComponent("bad.zip")
        try Data([80, 75, 3, 4, 0, 1, 2, 3]).write(to: bad)
        #expect(throws: OrbitoStore.Problem.zip) { try store.install(bad) }
    }
}
