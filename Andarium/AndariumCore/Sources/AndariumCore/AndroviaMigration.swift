// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

extension OrbitoStore {
    private func release(_ id: String) throws -> ReleaseIdentity {
        try validate(id)
        let folder = system(id)
        return try ReleaseIdentity(
            manifest: Data(contentsOf: folder.appendingPathComponent("release-manifest.json")),
            layout: Data(contentsOf: folder.appendingPathComponent("guest/partition-layout.json")))
    }

    /// Only for a powered-off instance and another variant of the very same Android build.
    /// Rebind the new copy only. The ordinary upgrade and downgrade rules remain in force.
    public func cloneData(from id: String, to target: String) throws {
        let state = try read()
        guard state.current == id, state.trial == nil, target != id, try installed().contains(target),
              !FileManager.default.fileExists(atPath: guest(target).path) else { throw Problem.migration }
        let old = try release(id)
        let new = try release(target)
        let source = InstanceFiles(directory: guest(id))
        let settings = GuestLocations(directory: guest(id)).settings
        guard old.buildNumber == new.buildNumber, old.buildFingerprint == new.buildFingerprint,
              old.dataLayout == new.dataLayout, !old.isUnsignedProof, !new.isUnsignedProof,
              !source.firstBootPending, try source.decide(for: old).action == .boot,
              var record = try source.readState(), record.pendingUpdate == nil,
              record.lastCompleted?.releaseID == old.releaseID, record.dataLayout == old.dataLayout,
              record.buildFingerprint == old.buildFingerprint, record.buildNumber == old.buildNumber,
              record.systemDiskSHA256 == old.systemDiskSHA256, !record.isUnsignedProof else {
            throw Problem.migration
        }
        _ = try JSONDecoder().decode(Guest.self, from: Data(contentsOf: settings))
        let staging = guest(target).deletingLastPathComponent().appendingPathComponent(".stage-" + UUID().uuidString)
        let files = FileManager.default
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        var inputs = [source.data, settings, source.identity]
        if files.fileExists(atPath: source.bluetooth.path) { inputs.append(source.bluetooth) }
        for file in inputs {
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw Problem.migration
            }
            try CloneFile.clone(file, to: staging.appendingPathComponent(file.lastPathComponent))
        }
        let copy = InstanceFiles(directory: staging)
        record.releaseID = new.releaseID
        record.systemDiskSHA256 = new.systemDiskSHA256
        record.lastCompleted = nil
        try copy.write(record)
        try Data().write(to: copy.firstBoot)
        guard try copy.decide(for: new).action == .boot, try read() == state else { throw Problem.migration }
        try files.moveItem(at: staging, to: guest(target))
    }
}
