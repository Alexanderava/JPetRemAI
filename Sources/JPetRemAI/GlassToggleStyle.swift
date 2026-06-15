// GlassToggleStyle.swift
// 液态玻璃开关样式 — 所有 Toggle 统一使用

import SwiftUI

struct GlassToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(action: { withAnimation(.easeInOut(duration: 0.2)) { configuration.isOn.toggle() } }) {
            RoundedRectangle(cr: 12)
                .fill(configuration.isOn ? AnyShapeStyle(.purple) : AnyShapeStyle(.ultraThinMaterial))
                .frame(width: 42, height: 24)
                .overlay(
                    RoundedRectangle(cr: 12)
                        .strokeBorder(.white.opacity(configuration.isOn ? 0.2 : 0.12), lineWidth: 0.5)
                )
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .frame(width: 18, height: 18)
                        .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                        .padding(.horizontal, 3)
                }
        }
        .buttonStyle(.plain)
    }
}

extension ToggleStyle where Self == GlassToggleStyle {
    static var glass: GlassToggleStyle { GlassToggleStyle() }
}
