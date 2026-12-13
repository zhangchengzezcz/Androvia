// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import CryptoKit
import Security

/// Host verification of one specific avbtool 1.3 profile, not a general AVB parser.
/// Each descriptor covers the entire packed GPT as one logical image.
enum BootTrust {
    static let factory = "e3ebe5bb47f59e14d8d46dc11cf9b22df1a947e38366d9d6c173ca407413344c"
    static let releases: Set<String> = [
        factory,
        "3e2d5cb238a8b89a759262ac8eae5760a50a04c11aaadf51228b7ececc5999cd",
        "b3154c328399ed4375816f02be610248d0ffeffac762c00db3283ee83c900d5d"
    ]

    static func resource(_ file: String) throws -> Data {
        guard let url = Bundle.module.resourceURL else { throw OrbitoStore.Problem.boot }
        return try Data(contentsOf: url.appendingPathComponent("BootTrust/" + file))
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func authenticate(_ blob: Data, disk: String, size: Int) throws {
        // AVB header, auth block (SHA256 + RSA4096 + padding), auxiliary block.
        guard blob.count == 2048, blob.startIndex == 0, size > 0 else { throw OrbitoStore.Problem.boot }
        func number(_ start: Int, _ length: Int = 8) -> UInt64 {
            blob[start..<(start + length)].reduce(0) { $0 << 8 | UInt64($1) }
        }
        let auxiliary = 832
        let der = try resource("public.der")
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
        let signed = blob.prefix(256) + blob.suffix(from: auxiliary)
        guard hex(SHA256.hash(data: der)) == "5051402d7838d6bf009ffacdf7cd075aaf337999e259e533bf719f3dcfcff018",
              let key = SecKeyCreateWithData(der as CFData, attributes, nil),
              blob[256..<288].elementsEqual(SHA256.hash(data: signed)),
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, signed as CFData,
                                    blob.subdata(in: 288..<800) as CFData, nil),
              blob.starts(with: "AVB0".utf8), number(4, 4) == 1, number(8, 4) == 1,
              number(12) == 576, number(20) == 1216, number(28, 4) == 2,
              number(32) == 0, number(40) == 32, number(48) == 32, number(56) == 512,
              number(64) == 176, number(72) == 1032, number(88) == 0,
              number(96) == 0, number(104) == 176, number(120, 4) == 0
        else { throw OrbitoStore.Problem.boot }
        // Exactly one hash descriptor, no salt or slot suffix. Offsets relative to the descriptor.
        let d = auxiliary
        guard number(d) == 2, number(d + 8) == 160, number(d + 16) == UInt64(size),
              blob[(d+24)..<(d+56)] == Data("sha256".utf8) + Data(count: 26),
              number(d+56, 4) == 6, number(d+60, 4) == 0, number(d+64, 4) == 32,
              number(d+68, 4) == 1, blob[(d+132)..<(d+138)] == Data("system".utf8),
              hex(blob[(d+138)..<(d+170)]) == disk else { throw OrbitoStore.Problem.boot }
    }
}
