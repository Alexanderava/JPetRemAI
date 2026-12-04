// I18N.swift
// 多语言管理器 — 从 I18N.json 加载翻译，通过 @EnvironmentObject 注入 SwiftUI

import Foundation
import SwiftUI

final class I18NManager: ObservableObject {
    static let shared = I18NManager()

    @AppStorage("userLanguage") var currentLang: String = "auto"
    @Published private var translations: [String: [String: String]] = [:]

    /// 支持的 BCP-47 → 内部语言代码映射
    private let systemLangMap: [String: String] = [
        "zh-Hans": "zh-CN", "zh-CN": "zh-CN", "zh-Hans-CN": "zh-CN",
        "zh-Hant": "zh-TW", "zh-TW": "zh-TW", "zh-HK": "zh-TW", "zh-Hant-TW": "zh-TW",
        "ja": "ja-JP", "ja-JP": "ja-JP",
        "en": "en-US", "en-US": "en-US", "en-GB": "en-US",
        "ko": "ko-KR", "ko-KR": "ko-KR",
        "de": "de-DE", "de-DE": "de-DE",
        "fr": "fr-FR", "fr-FR": "fr-FR",
        "es": "es-ES", "es-ES": "es-ES",
    ]

    /// 实际生效的语言代码（"auto" → 系统语言）
    var effectiveLang: String {
        if currentLang == "auto" { return detectSystemLanguage() }
        return currentLang
    }

    /// 检测 macOS 系统首选语言
    func detectSystemLanguage() -> String {
        guard let preferred = Locale.preferredLanguages.first else { return "en-US" }
        // 先精确匹配，再前缀匹配
        if let m = systemLangMap[preferred] { return m }
        for (key, val) in systemLangMap where preferred.hasPrefix(key) { return val }
        return "en-US"
    }

    private init() {
        load()
    }

    /// 取翻译，key 不存在时返回 key 本身
    func t(_ key: String) -> String {
        if let value = translations[key]?[effectiveLang] { return value }
        // 角色名没有翻译时退回原名，别把 char. 前缀漏到界面上
        if key.hasPrefix("char.") {
            let raw = String(key.dropFirst(5))
            return raw.hasPrefix("pd_") ? String(raw.dropFirst(3)) : raw
        }
        return key
    }

    /// 切换语言 + 通知所有视图刷新
    func setLanguage(_ lang: String) {
        currentLang = lang
        objectWillChange.send()
    }

    /// 重新加载 I18N.json（用于 App 更新后新增 key）
    func reload() {
        load()
        objectWillChange.send()
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "I18N", withExtension: "json") else {
            print("[I18N] ⚠️ I18N.json not found in bundle")
            return
        }
        do {
            let data = try Data(contentsOf: url)
            translations = try JSONDecoder().decode([String: [String: String]].self, from: data)
            print("[I18N] ✅ Loaded \(translations.count) keys")
        } catch {
            print("[I18N] ❌ Decode error: \(error)")
        }
    }
}

/// 便捷 View 扩展：直接用 i18n("key") 在 View 中调用
/// 需配合 @EnvironmentObject var i18n: I18NManager 使用
extension I18NManager {
    /// 下标方便调用：i18n["key"]
    /// 当前生效的语言标签（用于 UI 显示）
    var effectiveLangLabel: String { currentLang == "auto" ? detectSystemLanguage() : currentLang }

    /// 语言代码 → 显示名称
    func langName(_ code: String) -> String {
        ["zh-CN":"简体中文","zh-TW":"繁体中文","ja-JP":"日本語",
         "en-US":"English","ko-KR":"한국어","de-DE":"Deutsch",
         "fr-FR":"Français","es-ES":"Español"][code] ?? code
    }

    subscript(_ key: String) -> String { t(key) }
}
