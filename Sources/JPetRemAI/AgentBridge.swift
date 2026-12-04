import Foundation
import Network
import Combine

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
        case "UserPromptSubmit": return "SitAndFaceMouse"
        case "PreToolUse":       return "RunAlongWorkAreaFloor"
        case "PostToolUse":      return "SitDown"
        case "Notification":     return "SitAndSpinHead"
        case "SubagentStop":     return "SitDown"
        case "PreCompact":       return "LieDown"
        case "Stop":             return "StandUp"
        default:                 return nil
        }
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
        guard !event.isEmpty else { return }
        let label = tool.map { "\(event)·\($0)" } ?? event
        guard let name = Self.behavior(for: event) else {
            DispatchQueue.main.async { self.lastEvent = label }
            return
        }
        _ = JavaBridge.shared.send("act:\(name)")
        DispatchQueue.main.async {
            self.lastEvent = label
            self.lastBehavior = name
        }
    }
}

// MARK: - Claude Code hook 安装

enum AgentHookInstaller {
    static let scriptPath: String = NSString(string: "~/.claude/jpet-hook.sh").expandingTildeInPath
    static let settingsPath: String = NSString(string: "~/.claude/settings.json").expandingTildeInPath

    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse",
                         "PostToolUse", "Notification", "Stop", "SubagentStop"]

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: scriptPath)
    }

    /// 写入 hook 脚本 + 合并进 ~/.claude/settings.json（先备份）
    @discardableResult
    static func install() -> String {
        let fm = FileManager.default
        let dir = NSString(string: "~/.claude").expandingTildeInPath
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let script = """
        #!/bin/sh
        # JPetRemAI · Claude Code 事件桥（由 App 自动写入）
        exec curl -s -m 0.8 -X POST \(AgentBridge.endpoint) \\
          -H 'Content-Type: application/json' --data-binary @- >/dev/null 2>&1
        """
        do {
            try script.write(toFile: scriptPath, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptPath)
        } catch {
            return "脚本写入失败：\(error.localizedDescription)"
        }

        // 合并 settings.json
        var root: [String: Any] = [:]
        if let data = fm.contents(atPath: settingsPath),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = obj
            let backup = settingsPath + ".jpetbak"
            try? fm.removeItem(atPath: backup)
            try? fm.copyItem(atPath: settingsPath, toPath: backup)
        }

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let cmd = scriptPath
        for event in events {
            var matchers = hooks[event] as? [[String: Any]] ?? []
            let already = matchers.contains { m in
                let inner = m["hooks"] as? [[String: Any]] ?? []
                return inner.contains { ($0["command"] as? String) == cmd }
            }
            if !already {
                matchers.append([
                    "hooks": [["type": "command", "command": cmd]]
                ])
            }
            hooks[event] = matchers
        }
        root["hooks"] = hooks

        do {
            let out = try JSONSerialization.data(
                withJSONObject: root,
                options: [.prettyPrinted, .sortedKeys]
            )
            try out.write(to: URL(fileURLWithPath: settingsPath))
            return "已写入 \(events.count) 个事件"
        } catch {
            return "settings.json 写入失败：\(error.localizedDescription)"
        }
    }

    static func uninstall() {
        try? FileManager.default.removeItem(atPath: scriptPath)
        let fm = FileManager.default
        guard let data = fm.contents(atPath: settingsPath),
              var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any] else { return }
        for (event, value) in hooks {
            guard var matchers = value as? [[String: Any]] else { continue }
            matchers.removeAll { m in
                let inner = m["hooks"] as? [[String: Any]] ?? []
                return inner.contains { ($0["command"] as? String) == scriptPath }
            }
            hooks[event] = matchers
        }
        root["hooks"] = hooks
        if let out = try? JSONSerialization.data(withJSONObject: root,
                                                options: [.prettyPrinted, .sortedKeys]) {
            try? out.write(to: URL(fileURLWithPath: settingsPath))
        }
    }
}
