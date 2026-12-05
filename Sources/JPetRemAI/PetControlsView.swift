import SwiftUI
import AppKit

// MARK: - 角色下方悬浮控件(SwiftUI 原生液态玻璃,样式来自 22 的参考实现)
struct PetControls: View {
    let onCompose: () -> Void
    let onVoice: () -> Void
    var voiceEnabled: Bool = true
    var onHoverChanged: ((Bool) -> Void)? = nil
    @Namespace private var glassNS

    // 官方 Liquid Glass 模式(Apple Landmarks):GlassEffectContainer + glassEffectID
    // 同容器内的玻璃元素会「融合/流动变形」——这就是 Q 弹液态的来源
    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                glassIcon("square.and.pencil", id: "compose",
                          action: onCompose, tip: "開始新聊天")
                glassIcon("waveform", id: "voice",
                          action: voiceEnabled ? onVoice : {},
                          enabled: voiceEnabled,
                          tip: voiceEnabled ? "語音輸入" : "配置 DeepSeek APIKey 後可用")
            }
            .padding(.horizontal, 4)
            .frame(height: 38)
            .frame(width: 92)
        }
        .onHover { onHoverChanged?($0) }
    }

    private func glassIcon(_ symbol: String, id: String, action: @escaping () -> Void,
                           enabled: Bool = true, tip: String = "") -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 36, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .help(tip)
        .glassEffect(.regular.interactive().tint(.white.opacity(0.28)), in: .capsule)
        .overlay {
            // 只留高光描边(白填充层是「薄/不透」的元凶,已去掉);
            // 透明度与亮度交给系统玻璃自适应
            Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.10)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        }
        .glassEffectID(id, in: glassNS)
    }
}

// MARK: - 点击文字图标后的输入条:+ / 开始新聊天 / 蓝色圆形上箭头
struct PetComposer: View {
    let onSend: (String) -> Void
    let onCancel: () -> Void
    let configured: Bool
    @State private var text = ""

    var body: some View {
        HStack(spacing: 6) {
            Button(action: { text = "" }) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("清空輸入")

            ComposerTextView(text: $text, onSend: {
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return }
                onSend(t)
                text = ""
            }, onCancel: onCancel)
            .frame(height: 30)
            .overlay(alignment: .leading) {
                if text.isEmpty {
                    Text(configured ? "開始新聊天" : "請先右鍵「設定」配置 APIKey")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                        .padding(.leading, 4)
                }
            }

            Button(action: {
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return }
                onSend(t)
                text = ""
            }) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.accentColor))
            }
            .buttonStyle(.plain)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 4)
        .frame(width: 320, height: 38)
    }
}

// MARK: - AI 回复气泡(SwiftUI 原生液态玻璃,独立于控件,不遮角色)
struct AIReplyBubble: View {
    let text: String
    let onClose: () -> Void
    @State private var shimmer = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ScrollView {
                Text(text)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 借鉴 ChatGPT thinkingShimmer:等待回复时文字呼吸
                    .opacity(shimmer && text.contains("思考中") ? 0.45 : 1)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    shimmer = true
                }
            }
            .onDisappear { shimmer = false }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 250, height: 150)
    }
}

// MARK: NSTextView 包装:Enter 发送、Shift+Enter 换行、Esc 收起
private struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    let onSend: () -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> NSTextView {
        let tv = NSTextView()
        tv.font = .systemFont(ofSize: 13)
        tv.drawsBackground = false
        tv.isRichText = false
        tv.textContainerInset = .zero
        tv.delegate = context.coordinator
        // 展开即聚焦(window 成为 key 后一拍再抢 firstResponder)
        DispatchQueue.main.async {
            if let w = tv.window { w.makeFirstResponder(tv) }
        }
        return tv
    }
    func updateNSView(_ tv: NSTextView, context: Context) {
        if tv.string != text { tv.string = text }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, NSTextViewDelegate {
        let parent: ComposerTextView
        init(_ p: ComposerTextView) { parent = p }
        func textViewDidChange(_ tv: NSTextView) { parent.text = tv.string }
        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            if sel == Selector(("insertNewline:")) {
                if let ev = NSApp.currentEvent, ev.modifierFlags.contains(.shift) { return false }
                DispatchQueue.main.async { self.parent.onSend() }
                return true
            }
            if sel == Selector(("cancelOperation:")) {
                DispatchQueue.main.async { self.parent.onCancel() }
                return true
            }
            return false
        }
    }
}
