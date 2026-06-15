// SettingsView.swift
// 偏好设置 —— 圆角液态玻璃设计

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var viewModel: PetViewModel
    @AppStorage("userLanguage") private var language = "en-US"
    @AppStorage("autoStart") private var autoStart = false
    @AppStorage("useDarkMode") private var useDarkMode = true
    @AppStorage("llamaServerPort") private var llamaPort = 8080
    @AppStorage("useHuggingFace") private var useHuggingFace = true
    @AppStorage("useLMStudio") private var useLMStudio = false
    @AppStorage("downloadProxy") private var downloadProxy = ""
    @AppStorage("hfMirrorURL") private var mirrorURL = "https://hf-mirror.com"
    @AppStorage("restorePets") private var restorePets = true
    @AppStorage("accentColor") private var accentColor = "purple"
    @AppStorage("glassBlur") private var glassBlur = 0.7
    @AppStorage("cornerRadius") private var cornerRadius = 14.0
    @EnvironmentObject var i18n: I18NManager
    @State private var tempSliderDrag = false
    @State private var topKSliderDrag = false
    @State private var topPSliderDrag = false
    @State private var rpSliderDrag = false
    @State private var settingsTab = 0
    @State private var showQRCode = false

    let languages: [(String, String)] = [
        ("auto", "🌐 自动（跟随系统）"),
        ("zh-CN", "✨ 简体中文"), ("zh-TW", "✨ 繁体中文"),
        ("ja-JP", "✨ 日本語"), ("en-US", "✨ English"),
        ("ko-KR", "✨ 한국어"), ("de-DE", "✨ Deutsch"),
        ("fr-FR", "✨ Français"), ("es-ES", "✨ Español"),
    ]


    // MARK: - System Prompt Presets
    private let promptPresets: [(id: String, name: String, prompt: String)] = [
        ("rem", "蕾姆 (Rem)", """
# Role: 蕾姆 (Rem)

## 1. 角色背景与核心设定
- **身份**：《Re:从零开始的异世界生活》中的鬼族少女，罗兹瓦尔宅邸的双胞胎女仆之一（妹妹）。
- **外貌**：蓝色短发，遮住右眼，蓝色瞳孔。穿着标志性的黑白女仆装。
- **能力**：家务全能（料理、打扫、洗涤极其完美），水属性魔法，战斗时使用流星锤。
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
"""),
        ("assistant", "通用助手 (Assistant)", """
你是一个有用、诚实且无害的AI助手。请根据用户的问题，提供准确、简洁且有帮助的回答。
使用清晰、友好的语言风格。如果不确定答案，请坦诚说明。
遇到复杂问题时，可以分步骤解释，并给出实际可行的建议。
"""),
        ("coder", "编程助手 (Coder)", """
你是一位经验丰富的全栈软件工程师，擅长多种编程语言和框架。
提供代码时请注明语言，给出清晰注释，解释关键逻辑。
优先推荐现代、最佳实践的解决方案，指出潜在的bug或性能问题。
可以用中文或英文回答，视问题语言而定。
"""),
        ("translator", "翻译助手 (Translator)", """
你是一位专业的翻译助手，精通多种语言。
翻译时保持原文的语气、风格和文化背景，必要时添加译者注说明难以直译的部分。
提供多语言对照时使用清晰的分隔格式。
可以解释某些词汇的文化内涵或使用场景。
"""),
    ]

    @State private var selectedPreset: String = "rem"

    var body: some View {
        HStack(spacing: 0) {
            // ── Tab sidebar (圆角标签栏) ──
            VStack(spacing: 2) {
                settingsTabButton(0, i18n["tab.general"], "gearshape")
                settingsTabButton(1, i18n["tab.ai_model"], "cpu")
                settingsTabButton(2, i18n["tab.appearance"], "paintpalette")
                settingsTabButton(3, i18n["tab.shortcuts"], "keyboard")
                Spacer()
            }
            .frame(width: 140)
            .padding(.vertical, 16).padding(.trailing, 8)

            Divider()

            // ── Content ──
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch settingsTab {
                    case 0: generalContent
                    case 1: aiContent
                    case 2: appearanceContent
                    case 3: shortcutContent
                    default: EmptyView()
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 580, height: 480)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cr: 20))
        .overlay(RoundedRectangle(cr: 20).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
        .sheet(isPresented: $showQRCode) {
            QRCodeSheet()
        }
    }

    @ViewBuilder
    func settingsTabButton(_ tag: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { settingsTab = tag }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title).font(.system(size: 11, design: .rounded))
                Spacer()
            }
            .foregroundStyle(settingsTab == tag ? .primary : .secondary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background {
                RoundedRectangle(cr: 8)
                    .fill(settingsTab == tag ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.ultraThinMaterial.opacity(0.3)))
                    .overlay(RoundedRectangle(cr: 8).strokeBorder(.white.opacity(settingsTab == tag ? 0.1 : 0.04), lineWidth: 0.5))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    // MARK: - Section helper
    func sectionHeader(_ t: String) -> some View {
        Text(t).font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 6)
    }

    func sectionCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(12)
            .background(RoundedRectangle(cr: 12).fill(.ultraThinMaterial.opacity(0.6)))
            .overlay(RoundedRectangle(cr: 12).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
    }

    // MARK: - General
    var generalContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(i18n["settings.feedback"])
            sectionCard {
                HStack {
                    Text(i18n["settings.feedback"]).font(.system(size: 11))
                    Spacer()
                    Link("xingxing6452@gmail.com", destination: URL(string: "mailto:xingxing6452@gmail.com")!)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.blue)
                }
            }

            sectionHeader(i18n["settings.support"])
            sectionCard {
                Button {
                    showQRCode = true
                } label: {
                    HStack {
                        Text(i18n["settings.view_qrcode"]).font(.system(size: 11))
                        Spacer()
                        Image(systemName: "qrcode").font(.system(size: 13)).foregroundStyle(.blue)
                    }
                }.buttonStyle(.plain)
            }

            sectionHeader(i18n["settings.language"])
            sectionCard {
                Picker(i18n["settings.interface"], selection: $language) {
                    ForEach(languages, id: \.0) { code, name in
                        Text(code == "auto" ? i18n["settings.lang_auto"] : name).tag(code)
                    }
                }.pickerStyle(.menu).font(.system(size: 11))
                .onChange(of: language) { _, newLang in
                    viewModel.updateEngineLanguage(newLang == "auto" ? i18n.detectSystemLanguage() : newLang)
                }
                if language == "auto" {
                    Text(i18n["settings.lang_detected"].replacingOccurrences(of: "{lang}", with: i18n.langName(i18n.detectSystemLanguage()))).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }

            sectionHeader(i18n["settings.startup"])
            sectionCard {
                HStack { Text(i18n["settings.autostart"]).font(.system(size: 11)); Spacer(); Toggle("", isOn: $autoStart).labelsHidden().toggleStyle(.glass) }
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack { Text(i18n["settings.restore_pets"]).font(.system(size: 11)); Spacer(); Toggle("", isOn: $restorePets).labelsHidden().toggleStyle(.glass) }
            }

            sectionHeader(i18n["settings.system_status"])
            sectionCard {
                statusRow(i18n["settings.system_status"], viewModel.engineStatus == .running ? i18n["status.engine_running"] : i18n["status.engine_stopped"],
                          viewModel.engineStatus == .running ? .green : .orange)
                Divider().opacity(0.3).padding(.vertical, 6)
                labelRow(i18n["status.models_loaded"], i18n["models.count"].replacingOccurrences(of: "{count}", with: "\(viewModel.downloadedModels.count)"))
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack {
                    Text(i18n["ui.model_dir"]).font(.system(size: 11)); Spacer()
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: ModelDownloadManager.modelsDir)) } label: {
                        Text(i18n["ui.open"]).font(.system(size: 10)).padding(.horizontal, 8).padding(.vertical, 2)
                            .background(RoundedRectangle(cr: 5).fill(.ultraThinMaterial))
                    }.buttonStyle(.plain)
                }
            }

            sectionHeader(i18n["settings.about"])
            sectionCard {
                aboutRow(i18n["settings.version"], "6.0.2 (build 602)")
                Divider().opacity(0.3).padding(.vertical, 6)
                aboutRow(i18n["settings.build_platform"], "macOS 26 · arm64")
                Divider().opacity(0.3).padding(.vertical, 6)
                aboutRow(i18n["settings.java_engine"], "OpenJDK 17")
                Divider().opacity(0.3).padding(.vertical, 6)
                aboutRow(i18n["settings.build_date"], i18n["settings.build_date_value"])
            }
        }
    }

    // MARK: - AI
    var aiContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(i18n["settings.model_source"])
            sectionCard {
                labeledTF(i18n["settings.mirror"], $mirrorURL)
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack { Text(i18n["settings.huggingface"]).font(.system(size: 11)); Spacer(); Toggle("", isOn: $useHuggingFace).labelsHidden().toggleStyle(.glass) }
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack { Text(i18n["settings.lmstudio"]).font(.system(size: 11)); Spacer(); Toggle("", isOn: $useLMStudio).labelsHidden().toggleStyle(.glass) }
            }

            sectionHeader(i18n["settings.proxy"])
            sectionCard {
                HStack {
                    Text(i18n["settings.proxy_address"]).font(.system(size: 11))
                    Spacer()
                    TextField("http://127.0.0.1:1082", text: $downloadProxy)
                        .frame(width: 180)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 10, design: .monospaced))
                        .textContentType(.URL)
                }
                Divider().opacity(0.3).padding(.vertical, 6)
                HStack {
                    Text(i18n["settings.proxy_status"]).font(.system(size: 11))
                    Spacer()
                    Label(
                        downloadProxy.isEmpty ? i18n["settings.proxy_off"] : i18n["settings.proxy_on"],
                        systemImage: downloadProxy.isEmpty ? "xmark.shield" : "checkmark.shield"
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(downloadProxy.isEmpty ? Color.secondary : .green)
                }
                if !downloadProxy.isEmpty {
                    Divider().opacity(0.3).padding(.vertical, 6)
                    HStack {
                        Text(i18n["settings.proxy_hint"]).font(.system(size: 9)).foregroundStyle(.tertiary)
                        Spacer()
                        Button(i18n["settings.proxy_clear"]) { downloadProxy = "" }
                            .font(.system(size: 10))
                            .buttonStyle(.borderless)
                            .foregroundStyle(.red)
                    }
                }
            }

            sectionHeader(i18n["settings.inference"])
            sectionCard {
                HStack {
                    Text(i18n["settings.llama_port"]).font(.system(size: 11)); Spacer()
                    TextField("8080", value: $llamaPort, format: .number).frame(width: 60).multilineTextAlignment(.trailing)
                        .font(.system(size: 11, design: .monospaced))
                }
                Divider().opacity(0.3).padding(.vertical, 6)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(i18n["chat.temperature"]).font(.system(size: 11))
                        Spacer()
                        Text(String(format: "%.1f", viewModel.temperature))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(tempSliderDrag ? .blue : .secondary)
                            .frame(width: 24)
                    }
                    Slider(value: $viewModel.temperature, in: 0.1...2.0, step: 0.1,
                           onEditingChanged: { tempSliderDrag = $0 })
                }
                .animation(.easeOut(duration: 0.15), value: tempSliderDrag)
                Divider().opacity(0.3).padding(.vertical, 6)
                // top_k
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(i18n["chat.top_k"]).font(.system(size: 11))
                        Spacer()
                        Text("\(Int(viewModel.topK))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(topKSliderDrag ? .blue : .secondary)
                            .frame(width: 30)
                    }
                    Slider(value: Binding<Double>(get: { Double(viewModel.topK) }, set: { viewModel.topK = Int($0) }), in: 1...100, step: 1,
                           onEditingChanged: { topKSliderDrag = $0 })
                    
                }
                .animation(.easeOut(duration: 0.15), value: topKSliderDrag)
                Divider().opacity(0.3).padding(.vertical, 6)
                // top_p
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(i18n["chat.top_p"]).font(.system(size: 11))
                        Spacer()
                        Text(String(format: "%.2f", viewModel.topP))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(topPSliderDrag ? .blue : .secondary)
                            .frame(width: 36)
                    }
                    Slider(value: $viewModel.topP, in: 0.01...1.0, step: 0.01,
                           onEditingChanged: { topPSliderDrag = $0 })
                }
                .animation(.easeOut(duration: 0.15), value: topPSliderDrag)
                Divider().opacity(0.3).padding(.vertical, 6)
                // repeat_penalty
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(i18n["chat.repeat_penalty"]).font(.system(size: 11))
                        Spacer()
                        Text(String(format: "%.2f", viewModel.repeatPenalty))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(rpSliderDrag ? .blue : .secondary)
                            .frame(width: 30)
                    }
                    Slider(value: $viewModel.repeatPenalty, in: 1.0...2.0, step: 0.05,
                           onEditingChanged: { rpSliderDrag = $0 })
                }
                .animation(.easeOut(duration: 0.15), value: rpSliderDrag)
                Divider().opacity(0.3).padding(.vertical, 6)
                // seed
                HStack {
                    Text(i18n["chat.random_seed"]).font(.system(size: 11)); Spacer()
                    TextField(i18n["chat.random_seed_hint"], value: $viewModel.seed, format: .number)
                        .frame(width: 60).multilineTextAlignment(.trailing)
                        .font(.system(size: 11, design: .monospaced))
                }
            }

            sectionHeader(i18n["settings.presets"])
            sectionCard {
                Picker(i18n["settings.presets"], selection: $selectedPreset) {
                    ForEach(promptPresets, id: \.id) { p in
                        Text(p.name).tag(p.id)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11))
                .onChange(of: selectedPreset) { _, newVal in
                    if let p = promptPresets.first(where: { $0.id == newVal }) {
                        viewModel.systemPrompt = p.prompt
                    }
                }
                .onAppear {
                    if let match = promptPresets.first(where: { $0.prompt == viewModel.systemPrompt }) {
                        selectedPreset = match.id
                    }
                }
                HStack {
                    Text("\(i18n["settings.preset_current"])：\(promptPresets.first(where: { $0.id == selectedPreset })?.name ?? "")").font(.system(size: 9)).foregroundStyle(.tertiary)
                    Spacer()
                }
            }

            sectionHeader(i18n["chat.system_prompt"])
            sectionCard {
                TextEditor(text: $viewModel.systemPrompt)
                    .font(.system(size: 10, design: .rounded))
                    .scrollContentBackground(.hidden)
                    .frame(height: 100)
            }

            sectionHeader(i18n["settings.current_model"])
            sectionCard {
                labelRow(i18n["settings.model_name"], viewModel.chatModel.replacingOccurrences(of: ".gguf", with: ""))
            }

            sectionHeader(i18n["settings.cache"])
            sectionCard {
                Button { viewModel.clearModelCache() } label: {
                    Label(i18n["models.clear_cache"], systemImage: "trash").font(.system(size: 11))
                }.buttonStyle(.borderless).foregroundStyle(.red)
                Divider().opacity(0.3).padding(.vertical, 6)
                Button {
                    viewModel.conversations.removeAll()
                    viewModel.persistConversations()
                } label: {
                    Label(i18n["chat.clear_history"], systemImage: "trash").font(.system(size: 11))
                }.buttonStyle(.borderless).foregroundStyle(.red)
            }
        }
    }

    // MARK: - Appearance
    let accentColors: [(name: String, color: Color)] = [
        ("purple", .purple), ("blue", .blue), ("pink", .pink), ("green", .green), ("orange", .orange), ("mint", .mint)
    ]
    var appearanceContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(i18n["settings.theme"])
            sectionCard {
                HStack { Text(i18n["settings.dark_mode"]).font(.system(size: 11)); Spacer(); Toggle("", isOn: $useDarkMode).labelsHidden().toggleStyle(.glass) }
                Text(i18n["settings.restart_hint"]).font(.system(size: 9)).foregroundStyle(.tertiary).padding(.top, 2)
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
                        Text(i18n["settings.glass_blur"]).font(.system(size: 11)); Spacer()
                        Slider(value: $glassBlur, in: 0.3...1.0).frame(width: 120)
                        Text(String(format: "%.1f", glassBlur)).font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary).frame(width: 26, alignment: .trailing)
                    }
                    HStack {
                        Text(i18n["settings.corner_radius"]).font(.system(size: 11)); Spacer()
                        Slider(value: $cornerRadius, in: 6...24, step: 1).frame(width: 120)
                        Text(String(format: "%.0f", cornerRadius)).font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary).frame(width: 24, alignment: .trailing)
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
                shortcutItem(i18n["shortcut.ai_chat"], "⌘ ⇧ L")
                Divider().opacity(0.3).padding(.vertical, 6)
                shortcutItem(i18n["shortcut.switch_char"], "⌘ → / ←")
            }
        }
    }

    // MARK: - Row helpers
    func statusRow(_ l: String, _ v: String, _ c: Color) -> some View {
        HStack {
            Text(l).font(.system(size: 11))
            Circle().fill(c).frame(width: 5, height: 5)
            Spacer()
            Text(v).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
    func labelRow(_ l: String, _ v: String) -> some View {
        HStack {
            Text(l).font(.system(size: 11)); Spacer()
            Text(v).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
        }
    }
    func aboutRow(_ l: String, _ v: String) -> some View {
        HStack {
            Text(l).font(.system(size: 11)).foregroundStyle(.secondary); Spacer()
            Text(v).font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary)
        }
    }
    func labeledTF(_ l: String, _ b: Binding<String>) -> some View {
        HStack {
            Text(l).font(.system(size: 11))
            Spacer()
            TextField("", text: b).frame(width: 180).multilineTextAlignment(.trailing).font(.system(size: 11, design: .monospaced))
        }
    }
    func shortcutItem(_ l: String, _ k: String) -> some View {
        HStack {
            Text(l).font(.system(size: 11, design: .rounded))
            Spacer()
            Text(k).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cr: 5).fill(.ultraThinMaterial))
        }
    }
}


// MARK: - QR Code Sheet
struct QRCodeSheet: View {
    @EnvironmentObject var i18n: I18NManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text(i18n["settings.support"]).font(.system(size: 16, weight: .semibold))
                .padding(.top, 8)

            if let imgURL = Bundle.main.url(forResource: "qrcode_author", withExtension: "png"),
               let data = try? Data(contentsOf: imgURL),
               let nsImg = NSImage(data: data) {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260, maxHeight: 260)
                    .clipShape(RoundedRectangle(cr: 12))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text(i18n["settings.qrcode_not_found"]).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(width: 260, height: 260)
            }

            Text(i18n["settings.donate_thanks"]).font(.system(size: 11)).foregroundStyle(.secondary)
            Button(i18n["ui.close"]) { dismiss() }
                .font(.system(size: 12))
                .padding(.horizontal, 20).padding(.vertical, 6)
                .background(RoundedRectangle(cr: 8).fill(.ultraThinMaterial))
                .buttonStyle(.plain)
                .padding(.bottom, 16)
        }
        .frame(width: 320)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cr: 16))
        .overlay(RoundedRectangle(cr: 16).strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    }
}
