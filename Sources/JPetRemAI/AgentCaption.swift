import AppKit
import SwiftUI
import SwiftUI

/// 宠物头顶的液态玻璃字幕气泡:agent 事件触发时显示 3 秒(期间 200ms 跟随宠物),淡出。
/// 参考 Codex 宠物精灵样式:白色玻璃卡片 + 图标标题行 + 副行,圆角 20,带投影。
final class AgentCaptionWindow {
    static let shared = AgentCaptionWindow()

    private var panel: NSPanel?
    private var hosting: NSHostingView<AnyView>?
    private var captionGlass: NSGlassEffectView?
    private var hideTask: Task<Void, Never>?

    /// 工具名 → 中文动作描述(GLORIA 式小字幕)
    static func caption(for event: String, tool: String?) -> String {
        if event == "PreToolUse", let tool {
            switch tool {
            case "Read", "read_file":        return "正在读文件"
            case "Edit", "Write", "update", "edit_file", "apply_patch": return "正在改文件"
            case "Bash", "pwsh", "run_command", "shell", "exec_command", "bash": return "正在跑命令"
            case "Grep", "Glob", "web_search", "search": return "正在搜索"
            case "Task", "invoke_subagent", "subagent":  return "派出子代理"
            case "ask_question", "AskUserQuestion":      return "等你回答"
            case "view_file":               return "正在看文件"
            default:
                if AgentBridge.isComputerUseTool(tool) { return "正在操作电脑" }
                return tool
            }
        }
        switch event {
        case "SessionStart":            return "上线啦"
        case "UserPromptSubmit":        return "收到指令!"
        case "PostToolUse":             return "干完一步"
        case "Notification":            return "需要你看看"
        case "Stop":                    return "做完啦!"
        case "SubagentStop":            return "子代理收工"
        case "agent-turn-complete":     return "这轮做完啦"
        default:                        return event
        }
    }

    /// 副行小字:工具名 / 事件名原文(等宽,像参考图的英文细节行)
    static func detail(for event: String, tool: String?) -> String {
        if let tool { return tool }
        return event
    }

    /// 标题行前的状态图标:事件语义区分颜色
    static func symbol(for event: String) -> (name: String, color: NSColor) {
        switch event {
        case "Stop", "agent-turn-complete", "SessionStart":
            return ("checkmark.circle.fill", .systemGreen)
        case "PreToolUse", "PostToolUse", "PreInvocation":
            return ("gearshape.fill", .systemBlue)
        case "Notification", "SubagentStop":
            return ("exclamationmark.circle.fill", .systemOrange)
        case "UserPromptSubmit":
            return ("bubble.left.fill", .systemPink)
        case "PreCompact":
            return ("archivebox.fill", .systemGray)
        default:
            return ("sparkles", .systemPurple)
        }
    }

