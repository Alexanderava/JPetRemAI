// NavListView.swift
// 侧边栏导航列表 — 5个标签, 全部液态玻璃

import SwiftUI

struct NavListView: View {
    @EnvironmentObject var vm: PetViewModel
    @EnvironmentObject var i18n: I18NManager

    private var navItems: [NavItem] {
        [
            NavItem(icon: "person.2.fill", title: i18n["sidebar.pets"], tab: .characters),
            NavItem(icon: "gearshape.fill", title: i18n["sidebar.settings"], tab: .settings),
        ]
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(navItems) { item in
                NavRow(item: item, s: vm.selectedTab) {
                    vm.selectedTab = item.tab
                }
            }
        }.padding(.horizontal, 10)
    }
}

struct NavItem: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let tab: PetViewModel.Tab
}

struct NavRow: View {
    let item: NavItem
    let s: PetViewModel.Tab
    let action: () -> Void
    var sel: Bool { s == item.tab }
    @AppStorage("accentColor") private var accentName = "blue"

    private var accent: Color { appAccent(accentName) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: sel
                    ? "\(item.icon.replacingOccurrences(of: ".fill", with: ""))"
                    : item.icon)
                    .font(.system(size: 14.4, weight: .medium))
                    .foregroundStyle(sel ? accent : Color.secondary).frame(width: 20)
                Text(item.title)
                    .font(.system(size: 14.4, weight: sel ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(sel ? .primary : .secondary)
                Spacer()
                if sel { Circle().fill(accent.opacity(0.6)).frame(width: 4, height: 4) }
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background {
                RoundedRectangle(cr: 8)
                    .fill(sel ? AnyShapeStyle(accent.opacity(0.14)) : AnyShapeStyle(Color.clear))
            }
            .clipShape(RoundedRectangle(cr: 8))
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: sel)
        }.buttonStyle(.plain)
    }
}
