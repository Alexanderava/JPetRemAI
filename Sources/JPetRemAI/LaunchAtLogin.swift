// LaunchAtLogin.swift
// 通过 LaunchAgent 实现开机自启动（无需额外权限）

import Foundation

enum LaunchAtLogin {
    static var label: String { Bundle.main.bundleIdentifier ?? "com.jpetrem.app.v5" }

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func set(_ enabled: Bool) {
        if enabled {
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
                "RunAtLoad": true,
                "ProcessType": "Interactive"
            ]
            guard let data = try? PropertyListSerialization.data(
                fromPropertyList: plist, format: .xml, options: 0
            ) else { return }
            try? FileManager.default.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: plistURL)
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }

    /// 启动时校正：设置开启但 plist 丢失（例如 App 被移动）则重建
    static func syncWithPreference() {
        let enabled = UserDefaults.standard.bool(forKey: "autoStart")
        if enabled != isEnabled { set(enabled) }
    }
}
