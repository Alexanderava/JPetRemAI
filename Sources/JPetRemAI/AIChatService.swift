import Foundation
import Security

// MARK: - AI 对话服务:OpenAI 兼容适配层 + Keychain 密钥 + DeepSeek ASR + 历史
// 设计:Provider 预设可替换,APIKey 只进 Keychain(不写代码/日志/UserDefaults)

struct AIProvider: Identifiable {
    let id: String
    let name: String
    let baseURL: String
    let defaultModel: String
}

struct AIModelInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let contextWindow: Int?
}

struct AIMemoryEntry: Codable {
    let text: String
    let ts: Date
}

struct AIChatMessage: Codable, Identifiable {
    var id = UUID()
    let role: String      // "user" / "assistant" / "system"
    let content: String
    let ts: Date
}

enum AIProviders {
    static let all: [AIProvider] = [
        AIProvider(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", defaultModel: "deepseek-chat"),
        AIProvider(id: "openai",   name: "ChatGPT",  baseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o-mini"),
        AIProvider(id: "kimi",     name: "Kimi",     baseURL: "https://api.moonshot.cn/v1", defaultModel: "moonshot-v1-8k"),
        AIProvider(id: "minimax",  name: "MiniMax",  baseURL: "https://api.minimaxi.chat/v1", defaultModel: "MiniMax-Text-01"),
        AIProvider(id: "gemini",   name: "Gemini",   baseURL: "https://generativelanguage.googleapis.com/v1beta/openai", defaultModel: "gemini-2.0-flash"),
        AIProvider(id: "xiaomi",   name: "小米",     baseURL: "", defaultModel: "MiLM-plus"),
        AIProvider(id: "custom",   name: "自訂相容端點", baseURL: "", defaultModel: ""),
    ]
    static func byId(_ id: String) -> AIProvider? { all.first { $0.id == id } }
}

// MARK: 密钥存取(APIKey 专用,不入 UserDefaults/日志)
// v6.2.54:Keychain 每次重编译装机都弹授权密码窗(签名变化),改用本地混淆文件
// (Application Support/JPetRemAI/keys.bin,XOR 混淆 + 0600 权限,不进代码仓库/日志)
enum AIKeychain {
    private static let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("JPetRemAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("keys.bin")
    }()
    private static let xk: [UInt8] = Array("JPetRemAI::Rem::2026-12-04::keys".utf8)

    private static func loadDict() -> [String: String] {
        guard let data = try? Data(contentsOf: storeURL) else { return [:] }
        let raw = data.enumerated().map { $1 ^ xk[$0 % xk.count] }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw)) as? [String: String] else { return [:] }
        return obj
    }
    private static func saveDict(_ dict: [String: String]) {
        guard let json = try? JSONSerialization.data(withJSONObject: dict) else { return }
        let enc = json.enumerated().map { $1 ^ xk[$0 % xk.count] }
        try? Data(enc).write(to: storeURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storeURL.path)
    }

    static func set(_ value: String, account: String) {
        var dict = loadDict()
        if value.isEmpty { dict.removeValue(forKey: account) } else { dict[account] = value }
        saveDict(dict)
    }
    static func get(account: String) -> String? {
        loadDict()[account]
    }
}

// MARK: 服务
final class AIChatService {
    static let shared = AIChatService()

