// BackgroundView.swift
// 动态液态背景 — 3个漂浮模糊圆

import SwiftUI

struct BackgroundView: View {
    @Environment(\.colorScheme) var cs

    var body: some View {
        TimelineView(.animation) { timeline in
            ZStack {
                (cs == .dark ? Color(red: 0.04, green: 0.04, blue: 0.06) : Color(red: 0.99, green: 0.985, blue: 0.98))
                let t = timeline.date.timeIntervalSinceReferenceDate
                Circle().fill(.purple.opacity(cs == .dark ? 0.08 : 0.12))
                    .frame(width: 440).blur(radius: 90)
                    .offset(x: -100 + sin(t * 0.6) * 40, y: -50 + cos(t * 0.8) * 30)
                Circle().fill(.blue.opacity(cs == .dark ? 0.05 : 0.08))
                    .frame(width: 340).blur(radius: 70)
                    .offset(x: 160 + cos(t * 0.7) * 35, y: 110 + sin(t * 0.6) * 30)
                Circle().fill(.pink.opacity(cs == .dark ? 0.03 : 0.05))
                    .frame(width: 200).blur(radius: 60)
                    .offset(x: 250 + sin(t * 0.9 + 1) * 50, y: -30 + cos(t * 0.75) * 40)
            }.ignoresSafeArea()
        }
    }
}
