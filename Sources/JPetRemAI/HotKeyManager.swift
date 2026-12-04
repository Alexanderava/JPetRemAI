// HotKeyManager.swift
// 全局快捷键：⌘⇧J 控制面板 / ⌘⇧S 随机召唤 / ⌘⇧H 隐藏全部 / ⌘←→ 切换角色

import AppKit
import Carbon.HIToolbox

final class HotKeyManager {
    static let shared = HotKeyManager()

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var installed = false

    private init() {}

    func install() {
        guard !installed else { return }
        installed = true

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            HotKeyManager.shared.perform(hotKeyID.id)
            return noErr
        }, 1, &eventType, nil, &handler)

        register(id: 1, key: UInt32(kVK_ANSI_J), modifiers: UInt32(cmdKey | shiftKey))
        register(id: 2, key: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey | shiftKey))
        register(id: 3, key: UInt32(kVK_ANSI_H), modifiers: UInt32(cmdKey | shiftKey))
        register(id: 4, key: UInt32(kVK_RightArrow), modifiers: UInt32(cmdKey))
        register(id: 5, key: UInt32(kVK_LeftArrow), modifiers: UInt32(cmdKey))
    }

    private func register(id: UInt32, key: UInt32, modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4A505254), id: id) // "JPRT"
        let status = RegisterEventHotKey(key, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs.append(ref)
        } else {
            print("[HotKey] register \(id) failed: \(status)")
        }
    }

    private func perform(_ id: UInt32) {
        switch id {
        case 1:
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        case 2:
            NotificationCenter.default.post(name: .hotkeySummonRandom, object: nil)
        case 3:
            NotificationCenter.default.post(name: .hotkeyHideAll, object: nil)
        case 4:
            NotificationCenter.default.post(name: .hotkeyNextPet, object: nil)
        case 5:
            NotificationCenter.default.post(name: .hotkeyPreviousPet, object: nil)
        default:
            break
        }
    }
}
