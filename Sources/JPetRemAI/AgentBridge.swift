import Foundation
import Network
import Combine
import CoreGraphics

/// Agent 联动：本机 HTTP 端点接收 Claude Code / 任意 agent 的 hook 事件，转成桌宠行为。
/// 默认关闭，需在设置页手动开启（开启后才占用 127.0.0.1:17523，仅回环口，不触发防火墙）。
final class AgentBridge: ObservableObject {
    static let shared = AgentBridge()
    static let port: UInt16 = 17523
    static let endpoint = "http://127.0.0.1:\(port)/hook"

    /// 监听中
    @Published private(set) var running = false
    /// 最近一条事件，用于设置页回显
    @Published private(set) var lastEvent = ""
    /// 最近一次触发的行为名
    @Published private(set) var lastBehavior = ""

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "jpets.agent-bridge")

    // MARK: - 事件 → 行为映射

    /// 行为名取自 conf/behaviors.xml，无效名引擎会直接忽略
    static func behavior(for event: String) -> String? {
        switch event {
        case "SessionStart":     return "StandUp"
        case "UserPromptSubmit": return "ChaseMouse"   // 你一提交输入,宠物就追过来
        case "PreToolUse":       return "RunAlongWorkAreaFloor"
        case "PostToolUse":      return "SitDown"
        case "Notification":     return "SitAndSpinHead"
        case "SubagentStop":     return "SitDown"
        case "PreCompact":       return "LieDown"
        case "Stop":             return "StandUp"
        case "agent-turn-complete": return "StandUp"   // Codex notify 回合结束
        case "PreInvocation":    return "RunAlongWorkAreaFloor"  // Antigravity 工具调用前
        default:                 return nil
        }
    }

    /// computer use 类工具(Claude / Codex / Antigravity / Chrome MCP)——跳一下表示动手
    static func isComputerUseTool(_ tool: String) -> Bool {
        let names: Set<String> = ["left_click", "right_click", "double_click", "triple_click",
                                  "left_click_drag", "click", "type", "key", "press", "scroll",
                                  "screenshot", "computer", "typeText", "pressKey", "drag",
                                  "getScreenshot", "getApp"]
        return names.contains(tool)
    }

    // MARK: - 生命周期

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let nport = NWEndpoint.Port(rawValue: Self.port) else { return }
            // 只绑 127.0.0.1，避免出现「是否允许接受传入连接」弹窗
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nport)
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            l.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self?.running = true
                        print("[Agent] ✅ 监听 \(Self.endpoint)")
                    case .failed(let e):
                        self?.running = false
                        self?.listener = nil
                        print("[Agent] ❌ \(e.localizedDescription)")
                    case .cancelled:
                        self?.running = false
                        self?.listener = nil
                    default:
                        break
                    }
                }
            }
            listener = l
            l.start(queue: queue)
        } catch {
            print("[Agent] ❌ 监听失败: \(error.localizedDescription)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        DispatchQueue.main.async { self.running = false }
    }

    /// 发送一条模拟事件，便于在设置页点「測試」
    func fire(_ event: String) {
        dispatch(event: event)
    }

    // MARK: - 请求处理

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        read(conn, Data())
    }

    private func read(_ conn: NWConnection, _ buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] chunk, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let chunk { buf.append(chunk) }
            if error != nil || (isComplete && buf.isEmpty) {
                conn.cancel()
                return
            }
            if let done = self.parseAndHandle(conn, buf), done { return }
            if buf.count > 2_000_000 { conn.cancel(); return }
            self.read(conn, buf)
        }
    }

    /// 返回 true 表示请求已处理完（连接已关闭），false/ nil 表示需要更多数据
    private func parseAndHandle(_ conn: NWConnection, _ buf: Data) -> Bool? {
        let sep = Data("\r\n\r\n".utf8)
        guard let r = buf.range(of: sep) else { return nil }
        let head = String(decoding: buf[..<r.lowerBound], as: UTF8.self)
        var length = 0
        for line in head.split(separator: "\r\n") {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2, kv[0].lowercased() == "content-length" {
                length = Int(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        let rest = buf[r.upperBound...]
        if rest.count < length { return nil }
        let body = Data(rest.prefix(max(length, 0)))
        handle(body: body)
        reply(conn, status: "200 OK", text: "ok")
        return true
    }

    private func reply(_ conn: NWConnection, status: String, text: String) {
        let payload = "{\"ok\":true}\n"
        let resp = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(payload.utf8.count)\r\nConnection: close\r\n\r\n\(payload)"
        conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }

    private func handle(body: Data) {
        guard !body.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return
        }
        let event = (obj["hook_event_name"] as? String)
            ?? (obj["event"] as? String)
            ?? (obj["type"] as? String)
            ?? ""
        let tool = obj["tool_name"] as? String
        dispatch(event: event, tool: tool)
    }

    private func dispatch(event: String, tool: String? = nil) {
        // 系统事件:角色右鍵「設定」→ 開啟 AI 對話設定視窗
        if event == "open_ai_settings" {
            DispatchQueue.main.async { AIConfigWindow.open() }
            return
        }
        guard !event.isEmpty else { return }
        let label = tool.map { "\(event)·\($0)" } ?? event
        let name: String?
        if event == "PreToolUse", let tool, Self.isComputerUseTool(tool) {
            name = "Jumping"   // computer use 点击/打字/截图:跳一下表示动手
        } else {
            name = Self.behavior(for: event)
        }
        guard let name else {
            DispatchQueue.main.async { self.lastEvent = label }
            return
        }
        _ = JavaBridge.shared.send("act:\(name)")
        DispatchQueue.main.async {
            self.lastEvent = label
            self.lastBehavior = name
        }
        // 宠物头顶液态玻璃字幕(GLORIA 式小字幕;标题+副行+图标,参考 Codex 宠物样式)
        AgentCaptionWindow.shared.show(
            AgentCaptionWindow.caption(for: event, tool: tool),
            detail: AgentCaptionWindow.detail(for: event, tool: tool),
            event: event)
    }
}

/// 全局输入空闲打盹:3 分钟没有键鼠输入 → 全体趴下打盹;一动就全部起身。
/// 用 CGEventSource 查全局空闲时长,不需要任何辅助功能/输入监听权限。
final class IdleNapMonitor {
    static let shared = IdleNapMonitor()
    static let idleThreshold: CFTimeInterval = 180

    private var timer: Timer?
    var napping = false    // 氛围气泡读取:打盹时冒瞌睡台词

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        let any = CGEventType(rawValue: ~0)
        let idle = any.map {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
        } ?? 0
        if idle >= Self.idleThreshold, !napping {
            napping = true
            _ = JavaBridge.shared.send("act:LieDown")
            print("[Nap] 😴 空闲 \(Int(idle))s,全体打盹")
        } else if idle < Self.idleThreshold, napping {
            napping = false
            _ = JavaBridge.shared.send("act:StandUp")
            print("[Nap] ☀️ 有动静,全体起身")
        }
    }
}

