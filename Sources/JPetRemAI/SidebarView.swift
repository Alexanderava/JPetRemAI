// SidebarView.swift
// 液态玻璃侧边栏 — avatar + 导航 + 底部状态

import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var vm: PetViewModel
    @EnvironmentObject var i18n: I18NManager
    @Binding var sideCollapse: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                avatarSect.padding(.top, 20).padding(.bottom, 6)
                Divider().overlay(.primary.opacity(0.08)).padding(.horizontal, 10)
                NavListView().padding(.top, 6)
                Spacer()
                bottomSect.padding(.horizontal, 10).padding(.bottom, 12)
            }
            .frame(width: 240)

            trafficLightsCircle
        }
        .background(.ultraThinMaterial)
        .overlay(RoundedRectangle(cr: 20).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .clipShape(RoundedRectangle(cr: 20))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 4)
        .padding(.leading, 10).padding(.vertical, 10)
    }

    // MARK: - Traffic Lights
    private var trafficLightsCircle: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .frame(width: 36, height: 36)
            .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
            .offset(x: 10, y: 8)
    }

    // MARK: - Avatar
    private var avatarSect: some View {
        VStack(spacing: 8) {
            Button {
                if let url = URL(string: "https://space.bilibili.com/3810985?spm_id_from=666.16.0.0") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                ZStack {
                    Circle().fill(.purple.opacity(0.25)).frame(width: 54, height: 54).blur(radius: 6)
                    if let img = avatarImage {
                        Image(nsImage: img)
                            .resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                    } else {
                        Circle().fill(.ultraThinMaterial).frame(width: 48, height: 48)
                            .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                        Image(systemName: "sparkles").font(.system(size: 20)).foregroundStyle(.purple)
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

    private var avatarImage: NSImage? {
        let p = Bundle.main.bundlePath + "/Contents/Resources/avatar.jpg"
        return FileManager.default.fileExists(atPath: p) ? NSImage(contentsOfFile: p) : nil
    }

    // MARK: - Bottom
    private var bottomSect: some View {
        VStack(spacing: 7) {
            HStack(spacing: 5) {
                Circle().fill(vm.engineStatus == .running ? .green : .orange).frame(width: 5, height: 5)
                Text(vm.engineStatusText).font(.system(size: 12.5, design: .rounded)).foregroundStyle(.tertiary)
                Spacer()
                Button(action: { withAnimation { sideCollapse.toggle() } }) {
                    Image(systemName: "sidebar.left").font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .background(Circle().fill(.ultraThinMaterial))
                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                .clipShape(Circle())
            }
            Button(action: { vm.summonAllPets() }) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text(i18n["pets.summon_all"])
                }
                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.vertical, 7).frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .background(.purple)
            .clipShape(RoundedRectangle(cr: 10))
            .overlay(RoundedRectangle(cr: 10).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        }
    }
}
