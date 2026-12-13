// SPDX-License-Identifier: GPL-2.0-or-later
import CoreVideo
import SwiftUI

/// The Recovery header moves with the guest density and display margins.
/// Locate its coloured capsule and centre stack before placing the host mark.
enum RecoveryHeader {
    static func mark(in buffer: CVPixelBuffer) -> CGRect? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        return locate(base.assumingMemoryBound(to: UInt8.self), width: CVPixelBufferGetWidth(buffer),
                      height: CVPixelBufferGetHeight(buffer), stride: CVPixelBufferGetBytesPerRow(buffer))
    }

    static func locate(_ bytes: UnsafePointer<UInt8>, width: Int, height: Int, stride: Int) -> CGRect? {
        guard width >= 100, height >= 64, stride >= width * 4 else { return nil }
        let x = width / 2
        func border(_ col: Int, _ row: Int) -> Bool {
            let i = row * stride + col * 4
            let b = Int(bytes[i]), g = Int(bytes[i + 1]), r = Int(bytes[i + 2])
            return b > 60 && b > r + 20 && r > g + 7 && b > 2 * g
        }
        var top: Int?
        for y in 0..<(height * 4 / 5) where border(x, y) && border(x - 3, y) && border(x + 3, y) {
            defer { top = y }
            guard let start = top else { continue }
            let h = y - start
            guard h >= 15, h < width / 3 else { continue }
            let mid = start + h / 2
            // Both rounded ends must be present. Allow a pixel of scaling error.
            let offset = Int(Double(h) * 1.72)
            let tolerance = max(3, h / 9)
            guard offset - tolerance > 0, offset - tolerance < x,
                  ((offset - tolerance)...min(x - 1, offset + tolerance)).contains(where: { border(x - $0, mid) }),
                  ((offset - tolerance)...min(x - 1, offset + tolerance)).contains(where: { border(x + $0, mid) }) else { continue }
            func grey(_ row: Int) -> Int? {
                let i = row * stride + x * 4
                let b = Int(bytes[i]), g = Int(bytes[i + 1]), r = Int(bytes[i + 2])
                return max(b, g, r) - min(b, g, r) <= 18 ? g : nil
            }
            guard let light = grey(mid - h / 7), light > 170,
                  let shade = grey(mid + h / 6), shade > 15, shade < light else { continue }
            let side = CGFloat(h) * 0.74
            return CGRect(x: (CGFloat(x) - side / 2) / CGFloat(width),
                          y: (CGFloat(mid) - side / 2) / CGFloat(height),
                          width: side / CGFloat(width), height: side / CGFloat(height))
        }
        return nil
    }
}

struct RecoveryMark: View {
    let window: GuestPictureInPicture
    @State private var bounds: CGRect?

    var body: some View {
        GeometryReader { geo in
            if let bounds {
                let side = bounds.width * geo.size.width
                AndroidGlassMark()
                    .background(.black)
                    .environment(\.colorScheme, .dark)
                    .scaleEffect(side / 64)
                    .position(x: bounds.midX * geo.size.width, y: bounds.midY * geo.size.height)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            window.observeFrame { frame in
                let next = RecoveryHeader.mark(in: frame)
                if bounds != next { bounds = next }
            }
        }
        .onDisappear { window.observeFrame(nil); bounds = nil }
    }
}