    private func ensurePanel() -> NSPanel {
        if let p = panel { return p }
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 250, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        // 1:1 材质:玻璃宿主(胶囊) + 透明 SwiftUI 内容
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 64))
        container.wantsLayer = true
        let glass = NSGlassEffectView(frame: container.bounds)
        glass.autoresizingMask = [.width, .height]
        glass.cornerRadius = 32
        if #available(macOS 27.0, *) {
            glass.style = .regular
            glass.effectIsInteractive = false
        }
        glass.tintColor = NSColor.white.withAlphaComponent(0.30)
        container.addSubview(glass)
        p.contentView = container
        captionGlass = glass
        panel = p
        return p
    }

    /// SwiftUI 原生液态玻璃渲染(22 要求:与胶囊控件一致的 .glassEffect + Capsule)
    private func render(title: String, detail: String, event: String) {
        let sym = Self.symbol(for: event)
        let root = AnyView(AgentCaptionBubble(title: title, detail: detail,
                                              symbol: sym.name,
                                              tint: Color(nsColor: sym.color)))
        let hgt: CGFloat = detail.isEmpty ? 44 : 64
        captionGlass?.cornerRadius = hgt / 2
        captionGlass?.frame = NSRect(x: 0, y: 0, width: 250, height: hgt)
        let frame = NSRect(x: 0, y: 0, width: 250, height: hgt)
        if let h = hosting {
            h.rootView = root
            h.frame = frame
        } else {
            let h = NSHostingView(rootView: root)
            h.frame = frame
            h.autoresizingMask = [.width, .height]
            panel?.contentView?.addSubview(h)
            hosting = h
        }
    }

    /// 引擎 pos: 命令 → 第一只宠物的 anchor(AWT 屏幕坐标,左上原点,y 向下)
    private func firstAnchor() -> (x: Int, y: Int)? {
        guard let resp = JavaBridge.shared.send("pos:"),
              resp.hasPrefix("OK:pos:") else { return nil }
        let first = resp.dropFirst("OK:pos:".count)
            .split(separator: ";").first
        guard let first, !first.isEmpty else { return nil }
        let parts = first.split(separator: ",")
        guard parts.count == 2, let x = Int(parts[0]), let y = Int(parts[1]) else { return nil }
        return (x, y)
    }

    /// 设置:气泡总开关(设置页「气泡行为」;默认开)
    private var captionEnabled: Bool {
        UserDefaults.standard.object(forKey: "captionEnabled") as? Bool ?? true
    }
    /// 设置:显示时长秒数(3/5/8;未设置默认 3)
    private var captionDuration: Double {
        let d = UserDefaults.standard.double(forKey: "captionDuration")
        return d > 0 ? d : 3
    }

    /// 在第一只宠物头顶显示字幕;宠物不在场时静默跳过
    /// (引擎在线与否由 firstAnchor() 判定——氛围气泡不依赖 HTTP 监听开关)
    func show(_ text: String, detail detailText: String = "", event: String = "") {
        guard !text.isEmpty, captionEnabled else { return }
        DispatchQueue.main.async {
            let p = self.ensurePanel()
            self.render(title: text, detail: detailText, event: event)
            let dur = self.captionDuration
            let w: CGFloat = 250
            let h: CGFloat = detailText.isEmpty ? 44 : 64
            let screenH = NSScreen.screens.first?.frame.height ?? 900
            let screenW = NSScreen.screens.first?.frame.width ?? 1440

            func place(_ a: (x: Int, y: Int)) {
                // 引擎 anchor = AWT 屏幕坐标(左上原点,y 向下),且是宠物窗口的【左下角】:
                //   宠物身体 x ∈ [a.x, a.x+128],头顶在 a.y-128(帧统一 128×128,实测)
                // AppKit 窗口 y 从屏幕底部往上:
                //   气泡底 = 头顶上方 8px = screenH - (a.y-128) + 8
                let headTopY = CGFloat(a.y) - 128
                var y = screenH - headTopY + 8
                y = min(max(y, 4), screenH - h - 4)          // 贴顶时 clamp 进屏幕
                var x = CGFloat(a.x) + 64 - w / 2            // 对准宠物身体中心
                x = min(max(x, 8), screenW - w - 8)
                p.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
            }
            guard let a = self.firstAnchor() else { return }
            place(a)
            p.orderFrontRegardless()

            // 显示 dur 秒,期间 200ms 跟随宠物(它在跑/爬墙时气泡跟着走)
            self.hideTask?.cancel()
            self.hideTask = Task {   // 单例,生命周期=App,强捕获无害
                let start = Date()
                while Date().timeIntervalSince(start) < dur {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    if Task.isCancelled { return }
                    if let a = self.firstAnchor() { place(a) }
                }
                p.orderOut(nil)
            }
        }
    }
}

// MARK: - 事件气泡 SwiftUI 视图(macOS 27 原生 Liquid Glass,Capsule 胶囊)

struct AgentCaptionBubble: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(width: 250, height: detail.isEmpty ? 44 : 64)
    }
}

// MARK: - 氛围气泡:agent 空闲时随机冒一句蕾姆闲聊(参考 CodexPetLive ambient timer)

final class AmbientBubbleMonitor {
    static let shared = AmbientBubbleMonitor()
    private var timer: Timer?
    private var nextFire = Date.distantFuture

