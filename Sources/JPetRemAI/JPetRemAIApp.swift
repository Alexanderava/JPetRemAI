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
        // 单例主窗口(Window 而非 WindowGroup):禁止新建第二个窗口,
        // URL 唤起也只激活已存在的窗口(此前 WindowGroup 每次 open 都会新开一个)
        Window("JPetRemAI", id: "main") {
            ContentView()
                .environmentObject(viewModel)
                .environmentObject(i18n)
                .onOpenURL { url in
                    // 引擎「設定」唤起:总开关关闭时无效(AI 功能整体隐藏)
                    if url.host == "ai-settings",
                       UserDefaults.standard.bool(forKey: "aiChatEnabled") {
                        DispatchQueue.main.async { AIConfigWindow.open() }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1000, height: 700)
        .windowResizability(.contentMinSize)
        .commands {
            // 移除「新建窗口」菜单(单窗口应用)
            CommandGroup(replacing: .newItem) { }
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
        // AI 对话/Agent 事件默认关闭:首次安装即关(默认值 false),用户开启后持久保留



        // 校正开机自启动配置（App 被移动后重建 LaunchAgent）
        LaunchAtLogin.syncWithPreference()

        // 注册全局快捷键
        HotKeyManager.shared.install()

        // 启动 ShimejiEE 宠物引擎（后台，秒开）
        // 先把「启动时召唤」写进引擎配置，避免引擎把全部角色都加载出来
        let defaultPets = DefaultPets.names
        DispatchQueue.global().async {
            JavaBridge.shared.applySplitSetting(
                enabled: UserDefaults.standard.object(forKey: "allowSplit") as? Bool ?? false)
            JavaBridge.shared.applyActiveCharacters(defaultPets)
            JavaBridge.shared.startEngine()
        }

        // Agent 联动（默认关闭，仅在上次开启时恢复监听）
        if UserDefaults.standard.bool(forKey: "agentBridgeEnabled") {
            DispatchQueue.main.async { AgentBridge.shared.start() }
        }

        // 全局输入空闲打盹(3 分钟无键鼠 → 全体趴下,一动就起身)
        DispatchQueue.main.async { IdleNapMonitor.shared.start() }

        // 氛围气泡:空闲时随机冒一句蕾姆闲聊(间隔/开关在设置页「气泡行为」)
        DispatchQueue.main.async { AmbientBubbleMonitor.shared.start() }

        // AI 对话胶囊:鼠标移到角色上显示,跟随角色(见 ChatDockWindow)
        DispatchQueue.main.async { ChatDockWindow.shared.startFollow() }

        // petdex 映射升级自愈：老宠物用新映射重转换（本机源优先，图库装的重新下载）
        DispatchQueue.global().async {
            let fixed = PetdexImport.refreshStale()
            if !fixed.isEmpty {
                print("[Petdex] 🔄 映射升级，已重转换 \(fixed.joined(separator: ", "))")
            }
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