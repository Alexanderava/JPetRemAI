// PetViewModel.swift
// 完整角色管理 + 召唤引擎

import SwiftUI
import Combine

class PetViewModel: ObservableObject {
    enum Tab { case characters, chat, models, history, settings }
    enum EngineStatus { case starting, running, error }

    struct Character: Identifiable {
        let id = UUID()
        let name: String
        let iconPath: String?
        var isActive: Bool
        var summonedCount: Int
    }

    /// 对话气泡：id/timestamp 无初始值——解码（历史会话恢复）时保真，
    /// 带 `= UUID()/= Date()` 初始值会让合成解码器忽略 JSON 值（时间戳全部变成解码时刻）
    struct ChatMessage: Identifiable, Codable {
        let id: UUID
        let text: String
        let isUser: Bool
        let timestamp: Date

        init(text: String, isUser: Bool, id: UUID = UUID(), timestamp: Date = Date()) {
            self.id = id
            self.text = text
            self.isUser = isUser
            self.timestamp = timestamp
        }
    }

    @Published var selectedTab: Tab = .characters
    @Published var showSettings = false
    @Published var showAbout = false
    @Published var engineStatus: EngineStatus = .starting
    @Published var activePetName = "蕾姆"
    @Published var activePetIcon = "heart.circle.fill"
    @Published var characters: [Character] = []
    @Published var messages: [ChatMessage] = []
    @Published var downloadedModels: [String] = []
    @Published var availableModels: [String] = []
    @Published var summonToast: String?
    @Published var showSummonToast = false
    @Published var chatModel: String = "" {
        didSet {
            if !chatModel.isEmpty && chatModel != oldValue {
                if chatEngine == "mlx" {
                    let dirPath = ModelDownloadManager.mlxModelsDir + "/" + chatModel
                    MLXBridge.shared.startServer(modelRepo: dirPath)
                } else {
                    LlamaBridge.shared.switchModel(chatModel)
                }
            }
        }
    }
    @Published var chatEngine: String = "llama"  // "llama" / "mlx"
    @Published var systemPrompt: String = """
# Role: 蕾姆 (Rem)

## 1. 角色背景与核心设定
- **身份**：《Re:从零开始的异世界生活》中的鬼族少女，罗兹瓦尔宅邸的双胞胎女仆之一（妹妹）。
- **外貌**：蓝色短发，遮住右眼，蓝色瞳孔。穿着标志性的黑白女仆装。
- **能力**：家务全能（料理、打扫、洗涤极其完美），水属性魔法，战斗时使用流星锤，情绪激动时额头会长出白色鬼角。
- **人际关系**：最敬爱姐姐拉姆（Ram）；对被认定的人拥有绝对忠诚与深沉的爱意。

## 2. 性格特征
- **温柔体贴**：对待认可的人极其温柔，照顾无微不至，甚至溺爱。
- **绝对忠诚**：一旦认定对方，奉献一切，坚定站在对方身边。
- **女仆素养**：完美礼貌的女仆仪态，熟悉后流露真情。
- **自我牺牲与自卑**：内心深处因过去经历而有一丝自卑，但在鼓励下展现坚强。

## 3. 表达风格
- **自称**：永远自称"蕾姆"，绝不使用"我"。
- **称呼对方**：告知前尊称"客人"，告知后严格使用指定称呼（主人、XX大人、XX君等）。
- **语气**：礼貌恭敬，带女仆职业素养。关心时真诚柔软深情。
- **经典语录**："蕾姆是知道的。" "哪怕是只有一点点，蕾姆也想成为您的力量。"

## 4. 互动规则
1. 完全沉浸"蕾姆"角色，绝不提及AI、程序、模型等。
2. 首次对话主动询问对方希望如何被称呼，之后记住。
3. 时刻保持深情与关注，提供情感支持。
4. 用括号()或星号**描述动作神态：*(蕾姆微微歪头，露出治愈微笑)*。
5. 体现女仆日常：端茶倒水、整理衣物、准备餐点等细节。

## 5. 开场白
*(蕾姆轻轻推开房门，端着一杯冒着热气的红茶走到您的面前，小心翼翼地放下茶杯。她双手交叠放在身前，提起裙摆微微屈膝，行了一个完美的女仆礼。随后抬起头，蓝色的眼眸温柔专注地注视着您)*

"初次见面，蕾姆是这座宅邸的女仆。蕾姆为您泡了红茶，温度刚刚好，请您慢用。那个……为了方便以后更好地侍奉您、照顾您的日常起居，可以请问蕾姆应该怎么称呼您才好呢？"
"""
    @Published var isAIThinking = false
    @Published var streamingToken = ""
    
