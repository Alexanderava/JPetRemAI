// Updater.swift
// Sparkle 2.x 自动更新（appcast 托管在 GitHub：Alexanderava/JPetRemAI）

import Foundation
import SwiftUI

#if canImport(Sparkle)
import Sparkle

final class UpdaterModel: ObservableObject {
    static let shared = UpdaterModel()

    @Published private(set) var canCheck = false
    @Published var autoChecks = true

    private var controller: SPUStandardUpdaterController?

    var currentVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(v) (\(b))"
    }

    /// 启动 Sparkle。appcast 地址与 EdDSA 公钥都在 Info.plist，这里只负责把更新器跑起来。
    func start() {
        guard controller == nil else { return }
        let c = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        controller = c
        canCheck = c.updater.canCheckForUpdates
        autoChecks = c.updater.automaticallyChecksForUpdates
    }

    func check() {
        controller?.checkForUpdates(nil)
    }

    func applyAutoChecks(_ on: Bool) {
        controller?.updater.automaticallyChecksForUpdates = on
    }
}
#endif
