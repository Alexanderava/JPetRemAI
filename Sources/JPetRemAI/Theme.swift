// Theme.swift
// 统一强调色映射，供设置页与主界面共用

import SwiftUI

func appAccent(_ name: String) -> Color {
    switch name {
    // 使用显式 sRGB 值，避免深色玻璃下语义色被系统改写成偏青色
    case "blue":   return Color(.sRGB, red: 0.0, green: 0.478, blue: 1.0, opacity: 1)
    case "pink":   return Color(.sRGB, red: 1.0, green: 0.216, blue: 0.373, opacity: 1)
    case "green":  return Color(.sRGB, red: 0.204, green: 0.780, blue: 0.349, opacity: 1)
    case "orange": return Color(.sRGB, red: 1.0, green: 0.584, blue: 0.0, opacity: 1)
    case "mint":   return Color(.sRGB, red: 0.0, green: 0.780, blue: 0.745, opacity: 1)
    default:       return Color(.sRGB, red: 0.686, green: 0.322, blue: 0.871, opacity: 1)
    }
}
