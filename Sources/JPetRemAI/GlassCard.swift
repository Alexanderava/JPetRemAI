// GlassCard.swift
// 液态玻璃卡片 — 可复用的 glass morphism 容器组件

import SwiftUI

struct GlassCard<Content: View>: View {
    let content: Content
    var cornerRadius: CGFloat = 16
    var padding: EdgeInsets = EdgeInsets(top: 20, leading: 24, bottom: 20, trailing: 24)

    init(cornerRadius: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cr: cornerRadius)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cr: cornerRadius)
                    .strokeBorder(.white.opacity(0.15), lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cr: cornerRadius))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}

#Preview {
    GlassCard {
        VStack(spacing: 12) {
            Text("Glass Card")
                .font(.system(size: 20, weight: .semibold))
            Text("This card uses .ultraThinMaterial with a subtle glass border and shadow.")
                .font(.system(size: 15.6))
                .foregroundStyle(.secondary)
        }
    }
    .frame(width: 320)
    .padding()
}
