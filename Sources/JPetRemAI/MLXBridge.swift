// MLXBridge.swift
// Apple MLX 推理引擎生命周期管理 + OpenAI 兼容 API 客户端
// 使用 mlx_lm.server，专为 Apple Silicon 优化（统一内存，零拷贝）
// 与 LlamaBridge 并行存在，GGUF/MLX 模型任意切换
// Python3.12 + mlx + mlx-lm 已内置到 Contents/Resources/python3/

import SwiftUI
import Combine

class MLXBridge: ObservableObject {
    static let shared = MLXBridge()

    private var process: Process?
    private var port: Int = 8081  // 与 llama-server 端口错开
    private var activeChatTask: URLSessionDataTask?
    private let session = URLSession(configuration: {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 300
        return c
    }())

    @Published var isRunning = false
    @Published var serverPID: Int32 = 0
    @Published var currentModel: String? = nil
    @Published var mlxAvailable = false
    @Published var statusText = I18NManager.shared["status.detecting"]

    /// 内置 Python3.12 可执行文件（App bundle 内）
    private let bundledPython: String = {
        Bundle.main.bundlePath + "/Contents/Resources/python3/bin/python3.12"
    }()

    private let modelsDir: String = {
        Bundle.main.bundlePath + "/Contents/Resources/mlx-models"
    }()

    private init() {
        checkEnvironment()
    }

    // MARK: - Environment Detection

    func checkEnvironment() {
        DispatchQueue.global().async { [weak self] in
            guard let self = self else { return }
            let fm = FileManager.default
            let pythonOK = fm.isExecutableFile(atPath: self.bundledPython)

            if pythonOK {
                let mlxResult = self.shell("-c", "from mlx_lm import server; print('OK')")
                let mlxOK = mlxResult.contains("OK")
                DispatchQueue.main.async {
                    self.mlxAvailable = mlxOK
                    self.statusText = mlxOK ? I18NManager.shared["status.mlx_ready"] : I18NManager.shared["status.mlx_error"]
                }
            } else {
                DispatchQueue.main.async { self.statusText = I18NManager.shared["status.py_missing"] }
            }
        }
    }

    // MARK: - Server

    func startServer(modelRepo: String = "") {
        // Allow re-entry: stop existing server first
        stopServer()

        guard FileManager.default.isExecutableFile(atPath: bundledPython) else {
            print("[MLX] ❌ 内置 Python 不可用: \(bundledPython)")
            return
        }

        // 先查找本地已下载的模型
        let repo = modelRepo.isEmpty ? findLocalModel() ?? detectDefaultModel() : modelRepo
        print("[MLX] 启动模型: \(repo)")
        
        // 如果是 hf repo 格式，检查是否已预下载到本地
        let modelPath: String
        if repo.contains("/") {
            let localCacheDir = Bundle.main.bundlePath + "/Contents/Resources/mlx-models/models--" + repo.replacingOccurrences(of: "/", with: "--")
            if FileManager.default.fileExists(atPath: localCacheDir + "/snapshots") {
                modelPath = localCacheDir
                print("[MLX] 使用本地缓存: \(localCacheDir)")
            } else {
                modelPath = repo
            }
        } else {
            modelPath = repo
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bundledPython)
        
        // 设置环境变量：多镜像 fallback + 代理（从用户设置读取）
        let proxy = UserDefaults.standard.string(forKey: "downloadProxy") ?? ""
        var envOverrides: [String: String] = [
            "HF_ENDPOINT": "https://hf-mirror.com",
            "HF_HUB_ENABLE_HF_TRANSFER": "1",
            "NO_PROXY": "localhost,127.0.0.1,::1",
        ]
        if !proxy.isEmpty {
            envOverrides["HTTPS_PROXY"] = proxy
            envOverrides["HTTP_PROXY"] = proxy
        }
        proc.environment = ProcessInfo.processInfo.environment.merging(envOverrides) { (_, new) in new }
        proc.arguments = [
            "-m", "mlx_lm", "server",
            "--model", modelPath,
            "--host", "127.0.0.1",
            "--port", "\(port)",
        ]

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        do {
            try proc.run()
            process = proc
            serverPID = proc.processIdentifier
            currentModel = repo
            print("[MLX] ✅ PID \(serverPID) 端口 \(port)")

            DispatchQueue.global().async { [weak self] in
                guard let self = self else { return }
                let fh = pipe.fileHandleForReading
                while proc.isRunning {
                    let data = fh.availableData
                    if !data.isEmpty, let line = String(data: data, encoding: .utf8) {
                        if line.contains("Uvicorn running") || line.contains("Application startup complete") {
                            DispatchQueue.main.async { self.isRunning = true }
                            print("[MLX] ✅ 就绪")
                        }
                    }
                }
                DispatchQueue.main.async { self.isRunning = false }
            }
        } catch {
            print("[MLX] ❌ 启动失败: \(error)")
        }
    }

