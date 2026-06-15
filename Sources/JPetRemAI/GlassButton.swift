// GlassButton.swift
// 液态玻璃按钮 — primary / secondary / ghost 三种样式

import SwiftUI

struct GlassButton: View {
    enum Style {
        case primary
        case secondary
        case ghost
    }

    let title: String
    let style: Style
    let action: () -> Void
    var isLoading: Bool = false
    var disabled: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(style == .primary ? .white : .purple)
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
        }
        .buttonStyle(GlassButtonStyle(style: style))
        .disabled(disabled || isLoading)
        .opacity(disabled ? 0.5 : 1.0)
    }
}

struct GlassButtonStyle: ButtonStyle {
    let style: GlassButton.Style

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foregroundColor)
            .background(backgroundView(configuration: configuration))
            .overlay(borderView)
            .clipShape(RoundedRectangle(cr: 14))
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }

    private var foregroundColor: Color {
        switch style {
        case .primary: return .white
        case .secondary: return .primary
        case .ghost: return .purple
        }
    }

    @ViewBuilder
    private func backgroundView(configuration: Configuration) -> some View {
        switch style {
        case .primary:
            Color.purple
                .opacity(configuration.isPressed ? 0.8 : 1.0)
        case .secondary:
            RoundedRectangle(cr: 14)
                .fill(.ultraThinMaterial)
        case .ghost:
            Color.clear
        }
    }

    @ViewBuilder
    private var borderView: some View {
        if style == .secondary {
            RoundedRectangle(cr: 14)
                .strokeBorder(.white.opacity(0.2), lineWidth: 0.5)
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        GlassButton(title: "登录", style: .primary, action: {})
        GlassButton(title: "返回", style: .secondary, action: {})
        GlassButton(title: "忘记密码？", style: .ghost, action: {})
        GlassButton(title: "加载中...", style: .primary, action: {}, isLoading: true)
        GlassButton(title: "已禁用", style: .primary, action: {}, disabled: true)
    }
    .frame(width: 300)
    .padding()
}
