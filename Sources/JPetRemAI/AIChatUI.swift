import SwiftUI

// MARK: - AI 配置面板(角色右鍵「設定」開啟):提供商/APIKey/模型/提示詞
struct AIConfigView: View {
    @State private var providerId = UserDefaults.standard.string(forKey: "aiProviderId") ?? "deepseek"
    @State private var model = UserDefaults.standard.string(forKey: "aiModel") ?? ""
    @State private var baseURL = UserDefaults.standard.string(forKey: "aiBaseURL") ?? ""
    @State private var keyInput = ""
    @State private var saved = false
    @State private var models: [AIModelInfo] = []
    @State private var modelStatus = ""
    @State private var roles: [String] = AIChatService.shared.installedRoles()
    @State private var selectedRole = AIChatService.shared.promptRole
    @State private var rolePrompt = ""

    private func loadRolePrompt() {
        if selectedRole.isEmpty, let first = roles.first { selectedRole = first }
        rolePrompt = AIChatService.shared.prompt(for: selectedRole)
    }

    private var currentProvider: AIProvider? { AIProviders.byId(providerId) }
    private var hasKey: Bool { AIChatService.shared.apiKey(of: providerId) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("AI 對話設定").font(.system(size: 15, weight: .semibold, design: .rounded))

            // 提供商
            VStack(alignment: .leading, spacing: 4) {
                Text("提供商(OpenAI 相容)").font(.system(size: 12)).foregroundStyle(.secondary)
                Picker("", selection: $providerId) {
                    ForEach(AIProviders.all) { p in Text(p.name).tag(p.id) }
                }
                .pickerStyle(.menu)
                .onChange(of: providerId) { _, nv in
                    if let p = AIProviders.byId(nv) { model = p.defaultModel; baseURL = p.baseURL }
                    saved = false
                }
            }

            // APIKey
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("APIKey").font(.system(size: 12)).foregroundStyle(.secondary)
                    Image(systemName: hasKey ? "checkmark.seal.fill" : "xmark.seal")
                        .font(.system(size: 10))
                        .foregroundStyle(hasKey ? .green : .secondary)
                    Text(hasKey ? "已保存(本機加密)" : "未設定").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack {
                    SecureField("sk-…", text: $keyInput)
                        .textFieldStyle(.roundedBorder)
                    Button("儲存") {
                        AIChatService.shared.setKey(keyInput.trimmingCharacters(in: .whitespaces), for: providerId)
                        keyInput = ""
                        saved = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("金鑰以混淆方式存放於本機用戶目錄(0600),不寫入設定檔或日誌").font(.system(size: 10)).foregroundStyle(.tertiary)
            }

            // 模型與端點(自訂/小米需填 baseURL)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text("模型").font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer()
                        Button("從 API 載入") {
                            Task {
                                modelStatus = "載入中…"
                                do {
                                    let list = try await AIChatService.shared.fetchModels()
                                    await MainActor.run {
                                        models = list
                                        modelStatus = list.isEmpty ? "未提供模型" : "找到 \(list.count) 個模型"
                                    }
                                } catch {
                                    await MainActor.run {
                                        modelStatus = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                                    }
                                }
                            }
                        }
                        .buttonStyle(.bordered).controlSize(.mini)
                    }
                    TextField(currentProvider?.defaultModel ?? "", text: $model)
                        .textFieldStyle(.roundedBorder).font(.system(size: 12))
                    if !models.isEmpty {
                        Picker("可選模型", selection: $model) {
                            ForEach(models) { m in
                                Text(m.contextWindow.map { "\(m.name) · \($0 / 1000)K" } ?? m.name).tag(m.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 11))
                    }
                    if !modelStatus.isEmpty {
                        Text(modelStatus).font(.system(size: 10)).foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("端點 BaseURL(自訂必填)").font(.system(size: 12)).foregroundStyle(.secondary)
                    TextField("https://…/v1", text: $baseURL)
                        .textFieldStyle(.roundedBorder).font(.system(size: 12))
                }
            }

            // 提示詞(每角色獨立,對話框綁定所選角色)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("提示詞").font(.system(size: 12)).foregroundStyle(.secondary)
                    Picker("", selection: $selectedRole) {
                        ForEach(roles, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 11.5))
                    .frame(maxWidth: 130)
                    .onChange(of: selectedRole) { _, nv in
                        AIChatService.shared.promptRole = nv
                        rolePrompt = AIChatService.shared.prompt(for: nv)
                    }
                    Spacer()
                    Button("依角色重設") {
                        rolePrompt = AIChatService.defaultPrompt(for: selectedRole)
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                }
                TextEditor(text: $rolePrompt)
                    .font(.system(size: 12))
                    .frame(height: 88)
                    .scrollContentBackground(.hidden)
                    .background(.quinary, in: RoundedRectangle(cornerRadius: 8))
            }

