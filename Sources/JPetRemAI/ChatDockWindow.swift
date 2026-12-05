import AppKit
import SwiftUI
import AVFoundation

// MARK: - AI 对话悬浮胶囊:鼠标移到角色上显示;SwiftUI 原生液态玻璃胶囊(22 参考实现)
//         文字图标展开输入条(Enter 发送/Shift+Enter 换行/Esc 收起),AI 回复以独立玻璃气泡显示

final class ChatDockWindow: NSObject {
    static let shared = ChatDockWindow()

    private var panel: NSPanel?
    private var expanded = false
    private var followTask: Task<Void, Never>?
    private var hoverHideTask: Task<Void, Never>?
    private var recorder: AVAudioRecorder?
    private var recording = false
    private var busy = false

    // MARK: 回复气泡
    private var replyPanel: NSPanel?
    private var replyTask: Task<Void, Never>?

    private enum Metrics {
        static let dockW: CGFloat = 92, dockH: CGFloat = 38
        static let expW: CGFloat = 320, expH: CGFloat = 38
        static let bubbleW: CGFloat = 250, bubbleH: CGFloat = 150
    }

    // MARK: - SwiftUI 胶囊承载
    /// borderless 面板默认不可成为 key window → 输入框打不了字;覆写解锁键盘焦点
    final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private var dockGlass: NSGlassEffectView?

    private func ensurePanel() -> NSPanel {
        if let p = panel { return p }
        let p = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: Metrics.dockW, height: Metrics.dockH),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false

