// JavaBridge.swift
// ShimejiEE 宠物引擎 — TCP Socket 通信

import Foundation

/// 启动时自动召唤的角色（可多选）
enum DefaultPets {
    /// 以逗号串联存储，兼容中文名
    static let storageKey = "defaultPetNames"
    /// 首次安装时的默认值
    static let fallback = "蕾姆,初音未来"

    static var raw: String {
        UserDefaults.standard.string(forKey: storageKey) ?? fallback
    }

    static var names: [String] { parse(raw) }

    static func parse(_ value: String) -> [String] {
        value.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func join(_ names: [String]) -> String {
        names.joined(separator: ",")
    }
}

final class JavaBridge {
    static let shared = JavaBridge()

    private let host = "127.0.0.1"
    private var port: UInt16 = 17521
    private var process: Process?
    private var processPid: Int32 = 0
    var engineReady: Bool { _engineReady }
    private var _engineReady = false
    private var engineStopRequested = false

    private init() {}

    func startEngine() {
        engineStopRequested = false
        let res = Bundle.main.bundlePath + "/Contents/Resources"
        let javaBin = Bundle.main.bundlePath + "/Contents/Java/Home/bin/java"
        let libPath = res + "/lib"

        guard FileManager.default.fileExists(atPath: res + "/StartupLoader.class") else {
            print("[Bridge] ❌ StartupLoader.class 未找到"); return
        }

        // Sync language to ShimejiEE engine
        let lang = UserDefaults.standard.string(forKey: "userLanguage") ?? "en-US"
        let settingsPath = res + "/conf/settings.properties"
        if var props = try? String(contentsOfFile: settingsPath, encoding: .utf8) {
            props = props.replacingOccurrences(
                of: "Language=.*",
                with: "Language=" + lang,
                options: .regularExpression
            )
            try? props.write(toFile: settingsPath, atomically: true, encoding: .utf8)
            print("[Bridge] 🌐 Engine language → " + lang)
        }

        killExistingJavas()
        Thread.sleep(forTimeInterval: 0.2)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: javaBin)
        proc.arguments = [
            "-noverify",
            // 堆压到 300MB 以内(22 要求):Xmx 硬顶 + 非堆收紧(CodeCache 默认 240m 太肥)
            "-Xmx300m", "-Xms64m",
            "-XX:ReservedCodeCacheSize=48m",
            "-XX:MaxMetaspaceSize=96m",
            "-XX:MaxDirectMemorySize=64m",
            "-XX:G1PeriodicGCInterval=60000",
            "-Dapple.awt.UIElement=true",
            "-Dapple.laf.useScreenMenuBar=true",
            "-Dsun.java2d.opengl=true",
            "-Dapple.awt.graphics.UseQuartz=true",
            "-Djava.awt.headless=false",
            "-Dfile.encoding=UTF-8",
            "-Duser.dir=" + res,
            "-Djava.library.path=" + libPath,
            "-cp",
            ".:ShimejiEE.jar:flatlaf-3.5.1.jar:lib/*",
            "StartupLoader"
        ]
        proc.currentDirectoryURL = URL(fileURLWithPath: res)

        let logDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/JPetRemAI")
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        let logFile = logDir.appendingPathComponent("shimeji.log")
        if FileManager.default.fileExists(atPath: logFile.path) {
            try? FileManager.default.removeItem(at: logFile)
        }
        FileManager.default.createFile(atPath: logFile.path, contents: nil)
        if let fh = FileHandle(forWritingAtPath: logFile.path) {
            proc.standardOutput = fh
            proc.standardError = fh
        }

        do {
            try proc.run()
            process = proc
            processPid = proc.processIdentifier
            print("[Bridge] ✅ PID \(proc.processIdentifier)")

            DispatchQueue.global().async { [weak self] in
                proc.waitUntilExit()
                print("[Bridge] ⚠️ Java 引擎已退出 (code: \(proc.terminationStatus))")
                guard let self = self else { return }
                self._engineReady = false
                if !self.engineStopRequested {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .engineExited, object: nil)
                    }
                }
            }