            // 長期記憶(Hy-Memory 式事實層)
            HStack(spacing: 6) {
                Image(systemName: "brain")
                    .font(.system(size: 11))
                    .foregroundStyle(AIChatService.shared.memoryEnabled ? Color.accentColor : .secondary)
                Text("長期記憶").font(.system(size: 12)).foregroundStyle(.secondary)
                Text("\(AIChatService.shared.memoryCount(for: selectedRole)) 條")
                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.tertiary)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { AIChatService.shared.memoryEnabled },
                    set: { AIChatService.shared.memoryEnabled = $0 }))
                    .toggleStyle(.switch).controlSize(.mini)
                Button("清除") {
                    AIChatService.shared.clearMemories(for: selectedRole)
                    saved = true
                }
                .buttonStyle(.bordered).controlSize(.mini)
            }
            Text("對話後自動提取值得記住的事實,下次對話讓角色記得你").font(.system(size: 10)).foregroundStyle(.tertiary)

            HStack {
                Spacer()
                Button("完成") {
                    AIChatService.shared.setProvider(providerId)
                    AIChatService.shared.model = model
                    AIChatService.shared.setPrompt(rolePrompt, for: selectedRole)
                    AIChatService.shared.promptRole = selectedRole
                    UserDefaults.standard.set(baseURL, forKey: "aiBaseURL")
                    AIConfigWindow.close()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
            if saved { Text("✓ 已儲存").font(.system(size: 11)).foregroundStyle(.green) }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .onAppear { loadRolePrompt() }
    }
}

// MARK: - AI 配置独立窗口(右鍵「設定」/系統事件開啟)
final class AIConfigWindow {
    static var window: NSWindow?

    static func open() {
        let w = window ?? {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 500),
                             styleMask: [.titled, .closable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "AI 對話設定"
            w.titlebarAppearsTransparent = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            w.center()
            window = w
            return w
        }()
        // 原生液态玻璃底层(⚠️ glass 不能当 contentView 直接装子视图,用 container 分层)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 500))
        container.autoresizingMask = [.width, .height]
        // 液态玻璃全面停用:材质模糊 + 白亮 + 高光描边(活跃/失焦一致,不随系统降级)
        let vfx = NSVisualEffectView(frame: container.bounds)
        vfx.autoresizingMask = [.width, .height]
        vfx.material = .hudWindow
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.wantsLayer = true
        vfx.layer?.cornerRadius = 22
        vfx.layer?.masksToBounds = true
        container.addSubview(vfx)
        let glass = NSGlassEffectView(frame: container.bounds)
        glass.autoresizingMask = [.width, .height]
        glass.cornerRadius = 22
        glass.tintColor = NSColor.white.withAlphaComponent(0.30)
        container.addSubview(glass)
        let host = NSHostingView(rootView: AIConfigView())
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        w.contentView = container
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    static func close() { window?.orderOut(nil) }

    static func currentPetName() -> String {
        let imgBase = Bundle.main.bundlePath + "/Contents/Resources/img"
        if let items = try? FileManager.default.contentsOfDirectory(atPath: imgBase) {
            for it in items where FileManager.default.fileExists(atPath: imgBase + "/\(it)/mapping.json") { return it }
        }
        return "Rem"
    }
}

// MARK: - 對話歷史視圖(側欄 tab)
struct ChatHistoryView: View {
    @State private var history: [AIChatMessage] = AIChatService.shared.history.reversed()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("對話歷史").font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Text("\(history.count) 條").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Button(role: .destructive) {
                    AIChatService.shared.clearHistory()
                    history = []
                } label: {
                    Label("清除全部", systemImage: "trash")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(history.isEmpty)
            }

            if history.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 30)).foregroundStyle(.tertiary)
                    Text("還沒有對話記錄——滑鼠移到角色上,點氣泡的對話圖示開始聊天")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(history) { m in
                            historyRow(m)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(18)
        .onAppear { history = AIChatService.shared.history.reversed() }
    }

    private func historyRow(_ m: AIChatMessage) -> some View {
        let isUser = m.role == "user"
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: isUser ? "person.fill" : "sparkles")
                .font(.system(size: 11))
                .foregroundStyle(isUser ? Color.secondary : Color.accentColor)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.content).font(.system(size: 13)).textSelection(.enabled)
                Text(m.ts.formatted(.dateTime.hour().minute()))
                    .font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }
}