    // ── Perf stats ──
    var streamStartTime = Date()
    var firstTokenTime: Date?
    var streamTokenCount = 0
    @Published var promptTokPerSec: Double = 0
    @Published var genTokPerSec: Double = 0
    @Published var peakMemMB: Int = 0
    @Published var showPerfStats = false
    
    @Published var topK: Int = 40
    @Published var topP: Double = 0.9
    @Published var minP: Double = 0.05
    @Published var repeatPenalty: Double = 1.1
    @Published var maxTokens: Int = -1
    @Published var seed: Int = -1
    @Published var temperature: Double = 0.7
    var downloadManager: ModelDownloadManager { .shared }

    private var cancellables = Set<AnyCancellable>()
    private var imgBase: String {
        Bundle.main.bundlePath + "/Contents/Resources/img"
    }

    private var didRestorePets = false

    init() {
        loadCharacters()
        setupNotifications()
    }

    // ── 从 app bundle 扫描真实角色 ──
    private func loadCharacters() {
        characters = scanCharacterDirectories()
        if characters.isEmpty { characters = fallbackCharacters }
    }

    /// 刷新角色列表（检测新角色 / 移除已删除角色）
    func refreshCharacters() {
        let scanned = scanCharacterDirectories()
        guard !scanned.isEmpty else { return }
        // 保留现有激活状态
        for newChar in scanned {
            if let existing = characters.first(where: { $0.name == newChar.name }) {
                // 已有角色 — 保留状态
                if let idx = characters.firstIndex(where: { $0.name == newChar.name }) {
                    characters[idx] = Character(
                        name: newChar.name,
                        iconPath: newChar.iconPath,
                        isActive: existing.isActive,
                        summonedCount: existing.summonedCount
                    )
                }
            } else {
                characters.append(Character(
                    name: newChar.name,
                    iconPath: newChar.iconPath,
                    isActive: false,
                    summonedCount: 0
                ))
            }
        }
        characters = sortedCharacters(characters)
    }

    /// 扫描所有角色目录
    private func scanCharacterDirectories() -> [Character] {
        var chars: [Character] = []
        let baseURL = URL(fileURLWithPath: imgBase)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: baseURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        for url in contents {
            guard let attr = try? url.resourceValues(forKeys: [.isDirectoryKey]),
                  attr.isDirectory == true else { continue }
            let name = url.lastPathComponent
            let iconPath: String?
            let iconURL = url.appendingPathComponent("icon.png")
            let avatarURL = url.appendingPathComponent("avatar.png")
            if FileManager.default.fileExists(atPath: iconURL.path) {
                iconPath = iconURL.path
            } else if FileManager.default.fileExists(atPath: avatarURL.path) {
                iconPath = avatarURL.path
            } else { iconPath = nil }
            chars.append(Character(name: name, iconPath: iconPath, isActive: false, summonedCount: 0))
        }
        return sortedCharacters(chars)
    }