            DispatchQueue.global().async { [weak self] in
                var ready = false
                let deadline = Date().addingTimeInterval(10)
                while Date() < deadline && !ready {
                    Thread.sleep(forTimeInterval: 0.3)
                    if let resp = self?.send("ping"), resp.hasPrefix("pong") {
                        ready = true
                    }
                }
                self?._engineReady = ready
                if ready {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .engineReady, object: nil)
                    }
                }
                print(ready ? "[Bridge] ✅ 引擎就绪" : "[Bridge] ⚠️ 超时 (10s)")
            }
        } catch {
            print("[Bridge] ❌ 启动失败: \(error)")
        }
    }

    func stopEngine() {
        engineStopRequested = true
        process?.terminate()
        process = nil
        // 兜底：确保本机所有 JPetRemAI 引擎进程都被收掉，避免下次启动时桌面上多出一只
        killExistingJavas()
    }

    /// 写入引擎启动时加载哪些角色（ActiveShimeji，URL 编码、以 / 分隔）
    /// 必须在 startEngine 之前调用；空数组表示一只都不加载
    func applyActiveCharacters(_ names: [String]) {
        let res = Bundle.main.bundlePath + "/Contents/Resources"
        let settingsPath = res + "/conf/settings.properties"
        guard var props = try? String(contentsOfFile: settingsPath, encoding: .utf8) else { return }

        let encoded = names
            .map { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0 }
            .map { $0 + "/" }
            .joined()

        if props.range(of: "ActiveShimeji=.*", options: .regularExpression) != nil {
            props = props.replacingOccurrences(
                of: "ActiveShimeji=.*",
                with: "ActiveShimeji=" + encoded,
                options: .regularExpression
            )
        } else {
            if !props.hasSuffix("\n") { props += "\n" }
            props += "ActiveShimeji=" + encoded + "\n"
        }
        try? props.write(toFile: settingsPath, atomically: true, encoding: .utf8)
        print("[Bridge] 🎭 ActiveShimeji → \(names.isEmpty ? "(none)" : names.joined(separator: ","))")
    }

    /// 分裂开关:改 conf/behaviors.xml 里 SplitIntoTwo 的随机频率（开=50 / 关=0）。
    /// 必须在 startEngine 之前调用；运行中切换需重启 App（引擎启动时才读 behaviors.xml）。
    /// 右键菜单的「分裂」不受此开关影响(它走 act: 命令,手动触发始终可用)。
    /// 分裂开关:改 conf/behaviors.xml 里 SplitIntoTwo 的随机频率(开=50 / 关=0)。
    /// ⚠️ behaviors.xml 是引擎启动时加载进内存的,运行中改磁盘不生效(实测 bug:
    /// 关闭后宠物照样分裂)——所以改完文件后若引擎在跑,重启引擎热生效。
    /// App 启动链在 startEngine 之前调用本方法,此时引擎未跑,不会多一次重启。
    func applySplitSetting(enabled: Bool) {
        let path = Bundle.main.bundlePath + "/Contents/Resources/conf/behaviors.xml"
        guard let xml = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let freq = enabled ? "50" : "0"
        // 容忍 Name 与 Frequency 之间有其他属性
        let updated = xml.replacingOccurrences(
            of: "(<Behavior Name=\"SplitIntoTwo\"[^>]*?Frequency=\")[0-9]+(\")",
            with: "$1\(freq)$2",
            options: .regularExpression, range: xml.startIndex..<xml.endIndex
        )
        guard updated != xml else { return }
        try? updated.write(toFile: path, atomically: true, encoding: .utf8)
        print("[Bridge] 🧬 SplitIntoTwo Frequency → \(freq)")
        // 引擎在跑 → 重启热生效(宠物会闪断重召)
        if process != nil {
            stopEngine()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.startEngine()
            }
        }
    }

    /// Set engine language + restart if running
    func setLanguage(_ langCode: String) {
        let res = Bundle.main.bundlePath + "/Contents/Resources"
        let settingsPath = res + "/conf/settings.properties"
        if var props = try? String(contentsOfFile: settingsPath, encoding: .utf8) {
            props = props.replacingOccurrences(
                of: "Language=.*",
                with: "Language=" + langCode,
                options: .regularExpression
            )
            try? props.write(toFile: settingsPath, atomically: true, encoding: .utf8)
        }
        // Restart engine to apply new language
        applyActiveCharacters(DefaultPets.names)
        stopEngine()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.startEngine()
        }
        print("[Bridge] 🌐 Language set → " + langCode + " (restarting engine)")
    }

    /// 发送命令 — 每次新建 TCP 连接（匹配 ShimejiClient 协议）
    /// 返回服务器响应字符串，失败返回 nil
    func send(_ cmd: String) -> String? {
        let s = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { print("[Bridge] socket() 失败"); return nil }
        defer { Darwin.close(s) }

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr(host)

        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard r == 0 else { return nil }

        var tv = timeval(tv_sec: 0, tv_usec: 600_000)   // 0.6s(原 2s 会拖死轮询线程)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let data = (cmd + "\n").data(using: .utf8) ?? Data()
        _ = data.withUnsafeBytes { Darwin.write(s, $0.baseAddress!, data.count) }

        var buf = [UInt8](repeating: 0, count: 8192)
        let n = Darwin.read(s, &buf, 8192)
        if n > 0, let resp = String(data: Data(buf[0..<n]), encoding: .utf8) {
            let t = resp.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
            if !t.isEmpty { print("[Bridge ←] \(t.prefix(200))") }
            return t
        }
        return nil
    }

    @available(*, deprecated, message: "use send(_:) which returns String?")
    func sendCommand(_ cmd: String) -> Bool {
        return send(cmd) != nil
    }

    private func killExistingJavas() {
        // 关键：不限定 bundle 路径。桌面版、构建目录版、旧副本可能同时存在，
        // 旧引擎残留会在桌面上多留一只角色，看起来就像「启动召唤了两只」。
        // 用「JPetRemAI ... StartupLoader」模式可覆盖任意路径的引擎进程。
        for pattern in ["JPetRemAI.*StartupLoader", "JPetRemAI.*ShimejiEE\\.jar"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            p.arguments = ["-9", "-f", pattern]
            try? p.run()
            p.waitUntilExit()
        }
    }
}

extension Notification.Name {
    static let engineReady = Notification.Name("engineReady")
    static let engineExited = Notification.Name("engineExited")
}