// MARK: - Agent hook 安装（Claude Code / WorkBuddy 走 hooks 合并；Codex 走 notify 链式转发）

enum AgentHookInstaller {
    enum Kind { case claudeHooks, codexNotify }

    struct Target: Identifiable {
        let id: String
        let name: String
        let kind: Kind
        let homeDir: String
        let scriptPath: String
        let settingsPath: String
        let configPath: String?

        /// agent 是否装在本机（home 目录存在）
        var detected: Bool {
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: homeDir, isDirectory: &isDir) && isDir.boolValue
        }

        /// hook 是否已由本 App 接入
        var installed: Bool {
            switch kind {
            case .claudeHooks:
                return FileManager.default.fileExists(atPath: scriptPath)
            case .codexNotify:
                // config 行和脚本都在才算接入（防止 config 残留但脚本被删的断链状态）
                guard FileManager.default.fileExists(atPath: scriptPath),
                      let p = configPath,
                      let txt = try? String(contentsOfFile: p, encoding: .utf8) else { return false }
                return txt.contains("jpet-notify.sh")
            }
        }
    }

    static let endpoint = AgentBridge.endpoint

    static let all: [Target] = {
        let home = NSHomeDirectory() as NSString
        func t(_ id: String, _ name: String, _ kind: Kind, _ dir: String,
               _ script: String, _ settings: String, _ config: String?) -> Target {
            Target(id: id, name: name, kind: kind,
                   homeDir: home.appendingPathComponent(dir),
                   scriptPath: home.appendingPathComponent(script),
                   settingsPath: home.appendingPathComponent(settings),
                   configPath: config.map { home.appendingPathComponent($0) })
        }
        return [
            t("claude", "Claude Code", .claudeHooks, ".claude",
              ".claude/jpet-hook.sh", ".claude/settings.json", nil),
            t("workbuddy", "WorkBuddy", .claudeHooks, ".workbuddy",
              ".workbuddy/jpet-hook.sh", ".workbuddy/settings.json", nil),
            t("codex", "Codex", .codexNotify, ".codex",
              ".codex/jpet-notify.sh", "", ".codex/config.toml"),
            // 接入路径参考 GLORIA(seasnakes/gloria-agent-pet, MIT)已验证的配置:
            // Cursor: ~/.cursor/hooks.json(编辑器 Agent 与 cursor-agent CLI 共用)
            t("cursor", "Cursor", .claudeHooks, ".cursor",
              ".cursor/jpet-hook.sh", ".cursor/hooks.json", nil),
            // DSH(DeepSeek Harness): ~/.dsh/hooks.json 与 Claude 同格式,
            // 但 DSH 需先装官方桥接插件 @deepseek-ai/dsh-hooks-claude-code(见 README)
            t("dsh", "DeepSeek Harness", .claudeHooks, ".dsh",
              ".dsh/jpet-hook.sh", ".dsh/hooks.json", nil),
            // Antigravity: ~/.gemini/config/hooks.json(App/IDE/agy CLI 共用);
            // 钩子必须按协议在 stdout 返回 {"decision":"allow"},否则会阻塞 agent
            t("antigravity", "Antigravity", .claudeHooks, ".gemini",
              ".gemini/config/jpet-hook.sh", ".gemini/config/hooks.json", nil),
            // Muse Code(Meta 终端 coding agent):~/.config/muse/settings.json,
            // wire format 与 Claude Code 相同,但要求顶层 schema_version=1、
            // matcher 组显式带 matcher、hook stdout 回 {}(未知输出键会报错)、
            // 且 hook 运行环境被清空(脚本内 curl 用绝对路径)
            t("muse", "Muse (Meta)", .claudeHooks, ".config/muse",
              ".config/muse/jpet-hook.sh", ".config/muse/settings.json", nil),
        ]
    }()

    @discardableResult
    static func install(_ target: Target) -> String {
        switch target.kind {
        case .claudeHooks: return installClaudeHooks(target)
        case .codexNotify: return installCodexNotify(target)
        }
    }

    static func uninstall(_ target: Target) {
        switch target.kind {
        case .claudeHooks: uninstallClaudeHooks(target)
        case .codexNotify: uninstallCodexNotify(target)
        }
    }

    static func hookScript(_ targetId: String) -> String {
        if targetId == "antigravity" {
            // Antigravity 钩子协议:必须在 stdout 回 verdict,否则阻塞 agent。
            // 我们只放行,从不代为自动批准;事件照常转发给桌宠。
            return """
            #!/bin/sh
            # JPetRemAI · Antigravity 事件桥(由 App 自动写入;按协议回 verdict)
            json=$(cat)
            printf '%s' "$json" | curl -s -m 0.8 -X POST \(endpoint) \\
              -H 'Content-Type: application/json' --data-binary @- >/dev/null 2>&1
            printf '{"decision":"allow"}'
            """
        }
        if targetId == "muse" {
            // Muse 钩子协议:bare {} = 放行(未知输出键会报错,不能多给字段);
            // Muse 清空 hook 运行环境,curl 必须用绝对路径。
            return """
            #!/bin/sh
            # JPetRemAI · Muse 事件桥(由 App 自动写入;按协议回 {} 放行)
            json=$(cat)
            printf '%s' "$json" | /usr/bin/curl -s -m 0.8 -X POST \(endpoint) \\
              -H 'Content-Type: application/json' --data-binary @- >/dev/null 2>&1
            printf '{}'
            """
        }
        return """
        #!/bin/sh
        # JPetRemAI · Agent 事件桥（由 App 自动写入）
        exec curl -s -m 0.8 -X POST \(endpoint) \\
          -H 'Content-Type: application/json' --data-binary @- >/dev/null 2>&1
        """
    }

    // MARK: Claude 兼容 hooks（Claude Code / WorkBuddy 等同格式 fork）

    private static func installClaudeHooks(_ target: Target) -> String {
        let fm = FileManager.default
        // 脚本可能落在 home 的子目录(如 ~/.gemini/config/),按脚本父目录建链
        try? fm.createDirectory(atPath: NSString(string: target.scriptPath).deletingLastPathComponent,
                                withIntermediateDirectories: true)
        do {
            try hookScript(target.id).write(toFile: target.scriptPath, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.scriptPath)
        } catch {
            return "脚本写入失败：\(error.localizedDescription)"
        }

        var root: [String: Any] = [:]
        if let data = fm.contents(atPath: target.settingsPath),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = obj
            let backup = target.settingsPath + ".jpetbak"
            try? fm.removeItem(atPath: backup)
            try? fm.copyItem(atPath: target.settingsPath, toPath: backup)
        }

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let cmd = target.scriptPath
        // Muse 要求顶层 schema_version=1;已有其他版本说明是不同代次的配置,拒绝动手
        if target.id == "muse" {
            if let v = root["schema_version"] as? Int, v != 1 {
                return "Muse：settings.json 的 schema_version=\(v)（要求 1），不做修改"
            }
            root["schema_version"] = 1
        }
        for event in events {
            var matchers = hooks[event] as? [[String: Any]] ?? []
            let already = matchers.contains { m in
                let inner = m["hooks"] as? [[String: Any]] ?? []
                return inner.contains { ($0["command"] as? String) == cmd }
            }
            if !already {
                if target.id == "muse" {
                    // Muse 的 matcher 是对工具名的 regex;显式 .* = 全部工具
                    matchers.append(["matcher": ".*",
                                     "hooks": [["type": "command", "command": cmd]]])
                } else {
                    matchers.append(["hooks": [["type": "command", "command": cmd]]])
                }
            }
            hooks[event] = matchers
        }
        root["hooks"] = hooks

        do {
            let out = try JSONSerialization.data(withJSONObject: root,
                                                 options: [.prettyPrinted, .sortedKeys])
            try out.write(to: URL(fileURLWithPath: target.settingsPath))
            return "\(target.name)：已接入 \(events.count) 个事件"
        } catch {
            return "settings.json 写入失败：\(error.localizedDescription)"
        }
    }

    private static func uninstallClaudeHooks(_ target: Target) {
        try? FileManager.default.removeItem(atPath: target.scriptPath)
        let fm = FileManager.default
        guard let data = fm.contents(atPath: target.settingsPath),
              var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any] else { return }
        for (event, value) in hooks {
            guard var matchers = value as? [[String: Any]] else { continue }
            matchers.removeAll { m in
                let inner = m["hooks"] as? [[String: Any]] ?? []
                return inner.contains { ($0["command"] as? String) == target.scriptPath }
            }
            hooks[event] = matchers
        }
        root["hooks"] = hooks
        if let out = try? JSONSerialization.data(withJSONObject: root,
                                                 options: [.prettyPrinted, .sortedKeys]) {
            try? out.write(to: URL(fileURLWithPath: target.settingsPath))
        }
    }

    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse",
                         "PostToolUse", "Notification", "Stop", "SubagentStop"]

    // MARK: Codex notify（config.toml 手术，原 notify 链式保留）

    private static func installCodexNotify(_ target: Target) -> String {
        let fm = FileManager.default
        guard let cfgPath = target.configPath else { return "配置路径错误" }
        try? fm.createDirectory(atPath: target.homeDir, withIntermediateDirectories: true)

        let txt: String
        if fm.fileExists(atPath: cfgPath),
           let existing = try? String(contentsOfFile: cfgPath, encoding: .utf8) {
            txt = existing
            // 已接入过就不再重复手术（防止把自身当原命令链式成死循环）。
            // 但必须脚本文件也在——config 残留而脚本被删的断链状态要继续往下补脚本，
            // 否则永远「已接入」却收不到事件（实测 bug：脚本丢失后设置页一直灰点）
            if txt.contains("jpet-notify.sh"), fm.fileExists(atPath: target.scriptPath) {
                return "Codex：已接入，无需重复"
            }
            let backup = cfgPath + ".jpetbak"
            try? fm.removeItem(atPath: backup)
            try? fm.copyItem(atPath: cfgPath, toPath: backup)
        } else {
            txt = ""
        }

        // 原 notify 解析顺序：当前文件（未含 jpet）→ 备份文件，且永不指向自身
        let origArgs = notifyArgs(in: txt).isEmpty
            ? notifyArgs(in: (try? String(contentsOfFile: cfgPath + ".jpetbak", encoding: .utf8)) ?? "")
            : notifyArgs(in: txt)
        // 过滤自身：精确路径 + 值里嵌路径的（如 --previous-notify 的嵌 JSON 死链值）。
        // 值被滤掉后前置 flag 会悬空（如 --previous-notify），成对移除，避免原命令解析异常
        var cleanOrig: [String] = []
        var i = 0
        while i < origArgs.count {
            let a = origArgs[i]
            if a.contains("jpet-notify.sh") { i += 1; continue }
            if a == "--previous-notify", i + 1 < origArgs.count,
               origArgs[i + 1].contains("jpet-notify.sh") { i += 2; continue }
            cleanOrig.append(a)
            i += 1
        }
        let origCmd = cleanOrig.first ?? ""
        let extra = cleanOrig.dropFirst()

        // dispatcher：把事件 JSON 转发给 JPet，再原样透传给原 notify 命令
        let script = """
        #!/bin/sh
        # JPetRemAI · Codex 事件桥（由 App 自动写入；原 notify 已链式保留）
        for a in "$@"; do :; done
        printf '%s' "$a" | curl -s -m 0.8 -X POST \(endpoint) \\
          -H 'Content-Type: application/json' --data-binary @- >/dev/null 2>&1
        ORIG=\(shellQuote(origCmd))
        if [ -n "$ORIG" ] && [ -x "$ORIG" ]; then exec "$ORIG" "$@"; fi
        """
        do {
            try script.write(toFile: target.scriptPath, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.scriptPath)
        } catch {
            return "脚本写入失败：\(error.localizedDescription)"
        }

        // TOML：原位替换 notify 行；没有则插到文件最前（顶层表必须在 [table] 前）
        let args = ([shellQuote(target.scriptPath)] + extra.map(shellQuote)).joined(separator: ", ")
        let line = "notify = [\(args)]"
        var newTxt: String
        if let r = txt.range(of: "(?m)^\\s*notify\\s*=.*$", options: .regularExpression) {
            newTxt = txt.replacingCharacters(in: r, with: line)
        } else {
            newTxt = txt.isEmpty ? line + "\n" : line + "\n\n" + txt
        }
        do {
            try newTxt.write(toFile: cfgPath, atomically: true, encoding: .utf8)
            return "Codex：已接入 notify（原 notify 已链式保留）"
        } catch {
            return "config.toml 写入失败：\(error.localizedDescription)"
        }
    }

    private static func uninstallCodexNotify(_ target: Target) {
        let fm = FileManager.default
        try? fm.removeItem(atPath: target.scriptPath)
        guard let cfgPath = target.configPath,
              let txt = try? String(contentsOfFile: cfgPath, encoding: .utf8) else { return }
        // 还原：从备份取原 notify 行
        var restore: String?
        if let bak = try? String(contentsOfFile: cfgPath + ".jpetbak", encoding: .utf8),
           let r = bak.range(of: "(?m)^\\s*notify\\s*=.*$", options: .regularExpression) {
            restore = String(bak[r])
        } else if let origFile = try? String(contentsOfFile: target.homeDir + "/.jpet-notify-orig", encoding: .utf8) {
            let o = origFile.trimmingCharacters(in: .whitespacesAndNewlines)
            if !o.isEmpty { restore = "notify = [\(o)]" }
        }
        guard let line = restore else {
            // 无原 notify：把 jpet 行从数组里去掉
            let cleaned = txt.replacingOccurrences(
                of: "(?m)^\\s*notify\\s*=.*$",
                with: "",
                options: .regularExpression)
            try? cleaned.write(toFile: cfgPath, atomically: true, encoding: .utf8)
            return
        }
        let newTxt = txt.replacingOccurrences(of: "(?m)^\\s*notify\\s*=.*$",
                                              with: line, options: .regularExpression)
        try? newTxt.write(toFile: cfgPath, atomically: true, encoding: .utf8)
    }

    /// 解析 config.toml 顶层 notify = [ ... ] 的参数（单/双引号均支持，返回去引号后的值）
    private static func notifyArgs(in toml: String) -> [String] {
        guard let r = toml.range(of: "(?m)^\\s*notify\\s*=\\s*\\[([^\\]]*)\\]\\s*$",
                                 options: .regularExpression) else { return [] }
        let inner = toml[r]
        guard let lb = inner.firstIndex(of: "["), let rb = inner.lastIndex(of: "]") else { return [] }
        let body = String(inner[inner.index(after: lb)..<rb])
        var out: [String] = []
        var inDQ = false, inSQ = false, cur = ""
        for ch in body {
            switch ch {
            case "\"" where !inSQ:
                inDQ.toggle()                       // 双引号是定界符，不进值
            case "'" where !inDQ:
                inSQ.toggle()                       // 单引号同样是 TOML 字符串定界符
            case "," where !inDQ && !inSQ:
                let s = cur.trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { out.append(s) }
                cur = ""
            default:
                cur.append(ch)
            }
        }
        let s = cur.trimmingCharacters(in: .whitespaces)
        if !s.isEmpty { out.append(s) }
        return out
    }

    private static func shellQuote(_ s: String) -> String {
        "'\(s.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}