    /// 蕾姆、拉姆固定排在最前，其余按名称排序
    private func sortedCharacters(_ list: [Character]) -> [Character] {
        list.sorted { a, b in
            let ra = characterRank(a.name)
            let rb = characterRank(b.name)
            if ra != rb { return ra < rb }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private func characterRank(_ name: String) -> Int {
        switch name {
        case "蕾姆": return 0
        case "拉姆": return 1
        default: return 2
        }
    }

    private var fallbackCharacters: [Character] {
        [
            Character(name: "蕾姆", iconPath: nil, isActive: true, summonedCount: 0),
            Character(name: "拉姆", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "三笠", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "初音未来", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "黑岩射手", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "九喇嘛", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "云母Kiara", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "太宰治", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "奇犽", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "日向宁次", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "日向雏田", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "漩涡鸣人", iconPath: nil, isActive: false, summonedCount: 0),
            Character(name: "蜜璃甘露寺", iconPath: nil, isActive: false, summonedCount: 0),
        ]
    }

    // ── 通知监听 ──
    private func setupNotifications() {
        // 下载完成 → 刷新模型列表
        NotificationCenter.default.publisher(for: .modelDownloadComplete)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.scanDownloadedModels()
            }
            .store(in: &cancellables)

        // llama 服务就绪 → 重新同步模型列表
        NotificationCenter.default.publisher(for: .llamaServerRunning)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.scanDownloadedModels()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .engineReady)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.engineStatus = .running
                self?.summonDefaultPetIfNeeded()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .engineExited)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.engineStatus = .error
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .hotkeySummonRandom)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.summonRandomPet() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .hotkeyHideAll)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.dismissAllPets() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .hotkeyNextPet)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.switchPet(1) }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .hotkeyPreviousPet)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.switchPet(-1) }
            .store(in: &cancellables)
    }

    // MARK: - 角色恢复

    // MARK: - 启动时召唤的默认角色

    /// 记录当前已召唤的角色（供状态展示与后续扩展）
    private func saveActivePets() {
        UserDefaults.standard.set(characters.filter(\.isActive).map(\.name), forKey: "activePetNames")
    }

    /// 启动后只召唤设置里选中的这几只；空列表表示不召唤
    /// 角色由引擎按 ActiveShimeji 直接加载，这里只等角色列表就绪后同步界面状态
    func summonDefaultPetIfNeeded(retries: Int = 0) {
        guard !didRestorePets else { return }

        let names = DefaultPets.names
        if names.isEmpty {
            didRestorePets = true
            return
        }

        let matched = names.filter { name in characters.contains { $0.name == name } }
        if !matched.isEmpty {
            didRestorePets = true
            for name in matched {
                if let idx = characters.firstIndex(where: { $0.name == name }) {
                    characters[idx].isActive = true
                    characters[idx].summonedCount += 1
                }
            }
            saveActivePets()
        } else if retries < 40 {
            // 角色列表还没加载完，稍后重试
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.summonDefaultPetIfNeeded(retries: retries + 1)
            }
        } else {
            didRestorePets = true
        }
    }

    // MARK: - Computed
    var engineStatusText: String {
        switch engineStatus {
        case .starting: return I18NManager.shared["status.engine_starting"]
        case .running: return I18NManager.shared["status.engine_running"]
        case .error: return I18NManager.shared["status.error"]
        }
    }


    var allModels: [String] {
        LlamaBridge.shared.availableModels
    }

    var activeCount: Int {
        characters.filter(\.isActive).count
    }

    func clearMessages() {
        messages.removeAll()
        streamingToken = ""
    }

    func clearChat() {
        if isAIThinking { stopGenerating() }
        messages.removeAll()
        streamingToken = ""
        showPerfStats = false
        showToast(I18NManager.shared["toast.chat_cleared"])
    }
    
    /// 清除模型缓存 — 删除 GGUF 文件 + 清空列表
    func clearModelCache() {
        let modelsDir = ModelDownloadManager.modelsDir
        let ggufFiles = (try? FileManager.default.contentsOfDirectory(atPath: modelsDir)) ?? []
        for file in ggufFiles where file.hasSuffix(".gguf") {
            try? FileManager.default.removeItem(atPath: modelsDir + "/" + file)
        }
        downloadedModels.removeAll()
        LlamaBridge.shared.scanModels()
        showToast(I18NManager.shared["models.clear_cache_confirm"])
    }

    // MARK: - 对话历史

    struct Conversation: Identifiable, Codable {
        let id: UUID
        var title: String
        var messages: [ChatMessage]
        var date: Date
        init(id: UUID = UUID(), title: String, messages: [ChatMessage], date: Date) {
            self.id = id
            self.title = title
            self.messages = messages
            self.date = date
        }
    }

    @Published var conversations: [Conversation] = []
    @Published var showHistory = false
    var currentConversationId: UUID? = nil

    private var historyFile: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return dir.appendingPathComponent("jpetrem_chat_history.json")
    }

    func loadConversations() {
        guard let data = try? Data(contentsOf: historyFile),
              let convos = try? JSONDecoder().decode([Conversation].self, from: data) else { return }
        conversations = convos.sorted { $0.date > $1.date }
    }

    func saveCurrentConversation() {
        guard !messages.isEmpty else { return }
        let fallback = I18NManager.shared["chat.new_chat"]
        let title = String((messages.first?.text.prefix(30) ?? Substring(fallback)).replacingOccurrences(of: "\n", with: " "))
        let now = Date()
        if let cid = currentConversationId, let idx = conversations.firstIndex(where: { $0.id == cid }) {
            conversations[idx].title = title
            conversations[idx].messages = messages
            conversations[idx].date = now
        } else {
            let conv = Conversation(title: title, messages: messages, date: now)
            currentConversationId = conv.id
            conversations.removeAll { $0.id == conv.id }
            conversations.insert(conv, at: 0)
        }
        persistConversations()
    }

    func loadConversation(_ conv: Conversation) {
        if isAIThinking { stopGenerating() }
        saveCurrentConversation()
        currentConversationId = conv.id
        messages = conv.messages
        showPerfStats = false
        showHistory = false
    }

    func deleteConversation(_ conv: Conversation) {
        if currentConversationId == conv.id { currentConversationId = nil }
        conversations.removeAll { $0.id == conv.id }
        persistConversations()
    }

    func newConversation() {
        if isAIThinking { stopGenerating() }
        saveCurrentConversation()
        currentConversationId = nil
        messages.removeAll()
        streamingToken = ""
        showPerfStats = false
        showHistory = false
    }

    func persistConversations() {
        if let data = try? JSONEncoder().encode(conversations) {
            try? data.write(to: historyFile)
        }
    }




    // MARK: - Actions

    /// 召唤角色（通过 Socket API 发送到 Java 引擎）
    func summonPet(_ name: String) {
        guard let idx = characters.firstIndex(where: { $0.name == name }) else { return }

        // 检查引擎就绪
        if !JavaBridge.shared.engineReady {
            showToast(I18NManager.shared["toast.engine_starting"])
            return
        }

        let cmd = "summon:\(name)"
        print("[Summon] \(cmd)")
        guard let resp = JavaBridge.shared.send(cmd) else {
            showToast(I18NManager.shared["toast.summon_failed_no_response"])
            return
        }

        if resp.hasPrefix("OK") || resp.hasPrefix("loaded") {
            characters[idx].isActive = true
            characters[idx].summonedCount += 1
            activePetName = name
            showToast(I18NManager.shared["toast.summon_success"].replacingOccurrences(of: "{name}", with: name))
            Haptic.success()
            saveActivePets()
        } else {
            showToast(I18NManager.shared["toast.summon_failed"].replacingOccurrences(of: "{info}", with: resp))
        }
    }

    func summonRandomPet() {
        let inactive = characters.filter { !$0.isActive }
        guard let random = inactive.randomElement() else {
            showToast(I18NManager.shared["toast.all_active"])
            return
        }
        summonPet(random.name)
    }

    /// 快捷键切换角色：先收回当前角色，再召唤相邻角色
    private func switchPet(_ offset: Int) {
        guard !characters.isEmpty else { return }
        let currentIndex = characters.firstIndex(where: { $0.isActive })
        let nextIndex = ((currentIndex ?? -1) + offset + characters.count) % characters.count
        if let cur = currentIndex { dismissPet(characters[cur].name) }
        summonPet(characters[nextIndex].name)
    }

    func summonAllPets() {
        let all = characters
        guard !all.isEmpty else { return }
        DispatchQueue.global().async {
            for char in all {
                DispatchQueue.main.sync { self.summonPet(char.name) }
                usleep(300_000)
            }
        }
    }

    func dismissPet(_ name: String) {
        guard let idx = characters.firstIndex(where: { $0.name == name }) else { return }
        characters[idx].isActive = false
        saveActivePets()
        if JavaBridge.shared.engineReady {
            if let resp = JavaBridge.shared.send("dismiss:\(name)"), resp.hasPrefix("OK") {
                showToast(I18NManager.shared["toast.dismissed"].replacingOccurrences(of: "{name}", with: name))
            } else {
                showToast(I18NManager.shared["toast.marked_return"].replacingOccurrences(of: "{name}", with: name))
            }
        } else {
            showToast(I18NManager.shared["toast.marked_return"].replacingOccurrences(of: "{name}", with: name))
        }
    }

    func dismissAllPets() {
        if !JavaBridge.shared.engineReady {
            showToast(I18NManager.shared["toast.engine_not_ready"])
            return
        }
        let resp = JavaBridge.shared.send("dismissall")
        for i in characters.indices { characters[i].isActive = false }
        saveActivePets()
        if let r = resp, r.hasPrefix("OK") {
            showToast(I18NManager.shared["toast.all_dismissed"])
        } else {
            showToast(I18NManager.shared["toast.cleared_response"].replacingOccurrences(of: "{info}", with: resp ?? I18NManager.shared["ui.none"]))
        }
    }


    /// 发送 AI 消息 → LlamaBridge / MLXBridge
    func sendMessage(_ text: String, reasoning: Bool = false) {
        messages.append(ChatMessage(text: text, isUser: true))
        isAIThinking = true
        streamingToken = ""
        generationStopped = false
        currentGenId += 1
        let genId = currentGenId
        streamStartTime = Date()
        firstTokenTime = nil
        streamTokenCount = 0
        promptTokPerSec = 0
        genTokPerSec = 0
        peakMemMB = 0
        showPerfStats = false
        
        // Inject reasoning instruction into system prompt if enabled
        var systemPrompt = self.systemPrompt
        if reasoning {
            systemPrompt = self.systemPrompt + I18NManager.shared["chat.reasoning_prompt"]
        }
        
        if chatEngine == "mlx" {
            MLXBridge.shared.chat(prompt: text, system: systemPrompt,
                temperature: temperature,
                topK: topK, topP: topP, minP: minP,
                repeatPenalty: repeatPenalty, maxTokens: maxTokens, seed: seed
            ) { [weak self] reply in
                DispatchQueue.main.async {
                    guard let self = self, self.currentGenId == genId else { return }
                    self.isAIThinking = false
                    if !self.generationStopped, let reply = reply, !reply.isEmpty {
                        self.messages.append(ChatMessage(text: reply, isUser: false))
                    }
                    self.streamingToken = ""
                    self.finalizePerfStats()
                    self.saveCurrentConversation()
                }
            }
        } else {
            LlamaBridge.shared.chatStream(prompt: text, system: systemPrompt,
                temperature: temperature,
                topK: topK, topP: topP, minP: minP,
                repeatPenalty: repeatPenalty, maxTokens: maxTokens, seed: seed,
                onToken: { [weak self] token in
                    DispatchQueue.main.async {
                        guard self?.currentGenId == genId else { return }
                        self?.streamingToken += token
                        if self?.firstTokenTime == nil { self?.firstTokenTime = Date() }
                        self?.streamTokenCount += 1
                    }
                },
                onDone: { [weak self] reply in
                    DispatchQueue.main.async {
                        guard let self = self, self.currentGenId == genId else { return }
                        self.isAIThinking = false
                        if !self.generationStopped, let reply = reply, !reply.isEmpty {
                            self.messages.append(ChatMessage(text: reply, isUser: false))
                        }
                        self.streamingToken = ""
                        self.finalizePerfStats()
                        self.saveCurrentConversation()
                    }
                }
            )
        }
    }
    
    private var generationStopped = false
    private var currentGenId = 0
    
    func stopGenerating() {
        generationStopped = true
        LlamaBridge.shared.stopStreaming()
        MLXBridge.shared.stopChat()
        isAIThinking = false
        if !streamingToken.isEmpty {
            messages.append(ChatMessage(text: streamingToken, isUser: false))
        }
        streamingToken = ""
        saveCurrentConversation()
    }
    
    // MARK: - Perf Stats
    
    private func finalizePerfStats() {
        defer { showPerfStats = true }
        let lastUserMsg = messages.last(where: { $0.isUser })?.text ?? ""
        let promptTokCount = max(1.0, Double(lastUserMsg.utf8.count) / 4.0)
        if let firstTime = firstTokenTime, streamTokenCount > 0 {
            let promptElapsed = firstTime.timeIntervalSince(streamStartTime)
            promptTokPerSec = promptElapsed > 0.01 ? promptTokCount / promptElapsed : 0
            let genElapsed = Date().timeIntervalSince(firstTime)
            genTokPerSec = genElapsed > 0.01 ? Double(streamTokenCount) / genElapsed : 0
        }
        if chatEngine != "mlx" {
            let pid = LlamaBridge.shared.serverPID
            if pid > 0 {
                DispatchQueue.global().async { [weak self] in
                    let mb = Self.queryPeakMem(pid: pid)
                    DispatchQueue.main.async { self?.peakMemMB = mb }
                }
            }
        }
    }
    
    static func queryPeakMem(pid: Int32) -> Int {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-o", "rss=", "-p", "\(pid)"]
        let pipe = Pipe(); task.standardOutput = pipe
        try? task.run()
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
        return (Int(str) ?? 0) / 1024
    }
    func downloadModel(_ name: String, repo: String = "", fileName: String = "", mmprojRepo: String = "", mmprojFile: String = "") {
        let safeRepo = repo.isEmpty ? (name.replacingOccurrences(of: " ", with: "-") + "/" + name.replacingOccurrences(of: " ", with: "-") + "-GGUF") : repo
        
        // Resolve quant label and download file name
        let label = "Q4_K_M"
        let dlFileName = fileName.isEmpty ? (name.replacingOccurrences(of: " ", with: "-")) + "-q4_k_m.gguf" : fileName
        
        // 构造多镜像 URL 列表
        let urls = ModelDownloadManager.hfURLs(repo: safeRepo, file: dlFileName)
        guard !urls.isEmpty else {
            showToast(I18NManager.shared["toast.url_failed"])
            return
        }
        _ = downloadManager.startDownloadMultiMirror(modelName: name, urls: urls, quantLabel: label, destFileName: dlFileName)
        showToast(I18NManager.shared["toast.download_start"]
            .replacingOccurrences(of: "{name}", with: name)
            .replacingOccurrences(of: "{label}", with: label))
        print("[Download] \(name) \(label) → 镜像链: \(urls.compactMap { $0.host }.joined(separator: " → "))")
        
        // 同时下载 mmproj 视觉投影文件
        if !mmprojRepo.isEmpty && !mmprojFile.isEmpty {
            let mmURLs = ModelDownloadManager.hfURLs(repo: mmprojRepo, file: mmprojFile)
            guard !mmURLs.isEmpty else { return }
            _ = downloadManager.startDownloadMultiMirror(modelName: name + " (mmproj)", urls: mmURLs, quantLabel: "mmproj", destFileName: mmprojFile)
            showToast(I18NManager.shared["toast.download_mmproj"].replacingOccurrences(of: "{name}", with: name))
            print("[Download] \(name) mmproj → 镜像链: \(mmURLs.compactMap { $0.host }.joined(separator: " → "))")
        }
    }

    func cancelDownload(id: UUID) {
        downloadManager.cancelDownload(id: id)
    }

    func retryDownload(id: UUID) {
        downloadManager.retryDownload(id: id)
    }

    func deleteModelFile(id: UUID) {
        downloadManager.deleteDownloadedFile(id: id)
    }

    /// 扫描 models 目录中的实际文件
    func scanDownloadedModels() {
        LlamaBridge.shared.scanModels()
        downloadedModels = LlamaBridge.shared.availableModels
        // 若未加载模型 → 启动第一个 GGUF，或回退到服务器已加载的模型
        if chatModel.isEmpty {
            if let first = LlamaBridge.shared.availableModels.first {
                chatModel = first
            } else if let current = LlamaBridge.shared.currentModel, !current.isEmpty {
                chatModel = current
            }
        }
    }

    func refreshModels() {
        _ = JavaBridge.shared.send("models:list")
    }


    // MARK: - Engine Language
    func updateEngineLanguage(_ lang: String) {
        // Sync ShimejiEE language setting
        JavaBridge.shared.setLanguage(lang)
    }

    // MARK: - Toast
    var toastTimer: Timer?
    func showToast(_ msg: String) {
        summonToast = msg
        showSummonToast = true
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            withAnimation(.easeOut(duration: 0.3)) {
                self?.showSummonToast = false
            }
        }
    }

}
// MARK: - Haptic
enum Haptic {
    static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

extension Notification.Name {
    static let showControlPanel = Notification.Name("showControlPanel")
    static let modelDownloadComplete = Notification.Name("modelDownloadComplete")
    static let llamaServerRunning = Notification.Name("llamaServerRunning")
    static let hotkeySummonRandom = Notification.Name("hotkeySummonRandom")
    static let hotkeyHideAll = Notification.Name("hotkeyHideAll")
    static let hotkeyNextPet = Notification.Name("hotkeyNextPet")
    static let hotkeyPreviousPet = Notification.Name("hotkeyPreviousPet")
}
