// AboutView.swift — 关于页面

import SwiftUI

struct AboutView: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 80, height: 80)

                Image(systemName: "sparkles")
                    .font(.system(size: 36))
                    .foregroundStyle(.white)
            }
            .padding(.top, 24)

            Text("JPetRemAI")
                .font(.system(size: 24, weight: .bold, design: .rounded))

            if let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                Text(I18NManager.shared["about.version"].replacingOccurrences(of: "{version}", with: ver) + " · macOS 26 Native")
                    .font(.system(size: 14.4, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Text(I18NManager.shared["about.tagline"])
                .font(.system(size: 14.5, design: .rounded))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            Spacer()
        }
        .frame(width: 300, height: 250)
    }
}