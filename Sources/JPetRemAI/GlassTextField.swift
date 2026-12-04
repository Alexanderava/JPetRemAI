// GlassTextField.swift
// 液态玻璃输入框 — 带图标、聚焦态动画、错误提示

import SwiftUI

struct GlassTextField: View {
    let placeholder: String
    let icon: String
    @Binding var text: String
    var isSecure: Bool = false
    var error: String? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isFocused ? Color.purple : .secondary)
                    .frame(width: 20)

                Group {
                    if isSecure {
                        SecureField(placeholder, text: $text)
                    } else {
                        TextField(placeholder, text: $text)
                    }
                }
                .font(.system(size: 18))
                .focused($isFocused)
                .textFieldStyle(.plain)

                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16.8))
                            .foregroundStyle(.secondary.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(
                RoundedRectangle(cr: 12)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cr: 12)
                    .strokeBorder(borderColor, lineWidth: isFocused ? 1.5 : 0.5)
            )
            .animation(.easeInOut(duration: 0.2), value: isFocused)
            .animation(.easeInOut(duration: 0.2), value: error)

            if let error = error, !error.isEmpty {
                Text(error)
                    .font(.system(size: 14.4))
                    .foregroundStyle(.red)
                    .padding(.leading, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var borderColor: Color {
        if error != nil { return .red.opacity(0.6) }
        return isFocused ? .purple.opacity(0.4) : .white.opacity(0.15)
    }
}

#Preview {
    VStack(spacing: 16) {
        GlassTextField(
            placeholder: "邮箱地址",
            icon: "envelope.fill",
            text: .constant("")
        )
        GlassTextField(
            placeholder: "密码",
            icon: "lock.fill",
            text: .constant(""),
            isSecure: true
        )
        GlassTextField(
            placeholder: "邮箱地址",
            icon: "envelope.fill",
            text: .constant("bad-email"),
            error: "请输入有效的邮箱地址"
        )
    }
    .frame(width: 320)
    .padding()
}