    func stopServer() {
        guard let proc = process else { return }
        print("[MLX] 关闭 MLX 服务器...")
        proc.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if proc.isRunning { proc.interrupt() }
        }
        process = nil
        isRunning = false
        serverPID = 0
    }

    private func detectDefaultModel() -> String {
        // 检测 mlx-models/ 下是否已有模型
        let files = (try? FileManager.default.contentsOfDirectory(atPath: modelsDir)) ?? []
        return files.first ?? "mlx-community/Qwen3.5-4B-4bit"
    }
    
    private func findLocalModel() -> String? {
        // 查找 hf-mirror 本地缓存目录
        let cacheBase = Bundle.main.bundlePath + "/Contents/Resources/mlx-models"
        guard let dirs = try? FileManager.default.contentsOfDirectory(atPath: cacheBase) else { return nil }
        for dir in dirs {
            if dir.hasPrefix("models--") {
                // 解析 repo 路径: models--mlx-community--Qwen3.5-4B-4bit → mlx-community/Qwen3.5-4B-4bit
                let repo = dir.replacingOccurrences(of: "models--", with: "").replacingOccurrences(of: "--", with: "/")
                if FileManager.default.fileExists(atPath: cacheBase + "/" + dir + "/snapshots") {
                    return repo
                }
            }
        }
        return nil
    }

    // MARK: - Chat (OpenAI-compatible, same interface as LlamaBridge)

    struct ChatRequest: Codable {
        let messages: [Message]; let stream: Bool
        var temperature: Double = 0.7
        var top_k: Int? = nil
        var top_p: Double? = nil
        var min_p: Double? = nil
        var repeat_penalty: Double? = nil
        var max_tokens: Int? = nil
        var seed: Int? = nil
        struct Message: Codable { let role: String; let content: String }
    }

    struct ChatResponse: Codable {
        let choices: [Choice]
        struct Choice: Codable { let message: Message; struct Message: Codable { let content: String } }
    }

    func chat(prompt: String, system: String, temperature: Double = 0.7,
              topK: Int? = nil, topP: Double? = nil, minP: Double? = nil,
              repeatPenalty: Double? = nil, maxTokens: Int? = nil, seed: Int? = nil,
              completion: @escaping (String?) -> Void) {
        guard isRunning else {
            print("[MLX] ⚠️ 服务器未运行")
            completion(nil)
            return
        }

        let url = URL(string: "http://127.0.0.1:\(port)/v1/chat/completions")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 120

        let body = ChatRequest(
            messages: [.init(role: "system", content: system),
                       .init(role: "user", content: prompt)],
            stream: false, temperature: temperature,
            top_k: topK, top_p: topP, min_p: minP,
            repeat_penalty: repeatPenalty, max_tokens: maxTokens, seed: seed)

        do {
            req.httpBody = try JSONEncoder().encode(body)
        } catch {
            completion(nil); return
        }

        let start = Date()
        let task = session.dataTask(with: req) { [weak self] data, _, error in
            self?.activeChatTask = nil
            let elapsed = Date().timeIntervalSince(start)
            guard let data = data, error == nil,
                  let resp = try? JSONDecoder().decode(ChatResponse.self, from: data),
                  let text = resp.choices.first?.message.content else {
                let ms = Int(elapsed * 1000)
                print("[MLX] ❌ \(ms)ms: \(error?.localizedDescription ?? "解析失败")")
                completion(nil); return
            }
            let ms = Int(elapsed * 1000)
            print("[MLX] ✅ \(ms)ms: \(text.prefix(80))")
            completion(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        activeChatTask = task
        task.resume()
    }

    /// Cancel active chat request
    func stopChat() {
        activeChatTask?.cancel()
        activeChatTask = nil
    }

    // MARK: - Shell helper (uses bundled Python3)

    private func shell(_ args: String...) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bundledPython)
        proc.arguments = args
        let pipe = Pipe(); proc.standardOutput = pipe; proc.standardError = pipe
        try? proc.run()
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
