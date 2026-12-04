// JPetRemAIApp.swift
// 主入口 — 液态玻璃沉浸式 + ShimejiEE 桌面宠物

import SwiftUI
import AppKit

@main
struct JPetRemAIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = PetViewModel()
    @StateObject private var i18n = I18NManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
                .environmentObject(i18n)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1000, height: 700)
        .windowResizability(.contentMinSize)
        .commands {
            #if canImport(Sparkle)
            CommandGroup(after: .appInfo) {
                Button(I18NManager.shared["menu.check_update"]) {
                    UpdaterModel.shared.check()
                }
                .keyboardShortcut("u", modifiers: .command)
            }
            #endif
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dock 图标由 Info.plist CFBundleIconFile 自动加载（macOS 原生圆角遮罩）

        // 校正开机自启动配置（App 被移动后重建 LaunchAgent）
        LaunchAtLogin.syncWithPreference()

        // 注册全局快捷键
        HotKeyManager.shared.install()

        // 启动 ShimejiEE 宠物引擎（后台，秒开）
        // 先把「启动时召唤」写进引擎配置，避免引擎把全部角色都加载出来
        let defaultPets = DefaultPets.names
        DispatchQueue.global().async {
            JavaBridge.shared.applyActiveCharacters(defaultPets)
            JavaBridge.shared.startEngine()
        }

        // Agent 联动（默认关闭，仅在上次开启时恢复监听）
        if UserDefaults.standard.bool(forKey: "agentBridgeEnabled") {
            DispatchQueue.main.async { AgentBridge.shared.start() }
        }

        #if canImport(Sparkle)
        DispatchQueue.main.async { UpdaterModel.shared.start() }
        #endif

        // 窗口风格
        if let window = NSApplication.shared.windows.first {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.level = .normal
            window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        JavaBridge.shared.stopEngine()
    }
}