        // 官方 Liquid Glass:玻璃由 SwiftUI GlassEffectContainer 渲染(支持融合变形)
        p.contentView = NSView(frame: NSRect(x: 0, y: 0, width: Metrics.dockW, height: Metrics.dockH))
        panel = p
        refreshHosting()
        return p
    }

    private var dockHosting: NSHostingView<AnyView>?

    private func refreshHosting() {
        guard let p = panel else { return }
        let root: AnyView
        if expanded {
            root = AnyView(PetComposer(
                onSend: { [weak self] text in self?.submit(text) },
                onCancel: { [weak self] in self?.toggleInput() },
                configured: AIChatService.shared.isConfigured))
        } else {
            root = AnyView(PetControls(
                onCompose: { [weak self] in self?.toggleInput() },
                onVoice: { [weak self] in self?.toggleRecord() },
                voiceEnabled: AIChatService.shared.hasDeepSeekKey,
                onHoverChanged: { [weak self] inside in self?.setDockHovered(inside) }))
        }
        let size = NSRect(x: 0, y: 0,
                          width: expanded ? Metrics.expW : Metrics.dockW,
                          height: expanded ? Metrics.expH : Metrics.dockH)
        if let host = dockHosting {
            host.rootView = root                 // 同一视图切换,不重建 hostingView
            host.frame = size
        } else {
            let host = NSHostingView(rootView: root)
            host.frame = size
            host.autoresizingMask = [.width, .height]
            p.contentView?.addSubview(host)
            dockHosting = host
        }
    }

    // MARK: - 角色定位:胶囊绑定设置里选中的角色(promptRole),查其在屏坐标
    private func petScreenRect() -> NSRect? {
        let role = AIChatService.shared.promptRole
        let cmd = role.isEmpty ? "pos:" : "posof:\(role)"
        guard let resp = JavaBridge.shared.send(cmd),
              resp.hasPrefix("OK:pos:") else { return nil }
        let first = resp.dropFirst("OK:pos:".count).split(separator: ";").first
        guard let first, !first.isEmpty else { return nil }   // 角色未召唤 → 不显示
        let parts = first.split(separator: ",")
        guard parts.count == 2, let ax = Int(parts[0]), let ay = Int(parts[1]) else { return nil }
        // 引擎 AWT 坐标是物理像素(CGWindowList 同体系),AppKit frame 用逻辑点 → 除以 backingScale
        let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
        let screenH = NSScreen.screens.first?.frame.height ?? 900
        let lx = CGFloat(ax) / scale
        let ly = screenH - CGFloat(ay) / scale
        return NSRect(x: lx, y: ly, width: 128 / scale, height: 128 / scale)
    }

    private func screenFrame(for pet: NSRect) -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.contains(pet.origin) } ?? NSScreen.main
        return screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private var lastDockFrame: NSRect = .zero
    private var lastBubbleFrame: NSRect = .zero
    // 平滑跟随:轮询只更新目标帧,60fps 定时器做插值(setFrame 逐帧过渡,消除 400ms 跳跃)
    private var targetDockFrame: NSRect?
    private var targetBubbleFrame: NSRect?
    private var smoothTimer: Timer?
    /// Q 弹缩放(1.0 常态 / 1.06 悬停,每帧 lerp;作用在 contentView layer = 玻璃+内容一起弹)
    private var dockScale: CGFloat = 1.0
    private var dockScaleTarget: CGFloat = 1.0

    private func placeDock(_ pet: NSRect? = nil) {
        guard let p = panel, let pet = pet ?? petScreenRect() else { return }
        let w = expanded ? Metrics.expW : Metrics.dockW
        let h = expanded ? Metrics.expH : Metrics.dockH
        var x = pet.midX - w / 2
        var y = pet.minY - 4 - h
        let s = screenFrame(for: pet)
        x = min(max(x, s.minX + 8), s.maxX - w - 8)
        // 始终在角色下方居中;贴屏幕底时 clamp 到底边(不再跳到头顶)
        y = min(max(y, s.minY + 8), s.maxY - h - 8)
        let frame = NSRect(x: x, y: y, width: w, height: h)
        guard frame != lastDockFrame else { return }
        lastDockFrame = frame
        if let cur = panel?.frame, hypot(frame.midX - cur.midX, frame.midY - cur.midY) > 260
            || !(panel?.isVisible ?? false) {
            panel?.setFrame(frame, display: false)        // 首次/远距离直接跳
        }
        targetDockFrame = frame
        lastDockFrame = frame
    }

    private func placeBubble(_ pet: NSRect? = nil) {
        guard let p = replyPanel, let pet = pet ?? petScreenRect() else { return }
        let w = Metrics.bubbleW, h = Metrics.bubbleH
        let s = screenFrame(for: pet)
        var x = pet.maxX + 12
        if x + w > s.maxX - 8 { x = pet.minX - w - 12 }
        if x < s.minX + 8 { x = pet.midX - w / 2 }
        var y = pet.midY - h / 2 + 64
        y = min(max(y, s.minY + 8), s.maxY - h - 8)
        let frame = NSRect(x: x, y: y, width: w, height: h)
        guard frame != lastBubbleFrame else { return }
        lastBubbleFrame = frame
        if let cur = replyPanel?.frame, hypot(frame.midX - cur.midX, frame.midY - cur.midY) > 320
            || !(replyPanel?.isVisible ?? false) {
            replyPanel?.setFrame(frame, display: false)
        }
        targetBubbleFrame = frame
    }

    // MARK: 60fps 平滑插值(lerp 0.28/帧),丝滑跟随
    private func startSmoothFollow() {
        guard smoothTimer == nil else { return }
        smoothTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            func lerp(_ p: NSPanel?, _ target: NSRect?) {
                guard let p, let target, p.isVisible else { return }
                let cur = p.frame
                let dx = target.origin.x - cur.origin.x
                let dy = target.origin.y - cur.origin.y
                if abs(dx) < 0.4 && abs(dy) < 0.4 {
                    if cur != target { p.setFrame(target, display: false) }
                    return
                }
                let nx = cur.origin.x + dx * 0.55
                let ny = cur.origin.y + dy * 0.55
                p.setFrame(NSRect(x: nx, y: ny, width: cur.width, height: cur.height),
                           display: false)
            }
            lerp(self.panel, self.targetDockFrame)
            lerp(self.replyPanel, self.targetBubbleFrame)
            // Q 弹:缩放向目标插值,作用在 contentView 的 layer(玻璃与内容同步缩放)
            if abs(self.dockScale - self.dockScaleTarget) > 0.001 {
                self.dockScale += (self.dockScaleTarget - self.dockScale) * 0.22
                self.panel?.contentView?.layer?.setAffineTransform(
                    CGAffineTransform(scaleX: self.dockScale, y: self.dockScale))
            }
        }
    }

    // MARK: - 胶囊常驻跟随选中角色(后台查位置,仅变化时主线程更新;角色未召唤时隐藏)
    func startFollow() {
        guard followTask == nil else { return }
        startSmoothFollow()
        followTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 80_000_000)   // 12.5Hz 目标刷新(400ms 太钝,跟随时每 0.4s 才拐一次弯)
                guard let self else { continue }
                guard UserDefaults.standard.bool(forKey: "aiChatEnabled") else {
                    await MainActor.run { self.panel?.orderOut(nil) }   // 总开关关闭 → 隐藏
                    continue
                }
                let pet = self.petScreenRect()          // 后台线程同步 TCP
                await MainActor.run {
                    if let pet {
                        _ = self.ensurePanel()
                        self.placeDock(pet)
                        self.panel?.orderFrontRegardless()   // 常驻显示
                        if self.replyPanel?.isVisible == true { self.placeBubble(pet) }
                    } else if !self.expanded, self.replyPanel?.isVisible != true {
                        self.panel?.orderOut(nil)            // 选中角色不在屏上 → 隐藏
                    } else if self.expanded || self.replyPanel?.isVisible == true {
                        self.placeBubble()
                    }
                }
            }
        }
    }

    private func scheduleHide() {
        hoverHideTask?.cancel()
        hoverHideTask = Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !self.expanded, self.replyPanel?.isVisible != true else { return }
            let pet = self.petScreenRect()   // 后台线程同步 TCP
            guard let pet else { return }
            let outside = await MainActor.run {
                !NSMouseInRect(NSEvent.mouseLocation, pet.insetBy(dx: -30, dy: -30), true)
            }
            if outside { await MainActor.run { self.panel?.orderOut(nil) } }
        }
    }

    // MARK: - 展开/收起
    private func toggleInput() {
        expanded.toggle()
        let p = ensurePanel()
        refreshHosting()
        // 以当前胶囊中心为锚点弹性展开/收起(用 animator,不瞬间跳变)
        let w = expanded ? Metrics.expW : Metrics.dockW
        let h = expanded ? Metrics.expH : Metrics.dockH
        let old = p.frame
        let target = NSRect(x: old.midX - w / 2, y: old.midY - h / 2, width: w, height: h)
        lastDockFrame = target
        targetDockFrame = target        // 同步插值目标,避免平滑器把窗口拉回旧位置
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.32
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.05, 0.3, 1.0)
            p.animator().setFrame(target, display: false)
        }
        p.orderFrontRegardless()
        if expanded { p.makeKey() }
    }

    /// 悬停 Q 弹(1.0↔1.06)
    func setDockHovered(_ inside: Bool) {
        dockScaleTarget = inside ? 1.06 : 1.0
    }

    // MARK: - 对话提交(由 SwiftUI 输入条回调)
    func submit(_ text: String) {
        guard AIChatService.shared.isConfigured else {
            showReply("請先在右鍵「設定」配置 API 提供商與 APIKey。")
            return
        }
        // 对话绑定设置里选中的角色(其专属提示词决定人设)
        let petName = AIChatService.shared.promptRole.isEmpty
            ? AIConfigWindow.currentPetName()
            : AIChatService.shared.promptRole
        collapseDock()                       // 发送后输入条自动收起
        busy = true
        // 事件气泡:思考链路开始
        AgentCaptionWindow.shared.show("\(petName) 思考中…", detail: "AI 思考鏈路", event: "thinking")
        showReply("思考中…", loading: true)
        Task {
            do {
                let reply = try await AIChatService.shared.chat(text, petName: petName)
                let reasoning = AIChatService.shared.lastReasoning
                await MainActor.run {
                    if let r = reasoning, !r.isEmpty {
                        self.playReasoningChain(r)      // 事件气泡回放思考过程
                    } else {
                        AgentCaptionWindow.shared.show("思考完成", detail: "已生成回覆", event: "done")
                    }
                    self.showReply(reply)
                }
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                await MainActor.run {
                    AgentCaptionWindow.shared.show("回覆失敗", detail: String(msg.prefix(60)), event: "error")
                    self.showReply(":( \(msg)\n\n請檢查設定後再試一次。")
                }
            }
            await MainActor.run { self.busy = false }
        }
    }

    /// 事件气泡按句回放思考过程(非流式下模拟链路节奏)
    private func playReasoningChain(_ reasoning: String) {
        let sentences = reasoning
            .split(whereSeparator: { "。！？\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !sentences.isEmpty else {
            AgentCaptionWindow.shared.show("思考完成", detail: "已生成回覆", event: "done")
            return
        }
        let steps = Array(sentences.prefix(6))
        for (i, s) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9 * Double(i)) {
                AgentCaptionWindow.shared.show("思考 \(i + 1)/\(steps.count)",
                                               detail: String(s.prefix(40)),
                                               event: "thinking")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9 * Double(steps.count) + 0.6) {
            AgentCaptionWindow.shared.show("思考完成", detail: "已生成回覆", event: "done")
        }
    }

    /// 收起输入条(弹性动画)
    private func collapseDock() {
        guard expanded else { return }
        expanded = false
        refreshHosting()
        let w = Metrics.dockW, h = Metrics.dockH
        let old = panel?.frame ?? .zero
        let target = NSRect(x: old.midX - w / 2, y: old.midY - h / 2, width: w, height: h)
        lastDockFrame = target
        targetDockFrame = target
        if let p = panel {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.3
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.05, 0.3, 1.0)
                p.animator().setFrame(target, display: false)
            }
        }
    }

    // MARK: - 回复气泡(SwiftUI 原生液态玻璃)
    private func ensureReplyPanel() -> NSPanel {
        if let p = replyPanel { return p }
        let p = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: Metrics.bubbleW, height: Metrics.bubbleH),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        // 1:1 材质:NSGlassEffectView 宿主(圆角矩形) + 透明 SwiftUI 内容
        let container = NSView(frame: NSRect(x: 0, y: 0, width: Metrics.bubbleW, height: Metrics.bubbleH))
        container.wantsLayer = true
        let glass = NSGlassEffectView(frame: container.bounds)
        glass.autoresizingMask = [.width, .height]
        glass.cornerRadius = 18
        if #available(macOS 27.0, *) {
            glass.style = .regular
            glass.effectIsInteractive = false
        }
        glass.tintColor = NSColor.white.withAlphaComponent(0.52)
        container.addSubview(glass)
        p.contentView = container
        replyPanel = p
        refreshReplyHosting("")
        return p
    }

    private func refreshReplyHosting(_ text: String) {
        guard let p = replyPanel else { return }
        let root = AIReplyBubble(text: text, onClose: { [weak self] in self?.closeReply() })
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(x: 0, y: 0, width: Metrics.bubbleW, height: Metrics.bubbleH)
        p.contentView?.addSubview(host)     // 叠加在玻璃之上
    }

    func showReply(_ text: String, loading: Bool = false) {
        let p = ensureReplyPanel()
        refreshReplyHosting(text)
        if loading {
            replyTask?.cancel()
            replyTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                await MainActor.run { self?.replyPanel?.orderOut(nil) }
            }
        }
        placeBubble()
        p.orderFrontRegardless()
    }

    @objc private func closeReply() {
        replyPanel?.orderOut(nil)
        replyTask?.cancel()
    }

    // MARK: - 录音(DeepSeek ASR:16k/16bit/mono WAV)
    private func toggleRecord() {
        if recording { stopAndTranscribe() } else { startRecording() }
    }

    private func startRecording() {
        guard !recording else { return }
        AVAudioApplication.requestRecordPermission { [weak self] ok in
            guard let self else { return }
            guard ok else {
                DispatchQueue.main.async { self.showReply("需要麥克風權限才能語音輸入。") }
                return
            }
            do {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("jpet-speech.wav")
                try? FileManager.default.removeItem(at: url)
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                ]
                let rec = try AVAudioRecorder(url: url, settings: settings)
                rec.record(forDuration: 120)
                self.recorder = rec
                self.recording = true
                DispatchQueue.main.async {
                    self.showReply("錄音中…再點一次波形圖示結束(最長 120 秒)。")
                }
            } catch {
                DispatchQueue.main.async { self.showReply("錄音啟動失敗:\(error.localizedDescription)") }
            }
        }
    }

    private func stopAndTranscribe() {
        recording = false
        guard let rec = recorder else { return }
        let url = rec.url
        rec.stop()
        recorder = nil
        showReply("辨識中…", loading: true)
        Task {
            do {
                let text = try await AIChatService.shared.transcribe(wavURL: url)
                await MainActor.run { self.submit(text) }
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                await MainActor.run { self.showReply("語音辨識失敗:\(msg)") }
            }
        }
    }
}
