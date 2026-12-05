import SwiftUI
import AppKit

// MARK: - 真·系统玻璃背景(反编译 ChatGPT.app 的最终答案)
// ChatGPT pet 控件的材质就是 NSGlassEffectView(.regular) + 轻白 tint;
// SwiftUI 的 .glassEffect/.material 只能模拟出「灰磨砂」,永远没有它的
// 透明折射。这里用 NSViewRepresentable 把 NSGlassEffectView 直接嵌进 SwiftUI,
// 由系统渲染——和 ChatGPT 完全相同的材质。

struct NativeGlassBackground: NSViewRepresentable {
    var tintWhite: CGFloat = 0.15          // 轻白雾(过重会不透明,22 反馈过)

    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        if #available(macOS 27.0, *) {
            glass.style = .regular
            glass.effectIsInteractive = false
        }
        glass.tintColor = NSColor.white.withAlphaComponent(tintWhite)
        return glass
    }
    func updateNSView(_ glass: NSGlassEffectView, context: Context) {
        glass.tintColor = NSColor.white.withAlphaComponent(tintWhite)
    }
}

extension View {
    /// 系统玻璃胶囊(NSGlassEffectView 真实材质)
    func nativeGlassCapsule() -> some View {
        background {
            NativeGlassBackground()
                .clipShape(Capsule())
        }
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
    }
    /// 系统玻璃圆角矩形
    func nativeGlassRect(_ cornerRadius: CGFloat) -> some View {
        background {
            NativeGlassBackground()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
    }
}