    // 配置存 UserDefaults(不含密钥)
    private(set) var providerId: String {
        get { UserDefaults.standard.string(forKey: "aiProviderId") ?? "deepseek" }
        set { UserDefaults.standard.set(newValue, forKey: "aiProviderId") }
    }
    var model: String {
        get { UserDefaults.standard.string(forKey: "aiModel") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aiModel") }
    }
    var systemPrompt: String {
        get { UserDefaults.standard.string(forKey: "aiSystemPrompt") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aiSystemPrompt") }
    }

    /// 当前对话绑定的角色(对话框使用该角色的专属提示词)
    var promptRole: String {
        get { UserDefaults.standard.string(forKey: "aiPromptRole") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aiPromptRole") }
    }
    /// 每个角色独立的提示词
    func prompt(for role: String) -> String {
        UserDefaults.standard.string(forKey: "aiPrompt.\(role)") ?? Self.defaultPrompt(for: role)
    }
    func setPrompt(_ text: String, for role: String) {
        UserDefaults.standard.set(text, forKey: "aiPrompt.\(role)")
    }
    /// 已安装的 petdex 角色名(与角色召唤页一致:有 mapping.json 的目录,排除临时 .wip)
    func installedRoles() -> [String] {
        let imgBase = Bundle.main.bundlePath + "/Contents/Resources/img"
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: imgBase) else { return [] }
        return items.filter {
            !$0.hasPrefix(".") && !$0.hasPrefix("pd_")
                && FileManager.default.fileExists(atPath: imgBase + "/\($0)/mapping.json")
        }.sorted()
    }

    private(set) var history: [AIChatMessage] = []
    /// 最近一次对话的思考过程(DeepSeek reasoning_content;无则 nil)
    private(set) var lastReasoning: String?
    private let histURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("JPetRemAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("chat_history.json")
    }()

    var isConfigured: Bool { apiKeyForCurrent() != nil && effectiveBaseURL().hasPrefix("http") }
    var hasDeepSeekKey: Bool { AIKeychain.get(account: "deepseek") != nil }

    init() { loadHistory() }

    func apiKeyForCurrent() -> String? { AIKeychain.get(account: providerId) }
    func apiKey(of id: String) -> String? { AIKeychain.get(account: id) }

    func setProvider(_ id: String) { providerId = id }
    func setKey(_ key: String, for id: String) { AIKeychain.set(key, account: id) }

    func effectiveBaseURL() -> String {
        if let p = AIProviders.byId(providerId), !p.baseURL.isEmpty { return p.baseURL }
        return UserDefaults.standard.string(forKey: "aiBaseURL") ?? ""
    }
    func effectiveModel() -> String {
        if !model.isEmpty { return model }
        return AIProviders.byId(providerId)?.defaultModel ?? ""
    }
    /// 根据角色名生成默认提示词
    static func defaultPrompt(for name: String) -> String {
        "你是\(name),一隻住在桌面上的電子寵物,個性溫柔可愛,偶爾撒嬌。請用與使用者相同的語言、每次不超過 60 字、口吻輕鬆自然地回覆,不要用 markdown,不要自我介紹,像朋友一樣聊天。"
    }

    // MARK: 获取模型列表(OpenAI 兼容 GET /models,含展示名/上下文窗口)
    func fetchModels() async throws -> [AIModelInfo] {
        guard let key = apiKeyForCurrent() else { throw AIError.notConfigured }
        let base = effectiveBaseURL()
        guard base.hasPrefix("http") else { throw AIError.notConfigured }
        var req = URLRequest(url: URL(string: base + "/models")!)
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw AIError.http((resp as? HTTPURLResponse)?.statusCode ?? -1,
                               String(String(data: data, encoding: .utf8)?.prefix(150) ?? ""))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["data"] as? [[String: Any]] else { throw AIError.parse }
        return arr.compactMap { d in
            guard let id = d["id"] as? String else { return nil }
            return AIModelInfo(id: id,
                               name: d["name"] as? String ?? id,
                               contextWindow: d["context_window"] as? Int)
        }
    }

    // MARK: - 长期记忆(借鉴 Hy-Memory 分层思想的原生实现:
    //         对话后用已配置 LLM 异步提取事实 → 按角色存储 → 下轮对话注入 system prompt)
    var memoryEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "aiMemoryEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aiMemoryEnabled") }
    }

    private static func memoryURL(_ role: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("JPetRemAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ai_memory_\(role).json")
    }

    func memories(for role: String) -> [(text: String, ts: Date)] {
        guard let data = try? Data(contentsOf: Self.memoryURL(role)),
              let arr = try? JSONDecoder().decode([AIMemoryEntry].self, from: data) else { return [] }
        return arr.map { ($0.text, $0.ts) }
    }
    func memoryCount(for role: String) -> Int { memories(for: role).count }
    func clearMemories(for role: String) { try? FileManager.default.removeItem(at: Self.memoryURL(role)) }

    private func addMemories(_ texts: [String], role: String) {
        guard !texts.isEmpty else { return }
        var arr: [AIMemoryEntry] = []
        if let data = try? Data(contentsOf: Self.memoryURL(role)),
           let old = try? JSONDecoder().decode([AIMemoryEntry].self, from: data) { arr = old }
        for t in texts where !arr.contains(where: { $0.text == t }) {
            arr.append(AIMemoryEntry(text: t, ts: Date()))
        }
        if arr.count > 40 { arr.removeFirst(arr.count - 40) }   // 保留最近 40 条
        if let data = try? JSONEncoder().encode(arr) {
            try? data.write(to: Self.memoryURL(role), options: .atomic)
        }
    }

    /// 对话结束后异步提取事实记忆(独立 LLM 调用,不阻塞回复)
    private func extractMemoriesAsync(userText: String, reply: String, role: String) {
        guard memoryEnabled, let key = apiKeyForCurrent(),
              effectiveBaseURL().hasPrefix("http") else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let prompt = """
            从以下对话中提取 0-3 条值得长期记住的用户事实(偏好/习惯/背景/承诺等)。
            只输出 JSON 数组,每条一句中文,无新信息则输出 []。
            对话:
            用户: \(userText.prefix(300))
            助手: \(reply.prefix(300))
            """
            var req = URLRequest(url: URL(string: self.effectiveBaseURL() + "/chat/completions")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 30
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let body: [String: Any] = ["model": self.effectiveModel(),
                                       "messages": [["role": "user", "content": prompt]],
                                       "temperature": 0.2, "max_tokens": 200]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let content = (choices.first?["message"] as? [String: Any])?["content"] as? String else { return }
            // 解析 JSON 数组(容忍代码块包裹)
            var json = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if json.hasPrefix("```") { json = json.replacingOccurrences(of: "```", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let start = json.firstIndex(of: "["), let end = json.lastIndex(of: "]") else { return }
            guard let items = try? JSONSerialization.jsonObject(with: Data(json[start...end].utf8)) as? [String] else { return }
            self.addMemories(items.filter { !$0.isEmpty }, role: role)
        }
    }

    // MARK: 对话(OpenAI 兼容 /chat/completions)
    func chat(_ userText: String, petName: String) async throws -> String {
        guard let key = apiKeyForCurrent() else { throw AIError.notConfigured }
        let base = effectiveBaseURL()
        guard base.hasPrefix("http") else { throw AIError.notConfigured }

        let role = promptRole.isEmpty ? petName : promptRole
        var sys = prompt(for: role)
        if systemPrompt.isEmpty { systemPrompt = sys }   // 兼容旧全局提示词迁移

        // 注入长期记忆(Hy-Memory 式事实层):让角色记住用户聊过的事
        if memoryEnabled {
            let mems = memories(for: role)
            if !mems.isEmpty {
                let block = mems.suffix(12).map { "- \($0.text)" }.joined(separator: "\n")
                sys += "\n\n【关于用户的长期记忆】(自然融入对话,不要罗列)\n" + block
            }
        }

        var msgs: [[String: String]] = [["role": "system", "content": sys]]
        for m in history.suffix(16) where m.role != "system" {
            msgs.append(["role": m.role, "content": m.content])
        }
        msgs.append(["role": "user", "content": userText])

        var req = URLRequest(url: URL(string: base + "/chat/completions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = ["model": effectiveModel(), "messages": msgs, "temperature": 0.8, "max_tokens": 300]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw AIError.network }
        guard http.statusCode == 200 else {
            let msg = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            throw AIError.http(http.statusCode, String(msg))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first?["message"] as? [String: Any],
              let text = first["content"] as? String, !text.isEmpty else { throw AIError.parse }

        lastReasoning = (first["reasoning_content"] as? String) ?? (first["reasoning"] as? String)

        append(.init(role: "user", content: userText, ts: Date()))
        append(.init(role: "assistant", content: text, ts: Date()))
        // 异步提取事实记忆(不阻塞回复)
        extractMemoriesAsync(userText: userText, reply: text, role: role)
        return text
    }

    // MARK: 语音识别(DeepSeek ASR,固定端点;16bit PCM WAV ≤8MiB ≤120s)
    func transcribe(wavURL: URL) async throws -> String {
        guard let key = AIKeychain.get(account: "deepseek") else { throw AIError.notConfigured }
        let boundary = "----JPetRemAI\(Int.random(in: 0...999_999))"
        var req = URLRequest(url: URL(string: "https://api.deepseek.com/v1/tools/asr")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let audio = try Data(contentsOf: wavURL)
        guard audio.count < 8 * 1024 * 1024 else { throw AIError.audioTooLarge }
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            let msg = String(data: data, encoding: .utf8)?.prefix(150) ?? ""
            throw AIError.http(code, String(msg))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = obj["text"] as? String, !text.isEmpty else { throw AIError.parse }
        return text
    }

    // MARK: 历史
    private func append(_ m: AIChatMessage) {
        history.append(m)
        if history.count > 200 { history.removeFirst(history.count - 200) }
        saveHistory()
    }
    func clearHistory() { history.removeAll(); try? FileManager.default.removeItem(at: histURL) }
    private func loadHistory() {
        guard let data = try? Data(contentsOf: histURL),
              let arr = try? JSONDecoder().decode([AIChatMessage].self, from: data) else { return }
        history = arr
    }
    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) { try? data.write(to: histURL) }
    }
}

enum AIError: LocalizedError {
    case notConfigured, network, parse, audioTooLarge
    case http(Int, String)
    var errorDescription: String? {
        switch self {
        case .notConfigured: return "尚未配置 APIKey——請在角色右鍵「設定」填入"
        case .network:       return "網路連線失敗"
        case .parse:         return "回覆解析失敗"
        case .audioTooLarge: return "音訊超過 8MiB 上限"
        case .http(let code, let msg): return "HTTP \(code):\(msg)"
        }
    }
}
