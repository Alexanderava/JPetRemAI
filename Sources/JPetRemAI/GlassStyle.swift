import SwiftUI

// MARK: - 自绘高亮玻璃(对齐 ChatGPT pet 的观感,但不随窗口失焦降级)
// 反编译 ChatGPT.app 得到其玻璃参数来源:
//   NSGlassEffectView(.regular) + NSVisualEffectView 垫层(vibrantView)
//   + CSS --owl-native-glass-adaptive-appearance(自适应外观)
//   + 上下渐变高光描边(顶部亮线 → 底部暗线,立体感的关键)
// 这里用材质+自适应白亮+渐变描边还原观感;材质层保证窗口失焦时不变纯白。

struct StaticGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    var shadowRadius: CGFloat = 10
    @Environment(\.colorScheme) private var scheme

    // ChatGPT pet 控件观感:白雾磨砂玻璃——厚白、无边框线、投影极淡
    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)                     // 失焦仍是模糊材质
                    // 白雾:浅色接近纯白磨砂,深色收敛
                    shape.fill(.white.opacity(scheme == .dark ? 0.22 : 0.30))   // 半透明白雾:透背景 + 白而不实
                }
            }
            // 极淡投影(几乎不可见,仅托起轮廓;不去掉会显得悬浮)
            .shadow(color: .black.opacity(0.06), radius: shadowRadius, y: 3)
    }
}

extension View {
    func staticGlassCapsule() -> some View {
        modifier(StaticGlass(shape: Capsule()))
    }
    func staticGlassRect(_ cornerRadius: CGFloat) -> some View {
        modifier(StaticGlass(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }
}
