// ContentView.swift
// 液态玻璃 · 角色管理 · AI 对话 · 模型管理

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var i18n: I18NManager
    private var navItems: [NavItem] {
        var items: [NavItem] = [
            NavItem(icon: "person.2.fill", title: i18n["sidebar.pets"], tab: .characters),
        ]
        if aiChatEnabled {
            items.append(NavItem(icon: "clock.arrow.circlepath", title: i18n["sidebar.history"], tab: .history))
        }
        items.append(NavItem(icon: "gearshape.fill", title: i18n["sidebar.settings"], tab: .settings))
        return items
    }

    @EnvironmentObject var vm: PetViewModel
    @Environment(\.colorScheme) var cs
    @AppStorage("sidebarCollapsed") private var sideCollapse = false
    @AppStorage("followSystemTheme") private var followSystemTheme = false
    @AppStorage("dayMode") private var dayMode = true
    @AppStorage("accentColor") private var accentName = "blue"
    @AppStorage("glassBlur") private var glassBlur = 0.7
    @AppStorage("cornerRadius") private var cornerRadius = 24.0
    @AppStorage("aiChatEnabled") private var aiChatEnabled = false

    private var accent: Color { appAccent(accentName) }

    /// 跟随系统时返回 nil，让系统决定；否则按日间/深色开关
    private var preferredScheme: ColorScheme? {
        followSystemTheme ? nil : (dayMode ? .light : .dark)
    }

    var body: some View {
        ZStack {
            background
            HStack(spacing: 0) {
                if !sideCollapse {
                    sidebar
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                main
            }
            // 侧边栏需要延伸到标题栏，与红绿灯区域合并
            .ignoresSafeArea(.container, edges: .top)
            toastOverlay
            // 侧边栏收起后，红绿灯右侧浮出展开按钮（无底色，纯图标）
            if sideCollapse {
                VStack {
                    HStack(spacing: 0) {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { sideCollapse = false }
                        } label: {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(i18n["ui.show_sidebar"])
                        .padding(.leading, 82).padding(.top, 8)
                        Spacer()
                    }
                    Spacer()
                }
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: sideCollapse)
        .frame(minWidth: 880, minHeight: 620)
        .onAppear { vm.summonDefaultPetIfNeeded() }
        .preferredColorScheme(preferredScheme)
        .tint(accent)
        .sheet(isPresented: $vm.showSettings) {
            SettingsView().environmentObject(vm).presentationBackground(.regularMaterial)
        }
        .sheet(isPresented: $vm.showAbout) { AboutView() }
    }

    // ── Background ──
    private var background: some View {
        ZStack {
            LinearGradient(
                colors: cs == .dark
                    ? [Color(red: 0.06, green: 0.05, blue: 0.09), Color(red: 0.05, green: 0.06, blue: 0.10)]
                    : [Color(red: 0.99, green: 0.97, blue: 1.0), Color(red: 0.95, green: 0.97, blue: 1.0)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(accent.opacity(cs == .dark ? 0.22 : 0.30)).frame(width: 520).blur(radius: 60 + 60 * glassBlur).offset(x: -120, y: -90)
            Circle().fill(.pink.opacity(cs == .dark ? 0.10 : 0.20)).frame(width: 420).blur(radius: 50 + 60 * glassBlur).offset(x: -80, y: 250)
            Circle().fill(.blue.opacity(cs == .dark ? 0.16 : 0.22)).frame(width: 480).blur(radius: 60 + 60 * glassBlur).offset(x: 190, y: 60)
            Circle().fill(.cyan.opacity(cs == .dark ? 0.08 : 0.12)).frame(width: 320).blur(radius: 45 + 50 * glassBlur).offset(x: 220, y: 260)
        }.ignoresSafeArea()
    }

    // ── Sidebar ──
    private var sidebar: some View {
        VStack(spacing: 0) {
            avatarSect.padding(.top, 58).padding(.bottom, 6)
            Divider().overlay(.primary.opacity(0.08)).padding(.horizontal, 10)
            navList.padding(.top, 6)
            Spacer()
            bottomSect.padding(.horizontal, 10).padding(.bottom, 12)
        }
        .frame(width: 240)
        .frame(maxHeight: .infinity)
        // 用材质代替 glassEffect：不会画 1px 边框，侧边栏与内容之间不再出现发丝线
        .background(.ultraThinMaterial)
    }

    private var avatarSect: some View {
        VStack(spacing: 8) {
            Button {
                if let url = URL(string: "https://space.bilibili.com/3810985?spm_id_from=666.16.0.0") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                // 头像只加载一次并缓存;去掉 TimelineView(.animation) 逐帧重绘(实测 95% CPU 主因)
                ZStack {
                    Circle().fill(accent.opacity(0.24))
                        .frame(width: 54, height: 54).blur(radius: 8)
                    if let img = Self.avatarImage {
                            Image(nsImage: img)
                                .resizable().aspectRatio(contentMode: .fill)
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                        } else {
                            Circle().fill(.regularMaterial).frame(width: 48, height: 48)
                                .overlay(Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
                            Image(systemName: "sparkles").font(.system(size: 20))
                                .foregroundStyle(accent)
                        }
                    }
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .pointerStyle(.link)
            .help("哔哩哔哩主页")
            VStack(spacing: 1) {
                Text("JPetRemAI").font(.system(size: 15.6, weight: .bold, design: .rounded))
                Text("\(vm.activeCount)/\(vm.characters.count) \(i18n["status.active"])")
                    .font(.system(size: 12.5, design: .rounded)).foregroundStyle(.secondary)
            }
        }
    }

    /// 头像一次性加载并缓存(原先 computed 属性每次 TimelineView 帧都读盘+解码 → 95% CPU)
    private static let avatarImage: NSImage? = {
        let paths = [
            Bundle.main.bundlePath + "/Contents/Resources/avatar.jpg",
            Bundle.main.path(forResource: "avatar", ofType: "jpg"),
            Bundle.main.path(forResource: "avatar", ofType: "jpeg"),
        ].compactMap { $0 }
        for p in paths where FileManager.default.fileExists(atPath: p) {
            return NSImage(contentsOfFile: p)
        }
        return nil
    }()

    private var navList: some View {
        VStack(spacing: 2) {
            ForEach(navItems) { item in
                NavRow(item: item, s: vm.selectedTab) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { vm.selectedTab = item.tab }
                }
            }
        }.padding(.horizontal, 6)
    }

    private var bottomSect: some View {
        VStack(spacing: 7) {
            HStack(spacing: 5) {
                Circle().fill(vm.engineStatus == .running ? .green : .orange).frame(width: 5, height: 5)
                Text(vm.engineStatusText).font(.system(size: 12.5, design: .rounded)).foregroundStyle(.secondary)
                Spacer()
                Button(action: { vm.refreshCharacters() }) {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .help(i18n["pets.refresh"])
                Button(action: { withAnimation { sideCollapse.toggle() } }) {
                    Image(systemName: "sidebar.left").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
            }
            Button(action: { vm.summonAllPets() }) {
                HStack(spacing: 4) { Image(systemName: "sparkles"); Text(i18n["pets.summon_all"]) }
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(accent)
        }
    }

    // ── Main Content ──
    private var main: some View {
        Group {
            switch vm.selectedTab {
            case .characters: CharsView()
            case .history: ChatHistoryView()
            case .settings: SettingsView()
            default: CharsView()
            }
        }
        // 顶/底间距交给网格自己控制（12pt）；仅在侧栏收起时让出红绿灯那条的高度
        .padding(.top, sideCollapse ? 62 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var toastOverlay: some View {
        Group {
            if vm.showSummonToast, let msg = vm.summonToast {
                VStack { Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles").font(.system(size: 14.5, weight: .medium)).foregroundStyle(accent)
                        Text(msg).font(.system(size: 14.4, weight: .medium, design: .rounded)).foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
                    .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                    .padding(.bottom, 50)
                }.transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
            }
        }
    }
}

// ── Glass Panel Modifier ──
extension View {
    func glassPanel(radius: CGFloat) -> some View {
        self
            .background(.ultraThinMaterial)
            .overlay(RoundedRectangle(cr: radius).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .clipShape(RoundedRectangle(cr: radius))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}


// MARK: - ═══════════════════════════════════════════════════════
// MARK:  角色管理
// MARK: ═══════════════════════════════════════════════════════

struct CharsView: View {
    @EnvironmentObject var i18n: I18NManager
    @AppStorage("sidebarCollapsed") private var sideCollapse = false
    @AppStorage("aiChatEnabled") private var aiChatEnabled = false
    private var navItems: [NavItem] {
        var items: [NavItem] = [
            NavItem(icon: "person.2.fill", title: i18n["sidebar.pets"], tab: .characters),
        ]
        if aiChatEnabled {
            items.append(NavItem(icon: "clock.arrow.circlepath", title: i18n["sidebar.history"], tab: .history))
        }
        items.append(NavItem(icon: "gearshape.fill", title: i18n["sidebar.settings"], tab: .settings))
        return items
    }

    @EnvironmentObject var vm: PetViewModel
    let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(vm.characters) { c in
                    CharCard(c: c)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .defaultScrollAnchor(.top)
        // 隐藏 ScrollView 自带底色，让窗口渐变透上来，四边不再出现色差长条
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        // 滚动条改为 overlay 隐藏，避免竖条压在右侧卡片上
        .scrollIndicators(.never)
        .contentMargins(.top, 0, for: .scrollContent)
        .onAppear { vm.refreshCharacters() }
    }
}

struct CharCard: View {
    @EnvironmentObject var i18n: I18NManager

    let c: PetViewModel.Character
    @EnvironmentObject var vm: PetViewModel
    @State private var iconImg: NSImage? = nil
    @State private var isHovering = false
    @AppStorage("accentColor") private var accentName = "blue"
    @AppStorage("cornerRadius") private var cornerRadius = 24.0

    private var accent: Color { appAccent(accentName) }

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            ZStack {
                if let img = iconImg {
                    Image(nsImage: img)
                        .resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cr: 14))
                } else {
                    RoundedRectangle(cr: 14).fill(.primary.opacity(0.05)).frame(width: 56, height: 56)
                    Image(systemName: "person.crop.square.fill").font(.system(size: 22))
                        .foregroundStyle(accent)
                }
            }

            Text(i18n["char." + c.name]).font(.system(size: 14.5, weight: .semibold, design: .rounded)).lineLimit(1)

            HStack(spacing: 4) {
                Button { vm.summonPet(c.name) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: c.isActive ? "repeat" : "plus").font(.system(size: 8.4, weight: .bold))
                        Text(c.isActive ? "\(c.summonedCount)" : i18n["pets.summon"]).font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.mini)
                .tint(accent)

                if c.isActive {
                    Button { vm.dismissPet(c.name) } label: {
                        Image(systemName: "xmark").font(.system(size: 8.4, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(.primary.opacity(0.06)))
                    }.buttonStyle(.plain).help(i18n["ui.hide"])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        // 每个角色置于正方形圆角 Liquid Glass 卡片中（不随召唤状态变色）
        // 垫 ultraThinMaterial:窗口失焦时 Liquid Glass 被系统降级为实心,材质层保证模糊仍在
        .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        .scaleEffect(isHovering ? 1.03 : 1.0)
        .animation(.easeOut(duration: 0.2), value: isHovering)
        .onHover { isHovering = $0 }
        .onAppear { loadIcon() }
        .onChange(of: c.iconPath) { _, _ in loadIcon() }
        .contextMenu {
            Button {
                openCharacterFolder()
            } label: {
                Label(i18n["ui.open_folder"], systemImage: "folder")
            }
            Button {
                revealCharacterFolder()
            } label: {
                Label(i18n["pets.reveal"], systemImage: "folder.badge.questionmark")
            }
            Divider()
            Button {
                vm.summonPet(c.name)
            } label: {
                Label(i18n["pets.summon"], systemImage: "sparkles")
            }
            if c.isActive {
                Button {
                    vm.dismissPet(c.name)
                } label: {
                    Label(i18n["pets.dismiss"], systemImage: "arrow.down.right.and.arrow.up.left")
                }
            }
        }
    }

    private var characterFolderURL: URL {
        URL(fileURLWithPath: Bundle.main.bundlePath + "/Contents/Resources/img/" + c.name)
    }

    /// 直接打开角色素材文件夹
    private func openCharacterFolder() {
        NSWorkspace.shared.open(characterFolderURL)
    }

    /// 在父目录中定位该文件夹
    private func revealCharacterFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([characterFolderURL])
    }

    func loadIcon() {
        if let path = c.iconPath, let img = NSImage(contentsOfFile: path) { iconImg = img }
        else { iconImg = nil }
    }
}

// ── Helpers ──
// AboutView is in separate file AboutView.swift

extension RoundedRectangle { init(cr: CGFloat) { self.init(cornerRadius: cr, style: .continuous) } }
func c(_ h: String) -> Color { Color(hex: h) }
extension Color {
    init(hex h: String) {
        let h = h.trimmingCharacters(in: .alphanumerics.inverted)
        var i: UInt64 = 0
        Scanner(string: h).scanHexInt64(&i)
        self.init(red: Double((i>>16)&0xFF)/255, green: Double((i>>8)&0xFF)/255, blue: Double(i&0xFF)/255)
    }
}
