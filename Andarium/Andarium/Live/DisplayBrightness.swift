// SPDX-License-Identifier: GPL-2.0-or-later
import AndariumCore
import SwiftUI
import UIKit

/// Only the foreground Android session may own a temporary screen setting.
/// Recovery, the launcher and external screens never inherit that setting.
struct DisplayBrightness: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var controller = Controller()

    func body(content: Content) -> some View {
        let run = model.phase == .running(.normal) ? model.bootRun : nil
        content
            .task(id: run) {
                controller.release()
                guard let run, UIDevice.current.userInterfaceIdiom == .phone,
                      let runtime = model.driver as? LiveRuntime else { return }
                while !Task.isCancelled, run == model.bootRun, model.phase == .running(.normal) {
                    if model.applicationActive, let screen = runtime.view?.window?.windowScene?.screen,
                       let shell = runtime.guestShell {
                        do {
                            let result = try await shell.run(
                                "cmd display get-brightness --unit percentage && cmd settings get --user current system screen_brightness_mode",
                                limit: .seconds(3))
                            guard !Task.isCancelled, run == model.bootRun, model.phase == .running(.normal) else { return }
                            if model.applicationActive, runtime.view?.window?.windowScene?.screen === screen,
                               result.exitCode == 0, let sample = GuestBrightness(result.text) {
                                if let mirror = controller.apply(sample, to: screen) {
                                    // Android has no light sensor. In automatic mode iOS owns the panel.
                                    // Check the mode again before mirroring a changed iOS reading.
                                    _ = try await shell.run(
                                        "if [ \"$(cmd settings get --user current system screen_brightness_mode)\" = 1 ]; then cmd display set-brightness \(mirror) --unit percentage; fi",
                                        limit: .seconds(3))
                                }
                            }
                        } catch {
                            if Task.isCancelled { return }
                            try? await Task.sleep(for: .seconds(2))
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                controller.release()
            }
            .onDisappear { controller.release() }
    }

    @MainActor private final class Controller {
        weak var screen: UIScreen?
        var session = BrightnessSession()
        var mirrored: Int?

        func apply(_ sample: GuestBrightness, to panel: UIScreen) -> Int? {
            if screen !== panel { release(); screen = panel }
            if let target = session.update(sample, screen: Double(panel.brightness)) {
                panel.brightness = CGFloat(target)
            }
            guard sample.automatic else { mirrored = nil; return nil }
            let percent = Int((panel.brightness * 100).rounded())
            guard percent != mirrored else { return nil }
            mirrored = percent
            return abs(sample.level * 100 - Double(percent)) >= 1 ? percent : nil
        }

        func release() {
            if let screen, let original = session.restore(screen: Double(screen.brightness)) {
                screen.brightness = CGFloat(original)
            }
            session = BrightnessSession()
            screen = nil
            mirrored = nil
        }
    }
}
