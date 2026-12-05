// SettingsView.swift
// 偏好设置 —— 圆角液态玻璃设计

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var viewModel: PetViewModel
    @AppStorage("userLanguage") private var language = "en-US"
    @AppStorage("autoStart") private var autoStart = false
    @AppStorage("followSystemTheme") private var followSystemTheme = false
    /// 日间模式：默认开启，关闭即深色
    @AppStorage("dayMode") private var dayMode = true
    @AppStorage(DefaultPets.storageKey) private var defaultPetsRaw = DefaultPets.fallback
    @AppStorage("agentBridgeEnabled") private var agentBridgeEnabled = false
    @AppStorage("captionEnabled") private var captionEnabled = true
    @AppStorage("captionDuration") private var captionDuration = 3.0
    @AppStorage("ambientEnabled") private var ambientEnabled = true
    @AppStorage("ambientInterval") private var ambientInterval = 20.0
    @AppStorage("allowSplit") private var allowSplit = false   // 默认关闭角色分裂
    /// AI 对话功能总开关(默认关闭;关闭时隐藏对话历史/AI设定/胶囊)
    @AppStorage("aiChatEnabled") private var aiChatEnabled = false
    @AppStorage("accentColor") private var accentColor = "blue"
    @AppStorage("glassBlur") private var glassBlur = 0.7
    @AppStorage("cornerRadius") private var cornerRadius = 24.0
    @EnvironmentObject var i18n: I18NManager

    private var accent: Color { appAccent(accentColor) }
    @State private var settingsTab = 0
    @State private var petdexPets: [PetdexImport.Pet] = []
    @State private var petdexImporting = false
    @State private var showQRCode = false
    @State private var showGallery = false

    let languages: [(String, String)] = [
        ("auto", "🌐 自动（跟随系统）"),
        ("zh-CN", "✨ 简体中文"), ("zh-TW", "✨ 繁体中文"),
        ("ja-JP", "✨ 日本語"), ("en-US", "✨ English"),
        ("ko-KR", "✨ 한국어"), ("de-DE", "✨ Deutsch"),
        ("fr-FR", "✨ Français"), ("es-ES", "✨ Español"),
    ]


    var body: some View {
        HStack(spacing: 0) {
            // ── Tab sidebar (圆角标签栏) ──
            VStack(spacing: 2) {
                settingsTabButton(0, i18n["tab.general"], "gearshape")
                settingsTabButton(1, i18n["tab.appearance"], "paintpalette")
                settingsTabButton(2, i18n["tab.shortcuts"], "keyboard")
                if aiChatEnabled {
                    settingsTabButton(3, i18n["tab.ai_settings"], "sparkles")
                }
                Spacer()
            }
            .frame(width: 140)
            .padding(.vertical, 16).padding(.trailing, 8)

            Divider()

            // ── Content ──
            ScrollView {
                GlassEffectContainer(spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        Group {
                            switch settingsTab {
                            case 0: generalContent
                            case 1: appearanceContent
                            case 2: shortcutContent
                            case 3: sectionCard { AIConfigView() }
                            default: EmptyView()
                            }
                        }
                        // 开关关闭时若正停在 AI 设置 tab,自动跳回;并关闭已打开的配置窗
                        .onChange(of: aiChatEnabled) { _, enabled in
                            if !enabled {
                                if settingsTab == 3 { settingsTab = 0 }
                                AIConfigWindow.close()
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .scrollEdgeEffectStyle(nil, for: .all)
        }
        .frame(minWidth: 580, minHeight: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showQRCode) {
            QRCodeSheet()
        }
        .onChange(of: autoStart) { _, enabled in
            LaunchAtLogin.set(enabled)
        }
    }

    @ViewBuilder
    func settingsTabButton(_ tag: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { settingsTab = tag }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14.5))
                Text(title).font(.system(size: 14.5, design: .rounded))
                Spacer()
            }
            .foregroundStyle(settingsTab == tag ? .primary : .secondary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background {
                RoundedRectangle(cr: 8)
                    .fill(settingsTab == tag ? AnyShapeStyle(accent.opacity(0.14)) : AnyShapeStyle(Color.clear))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    // MARK: - Section helper
    func sectionHeader(_ t: String) -> some View {
        Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 6)
    }

    /// 直接从 Bundle 读，避免版本号写死在代码里跟不上发布
    private var appVersionString: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(v) (build \(b))"
    }

    /// 构建日期 = 可执行文件的创建时间
    private var buildDateString: String {
        guard let exe = Bundle.main.executableURL,
              let attrs = try? FileManager.default.attributesOfItem(atPath: exe.path),
              let date = attrs[.creationDate] as? Date else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func sectionCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
    }

    // MARK: - General
    var generalContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(i18n["settings.feedback"])
            sectionCard {
                HStack {
                    Text(i18n["settings.feedback"]).font(.system(size: 14.5))
                    Spacer()
                    Link("xingxing6452@gmail.com", destination: URL(string: "mailto:xingxing6452@gmail.com")!)
                        .font(.system(size: 14.5, design: .monospaced))
                        .foregroundStyle(.blue)
                }
            }

            sectionHeader(i18n["settings.support"])
            sectionCard {
                Button {
                    showQRCode = true
                } label: {
                    HStack {
                        Text(i18n["settings.view_qrcode"]).font(.system(size: 14.5))
                        Spacer()
                        Image(systemName: "qrcode").font(.system(size: 15.6)).foregroundStyle(.blue)
                    }
                }.buttonStyle(.plain)
            }

            sectionHeader(i18n["settings.contact_author"])
            sectionCard {
                contactLink(icon: "play.rectangle.fill", name: "Bilibili",
                            url: "https://space.bilibili.com/3810985")
                Divider().opacity(0.3).padding(.vertical, 6)
                contactLink(icon: "chevron.left.forwardslash.chevron.right", name: "GitHub",
                            url: "https://github.com/Alexanderava/JPetRemAI")
                Divider().opacity(0.3).padding(.vertical, 6)
                contactLink(icon: "paperplane.fill", name: "Telegram",
                            url: "https://t.me/JpetremAI")
            }

            sectionHeader(i18n["settings.language"])
            sectionCard {
                Picker(i18n["settings.interface"], selection: $language) {
                    ForEach(languages, id: \.0) { code, name in
                        Text(code == "auto" ? i18n["settings.lang_auto"] : name).tag(code)
                    }
                }.pickerStyle(.menu).font(.system(size: 14.5))
                .onChange(of: language) { _, newLang in
                    i18n.setLanguage(newLang)
                    viewModel.updateEngineLanguage(newLang == "auto" ? i18n.detectSystemLanguage() : newLang)
                }
                if language == "auto" {
                    Text(i18n["settings.lang_detected"].replacingOccurrences(of: "{lang}", with: i18n.langName(i18n.detectSystemLanguage()))).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }

            sectionHeader(i18n["settings.startup"])
            sectionCard {
                HStack { Text(i18n["settings.autostart"]).font(.system(size: 14.5)); Spacer(); Toggle("", isOn: $autoStart).labelsHidden().toggleStyle(.switch).controlSize(.small) }
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack {
                    Text(i18n["settings.default_pet"]).font(.system(size: 14.5))
                    Spacer()
                    Menu {
                        ForEach(viewModel.characters) { c in
                            Button {
                                toggleDefaultPet(c.name)
                            } label: {
                                if defaultPetNames.contains(c.name) {
                                    Label(c.name, systemImage: "checkmark")
                                } else {
                                    Text(c.name)
                                }
                            }
                        }
                        Divider()
                        Button(i18n["settings.default_pet_none"]) { defaultPetsRaw = "" }
                    } label: {
                        Text(defaultPetSummary)
                            .font(.system(size: 13.5))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 190, alignment: .trailing)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                Text(i18n["settings.default_pet_hint"]).font(.system(size: 12)).foregroundStyle(.tertiary).padding(.top, 2)
            }

            sectionHeader(i18n["settings.petdex"])
            sectionCard {
                HStack {
                    Text(i18n["settings.petdex_local"]).font(.system(size: 14.5))
                    Spacer()
                    Text("\(petdexPets.count)")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.secondary)
                    Button(i18n["settings.petdex_import"]) { importPetdexPets() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .disabled(petdexImporting || petdexPets.isEmpty)
                    Button(i18n["settings.petdex_online"]) { showGallery = true }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(i18n["settings.petdex_hint"])
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                    Link(destination: URL(string: "https://petdex.dev")!) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 10.5))
                            Text("petdex.dev")
                                .font(.system(size: 12, design: .monospaced))
                        }
                        .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    .help(i18n["settings.petdex_link_hint"])
                }
                .padding(.top, 2)

                // 分裂开关（引擎启动时读 behaviors.xml,切换后重启 App 生效;右键手动分裂不受影响）
                Divider().opacity(0.3).padding(.vertical, 2)
                Toggle(isOn: $allowSplit) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i18n["settings.split"]).font(.system(size: 14.5))
                        Text(i18n["settings.split_hint"])
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .toggleStyle(.switch)
                .onChange(of: allowSplit) { _, on in
                    JavaBridge.shared.applySplitSetting(enabled: on)
                    viewModel.showToast(i18n["settings.split_applied"])
                }
            }
            .onAppear { petdexPets = PetdexImport.scan() }
            .sheet(isPresented: $showGallery) { PetdexGalleryView() }

            sectionHeader(i18n["settings.agent"])
            sectionCard {
                Toggle(isOn: $agentBridgeEnabled) {
                    Text(i18n["settings.agent_enable"]).font(.system(size: 14.5))
                }
                .toggleStyle(.switch)
                .onChange(of: agentBridgeEnabled) { _, on in
                    if on { AgentBridge.shared.start() } else { AgentBridge.shared.stop() }
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(AgentBridge.shared.running ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 7, height: 7)
                    Text(AgentBridge.shared.running ? "\(AgentBridge.endpoint)" : i18n["settings.agent_off"])
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !AgentBridge.shared.lastEvent.isEmpty {
                        Text("\(AgentBridge.shared.lastEvent) → \(AgentBridge.shared.lastBehavior)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Divider().opacity(0.3).padding(.vertical, 2)

                // 多 agent 接入列表（检测到 home 目录即显示）
                ForEach(AgentHookInstaller.all) { target in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(target.installed ? Color.green : Color.secondary.opacity(0.35))
                            .frame(width: 7, height: 7)
                        Text(target.name)
                            .font(.system(size: 13, weight: .medium))
                        if !target.detected {
                            Text(i18n["settings.agent_not_detected"])
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if target.installed {
                            Button(i18n["settings.agent_remove"]) {
                                AgentHookInstaller.uninstall(target)
                                viewModel.showToast("\(target.name) · \(i18n["settings.agent_removed"])")
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        } else {
                            Button(i18n["settings.agent_install"]) {
                                let msg = AgentHookInstaller.install(target)
                                viewModel.showToast(msg)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                    .opacity(target.detected ? 1 : 0.55)
                }

                Divider().opacity(0.3).padding(.vertical, 2)

                HStack(spacing: 8) {
                    Button(i18n["settings.agent_reinstall"]) {
                        for target in AgentHookInstaller.all where target.detected {
                            _ = AgentHookInstaller.install(target)
                        }
                        viewModel.showToast(i18n["settings.agent_reinstalled_all"])
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)

                    Button(i18n["settings.agent_test"]) {
                        AgentBridge.shared.fire("PreToolUse")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .disabled(!AgentBridge.shared.running)

                    Spacer()
                }

                Text(i18n["settings.agent_hint"])
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)

                Text(i18n["settings.agent_generic_hint"])
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
                    .textSelection(.enabled)
            }
            .onAppear {
                if agentBridgeEnabled && !AgentBridge.shared.running { AgentBridge.shared.start() }
            }

            sectionHeader(i18n["settings.caption_behavior"])
            sectionCard {
                Toggle(isOn: $captionEnabled) {
                    Text(i18n["settings.caption_enabled"]).font(.system(size: 14.5))
                }
                .toggleStyle(.switch)

                HStack(spacing: 10) {
                    Text(i18n["settings.caption_duration"]).font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $captionDuration) {
                        Text("3s").tag(3.0)
                        Text("5s").tag(5.0)
                        Text("8s").tag(8.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                    Spacer()
                }
                .opacity(captionEnabled ? 1 : 0.45)
                .disabled(!captionEnabled)

                Divider().opacity(0.3).padding(.vertical, 2)

                Toggle(isOn: $ambientEnabled) {
                    Text(i18n["settings.ambient_enabled"]).font(.system(size: 14.5))
                }
                .toggleStyle(.switch)

                HStack(spacing: 10) {
                    Text(i18n["settings.ambient_interval"]).font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $ambientInterval) {
                        Text("10min").tag(10.0)
                        Text("20min").tag(20.0)
                        Text("30min").tag(30.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                    Spacer()
                }
                .opacity(ambientEnabled ? 1 : 0.45)
                .disabled(!ambientEnabled)
            }

            sectionHeader(i18n["settings.system_status"])
            sectionCard {
                statusRow(i18n["settings.system_status"], viewModel.engineStatus == .running ? i18n["status.engine_running"] : i18n["status.engine_stopped"],
                          viewModel.engineStatus == .running ? .green : .orange)
            }

            sectionHeader(i18n["settings.about"])
            sectionCard {
                aboutRow(i18n["settings.version"], appVersionString)
                Divider().opacity(0.3).padding(.vertical, 6)
                aboutRow(i18n["settings.build_platform"], platformString)
                Divider().opacity(0.3).padding(.vertical, 6)
                aboutRow(i18n["settings.java_engine"], "OpenJDK 17")
                Divider().opacity(0.3).padding(.vertical, 6)
                aboutRow(i18n["settings.build_date"], buildDateString)
                #if canImport(Sparkle)
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack {
                    Text(i18n["settings.update"]).font(.system(size: 14.5))
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { UpdaterModel.shared.autoChecks },
                        set: { v in
                            UpdaterModel.shared.autoChecks = v
                            UpdaterModel.shared.applyAutoChecks(v)
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    Button(i18n["settings.check_update"]) { UpdaterModel.shared.check() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
                #endif
            }

            // AI 對話功能總開關(默認關閉;關閉時隱藏對話歷史/AI設定/膠囊)
            sectionHeader("AI 對話")
            sectionCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI 對話功能").font(.system(size: 14.5))
                        Text("開啟後:角色下方出現對話膠囊,側欄顯示對話歷史與 AI 設定")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $aiChatEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                }
            }
        }
    }

    // MARK: - Appearance
    let accentColors: [(name: String, color: Color)] = [
        ("blue", appAccent("blue")), ("purple", appAccent("purple")), ("pink", appAccent("pink")),
        ("green", appAccent("green")), ("orange", appAccent("orange")), ("mint", appAccent("mint"))
    ]
    var appearanceContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(i18n["settings.theme"])
            sectionCard {
                VStack(spacing: 10) {
                    HStack {
                        Text(i18n["settings.follow_system"]).font(.system(size: 14.5))
                        Spacer()
                        Toggle("", isOn: $followSystemTheme).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    Divider().opacity(0.3)
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(i18n["settings.day_mode"]).font(.system(size: 14.5))
                            Text(i18n["settings.day_mode_hint"]).font(.system(size: 12)).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Toggle("", isOn: $dayMode).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .disabled(followSystemTheme)
                            .opacity(followSystemTheme ? 0.4 : 1)
                    }
                }
            }

            sectionHeader(i18n["settings.accent_color"])
            sectionCard {
                HStack(spacing: 14) {
                    ForEach(accentColors, id: \.name) { item in
                        Button {
                            accentColor = item.name
                        } label: {
                            Circle().fill(item.color).frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: accentColor == item.name ? 2.5 : 0))
                                .shadow(color: item.color.opacity(accentColor == item.name ? 0.5 : 0.15), radius: 3, y: 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            sectionHeader(i18n["settings.glass"])
            sectionCard {
                VStack(spacing: 8) {
                    HStack {
                        Text(i18n["settings.glass_blur"]).font(.system(size: 14.5)); Spacer()
                        Slider(value: $glassBlur, in: 0.3...1.0).frame(width: 120)
                        Text(String(format: "%.1f", glassBlur)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.tertiary).frame(width: 26, alignment: .trailing)
                    }
                    HStack {
                        Text(i18n["settings.corner_radius"]).font(.system(size: 14.5)); Spacer()
                        Slider(value: $cornerRadius, in: 6...24, step: 1).frame(width: 120)
                        Text(String(format: "%.0f", cornerRadius)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.tertiary).frame(width: 24, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - Shortcuts
    var shortcutContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(i18n["settings.global_shortcuts"])
            sectionCard {
                shortcutItem(i18n["shortcut.control_panel"], "⌘ ⇧ J")
                Divider().opacity(0.3).padding(.vertical, 6)
                shortcutItem(i18n["shortcut.summon"], "⌘ ⇧ S")
                Divider().opacity(0.3).padding(.vertical, 6)
                shortcutItem(i18n["shortcut.hide_all"], "⌘ ⇧ H")
                Divider().opacity(0.3).padding(.vertical, 6)
                shortcutItem(i18n["shortcut.switch_char"], "⌘ → / ←")
            }
        }
    }

    // MARK: - Row helpers
    func statusRow(_ l: String, _ v: String, _ c: Color) -> some View {
        HStack {
            Text(l).font(.system(size: 14.5))
            Circle().fill(c).frame(width: 5, height: 5)
            Spacer()
            Text(v).font(.system(size: 14.5)).foregroundStyle(.secondary)
        }
    }
    func labelRow(_ l: String, _ v: String) -> some View {
        HStack {
            Text(l).font(.system(size: 14.5)); Spacer()
            Text(v).font(.system(size: 14.5, design: .monospaced)).foregroundStyle(.secondary)
        }
    }
    func aboutRow(_ l: String, _ v: String) -> some View {
        HStack {
            Text(l).font(.system(size: 14.5)).foregroundStyle(.secondary); Spacer()
            Text(v).font(.system(size: 14.5, design: .monospaced)).foregroundStyle(.tertiary)
        }
    }
    /// 构建平台:运行时取真实系统版本和 CPU 架构(不再写死)
    var platformString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var sys = utsname()
        uname(&sys)
        let machine = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        return "macOS \(v.majorVersion)\(v.minorVersion > 0 ? ".\(v.minorVersion)" : "") · \(machine)"
    }
    /// 联系作者行:整行可点,点击用系统浏览器打开;不显示 URL 文字
    func contactLink(icon: String, name: String, url: String) -> some View {
        Button {
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        } label: {
            HStack {
                Label(name, systemImage: icon).font(.system(size: 14.5))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 11.5)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    func labeledTF(_ l: String, _ b: Binding<String>) -> some View {
        HStack {
            Text(l).font(.system(size: 14.5))
            Spacer()
            TextField("", text: b).frame(width: 180).multilineTextAlignment(.trailing).font(.system(size: 14.5, design: .monospaced))
        }
    }
    func shortcutItem(_ l: String, _ k: String) -> some View {
        HStack {
            Text(l).font(.system(size: 14.5, design: .rounded))
            Spacer()
            Text(k).font(.system(size: 13, design: .monospaced)).foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cr: 5).fill(.primary.opacity(0.06)))
        }
    }

    // MARK: - 宠物库导入

    private func importPetdexPets() {
        guard !petdexImporting else { return }
        petdexImporting = true
        let pets = petdexPets
        DispatchQueue.global().async {
            var ok = 0
            for pet in pets where PetdexImport.convert(pet) { ok += 1 }
            DispatchQueue.main.async {
                petdexImporting = false
                viewModel.refreshCharacters()
                viewModel.showToast("已导入 \(ok) 只宠物")
            }
        }
    }

    // MARK: - 启动召唤（多选）

    private var defaultPetNames: [String] { DefaultPets.parse(defaultPetsRaw) }

    private var defaultPetSummary: String {
        let names = defaultPetNames
        return names.isEmpty ? i18n["settings.default_pet_none"] : names.joined(separator: "、")
    }

    private func toggleDefaultPet(_ name: String) {
        var names = defaultPetNames
        if let i = names.firstIndex(of: name) {
            names.remove(at: i)
        } else {
            names.append(name)
        }
        defaultPetsRaw = DefaultPets.join(names)
    }
}


// MARK: - QR Code Sheet
struct QRCodeSheet: View {
    @EnvironmentObject var i18n: I18NManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text(i18n["settings.support"]).font(.system(size: 19.2, weight: .semibold))
                .padding(.top, 8)

            if let imgURL = Bundle.main.url(forResource: "qrcode_author", withExtension: "png"),
               let data = try? Data(contentsOf: imgURL),
               let nsImg = NSImage(data: data) {
                Image(nsImage: nsImg)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: 320, maxHeight: 320)
                    .clipShape(RoundedRectangle(cr: 12))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text(i18n["settings.qrcode_not_found"]).font(.system(size: 14.4)).foregroundStyle(.secondary)
                }
                .frame(width: 320, height: 320)
            }

            Text(i18n["settings.donate_thanks"]).font(.system(size: 14.5)).foregroundStyle(.secondary)
            Button(i18n["ui.close"]) { dismiss() }
                .font(.system(size: 14.4))
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .padding(.bottom, 16)
        }
        .frame(width: 380)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cr: 16))
        .overlay(RoundedRectangle(cr: 16).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    }
}