    func start() {
        guard timer == nil else { return }
        scheduleNext()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    /// 下次触发 = 设置间隔 × 随机 0.8~1.25(避免整点机械感)
    private func scheduleNext() {
        let base = UserDefaults.standard.double(forKey: "ambientInterval")
        let minutes = base > 0 ? base : 20
        nextFire = Date().addingTimeInterval(minutes * 60 * Double.random(in: 0.8...1.25))
    }

    private func tick() {
        guard UserDefaults.standard.object(forKey: "ambientEnabled") as? Bool ?? true else { return }
        guard Date() >= nextFire else { return }
        let text = Self.randomLine(napping: IdleNapMonitor.shared.napping)
        // detail 留空 → 单行居中样式;event=Ambient → sparkles 紫色图标
        AgentCaptionWindow.shared.show(text, detail: "", event: "Ambient")
        scheduleNext()
    }

    /// 蕾姆的台词库:按界面语言选池(缺省繁中)
    static func randomLine(napping: Bool) -> String {
        let lang = UserDefaults.standard.string(forKey: "userLanguage") ?? "zh-TW"
        let pool: [String]
        if napping {
            switch lang {
            case "zh-CN":  pool = ["zzZ…蕾姆打个盹…有动静叫我… (._.)", "呼…呼…(蕾姆睡着了)", "zzZ…(梦想着和22一起喝茶)"]
            case "ja-JP":  pool = ["zzZ…レム、ちょっとお昼寝…何かあったら起こしてね (._.)", "すや…すや…(レムは眠っている)", "zzZ…(22さんとお茶する夢を見てる)"]
            case "en-US":  pool = ["zzZ… napping… wake me if anything (._.)", "Zzz… (Rem is asleep)", "zzZ… (dreaming of tea with 22)"]
            default:       pool = ["zzZ…蕾姆打個盹…有動靜叫我… (._.)", "呼…呼…(蕾姆睡著了)", "zzZ…(夢想著和22一起喝茶)"]
            }
        } else {
            switch lang {
            case "zh-CN":
                pool = ["22,累了就休息一下喔 (´・ω・`)", "蕾姆一直在桌面上陪着你喔 💙", "要不要起来走走?蕾姆帮你看着屏幕 (੭ˊᵕˋ)੭", "喝水时间到啦,记得补水哦 (∂ω∂)", "今天的进度很顺利呢,继续保持 💙", "蕾姆刚在桌面上散了个步呢 (´･ω･)", "有什么想让蕾姆做的,随时说喔 ( ´･･)ﾉ", "久坐对腰不好喔,起来伸个懒腰吧 💙"]
            case "ja-JP":
                pool = ["22さん、疲れたら休んでね (´・ω・`)", "レムはずっとデスクトップで待ってるよ💙", "少し歩いてきたら?画面はレムが見てるよ (੭ˊᵕˋ)੭", "水分補給の時間だよ (∂ω∂)", "今日の進み具合いいね、その調子💙", "レム、今デスクトップ散歩してたところ (´･ω･)", "何かしてほしいことがあったら、いつでも言ってね ( ´･･)ﾉ", "座りすぎは腰に良くないよ、伸びしよう💙"]
            case "en-US":
                pool = ["Take a break if you're tired, 22 (´・ω・`)", "Rem is always here on your desktop 💙", "Time to stretch! I'll watch the screen (੭ˊᵕˋ)੭", "Hydration check! Drink some water (∂ω∂)", "Great progress today, keep it up 💙", "Just finished a little walk on the desktop (´･ω･)", "Need anything? Just say the word ( ´･･)ﾉ", "Sitting too long is bad for your back 💙"]
            default:
                pool = ["22,累了就休息一下喔 (´・ω・`)", "蕾姆一直在桌面上陪著你喔 💙", "要不要起來走走?蕾姆幫你看著螢幕 (੭ˊᵕˋ)੭", "喝水時間到啦,記得補水哦 (∂ω∂)", "今天的進度很順利呢,繼續保持 💙", "蕾姆剛在桌面上散了個步呢 (´･ω･)", "有什麼想讓蕾姆做的,隨時說喔 ( ´･･)ﾉ", "久坐對腰不好喔,起來伸個懶腰吧 💙"]
            }
        }
        return pool.randomElement() ?? "蕾姆陪着你 💙"
    }
}
