// PetdexGallery.swift
// 在线宠物图库：读取 petdex.dev 清单，搜索 / 一键安装

import Foundation
import SwiftUI

struct GalleryPet: Identifiable, Decodable, Hashable {
    let slug: String
    let displayName: String
    let kind: String?
    let submittedBy: String?
    let spritesheetUrl: String
    var id: String { slug }
}

private struct ManifestResponse: Decodable {
    let generatedAt: String?
    let total: Int?
    let pets: [GalleryPet]
}

final class PetdexGallery: ObservableObject {
    static let shared = PetdexGallery()
    static let manifestURL = URL(string: "https://petdex.dev/api/manifest")!

    @Published private(set) var all: [GalleryPet] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var installed: Set<String> = []
    /// 由图库视图注入 toast 回调（安装失败的具体原因直达 UI）
    var viewModelToast: ((String) -> Void)?
    @Published var query: String = ""

    private var lastLoaded: Date?

    var cacheURL: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("JPetRemAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("petdex-manifest.json")
    }

    /// 搜索结果（默认只显示前 200 条，避免一次性建太多视图）
    var results: [GalleryPet] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let base = q.isEmpty
            ? all
            : all.filter {
                $0.displayName.lowercased().contains(q) || $0.slug.lowercased().contains(q)
            }
        return Array(base.prefix(200))
    }

    /// 载入清单：24 小时内用缓存
    func load(force: Bool = false) {
        if loading { return }
        if !force, let t = lastLoaded, Date().timeIntervalSince(t) < 86_400, !all.isEmpty { return }
        if !force, all.isEmpty,
           let cached = Self.decode(try? Data(contentsOf: cacheURL)) {
            let mtime = (try? cacheURL.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if let mtime, Date().timeIntervalSince(mtime) < 86_400, !cached.isEmpty {
                all = cached
                lastLoaded = Date()
                installed = PetdexImport.installedIDs()
                return
            }
        }
        loading = true
        error = nil
        var req = URLRequest(url: Self.manifestURL)
        req.timeoutInterval = 30
        URLSession.shared.dataTask(with: req) { [weak self] data, _, err in
            guard let self else { return }
            let parsed = data.flatMap(Self.decode)
            DispatchQueue.main.async {
                self.loading = false
                if let parsed {
                    self.all = parsed
                    self.lastLoaded = Date()
                    if let data { try? data.write(to: self.cacheURL) }
                } else {
                    self.error = err?.localizedDescription ?? "manifest 解析失败"
                }
                self.installed = PetdexImport.installedIDs()
            }
        }.resume()
    }

    private static func decode(_ data: Data?) -> [GalleryPet]? {
        guard let data else { return nil }
        return (try? JSONDecoder().decode(ManifestResponse.self, from: data))?.pets
    }

    /// 下载图册 → 转成 ShimejiEE 帧序列
    func install(_ pet: GalleryPet, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: pet.spritesheetUrl) else { completion(false); return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data else { DispatchQueue.main.async { completion(false) }; return }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("pdsheet-\(pet.slug)-\(UUID().uuidString).webp")
            try? data.write(to: tmp)
            let ok = PetdexImport.convertSheet(id: pet.slug,
                                               displayName: pet.displayName,
                                               sheetURL: tmp,
                                               remoteURL: url)
            let failMsg = PetdexImport.lastConvertError
            try? FileManager.default.removeItem(at: tmp)
            DispatchQueue.main.async {
                if ok { self.installed.insert(pet.slug) }
                completion(ok)
                if !ok, let failMsg {
                    self.viewModelToast?(failMsg)
                }
            }
        }.resume()
    }
}

// MARK: - 图库面板

// MARK: - 图库预览图：下载 spritesheet 裁第一帧做角色形象，磁盘缓存避免重复下载大图
/// 下载限流：每个 sprite 约 2MB，并发挤爆代理会全军卡死，最多同时 2 个
private actor PetdexDownloadGate {
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let maxConcurrent = 2

    func enter() async {
        if running < maxConcurrent {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func leave() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume()   // 名额直接转移给下一个
        } else {
            running -= 1
        }
    }
}

/// 下载队列状态（actor：天然线程安全，替代 async 上下文里的 NSLock）
private actor PetdexQueueState {
    private var queue: [URL] = []
    private var queued: Set<String> = []
    private var pumpRunning = false

    /// 返回 true = 需要启动下载泵
    func append(_ url: URL, key: String, cap: Int = 60) -> Bool {
        if queued.contains(key) { return false }
        queued.insert(key)
        queue.append(url)
        if queue.count > cap { queue.removeFirst() }   // 丢最旧的
        if pumpRunning { return false }
        pumpRunning = true
        return true
    }

    /// 取下一个待下载项；队列空则停泵并返回 nil
    func next() -> URL? {
        guard !queue.isEmpty else {
            pumpRunning = false
            return nil
        }
        return queue.removeFirst()
    }

    func markDone(key: String) { queued.remove(key) }
}

final class PetdexPreviewStore {
    static let shared = PetdexPreviewStore()
    private let mem = NSCache<NSString, NSImage>()
    private let dir: URL
    private let gate = PetdexDownloadGate()
    private let state = PetdexQueueState()
    private let session: URLSession

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("JPetRemAI/petdex-previews", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        dir = base
        mem.countLimit = 800
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 120
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.connectionProxyDictionary = [:]   // 系统代理对该站点分流慢且偶发 TLS 错，直连更快
        session = URLSession(configuration: cfg)
    }

    /// 缓存键取 spritesheet URL 的目录段（petdex 带版本 hash，稳定唯一）
    private static func key(for url: URL) -> String {
        let dirPart = url.deletingLastPathComponent().lastPathComponent
        return dirPart.isEmpty ? url.lastPathComponent : dirPart
    }

    /// 命中缓存（内存→磁盘）。不阻塞、不下载
    func cachedImage(for url: URL) -> NSImage? {
        let key = Self.key(for: url)
        if let hit = mem.object(forKey: key as NSString) { return hit }
        let file = dir.appendingPathComponent(key + ".png")
        if let hit = NSImage(contentsOf: file) {
            mem.setObject(hit, forKey: key as NSString)
            return hit
        }
        return nil
    }

    /// 加入下载队列（FIFO，上限 60 防止瞬时 appear 风暴塞满带宽），由独立下载泵消费。
    /// 下载泵不挂在视图 task 上，cell 被回收也不会取消下载，写完缓存视图轮询自会拿到。
    func enqueue(_ url: URL) {
        let key = Self.key(for: url)
        // 10 分钟内失败过的不重试（负缓存）
        let errFile = dir.appendingPathComponent(key + ".err")
        if let t = try? errFile.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           Date().timeIntervalSince(t) < 600 {
            return
        }
        Task { [state] in
            if await state.append(url, key: key) {
                await Self.shared.pump()
            }
        }
    }

    private func pump() async {
        while let url = await state.next() {
            await gate.enter()
            await download(url)
            await gate.leave()
        }
    }

    private func download(_ url: URL) async {
        let key = Self.key(for: url)
        let file = dir.appendingPathComponent(key + ".png")
        do {
            let (data, _) = try await session.data(from: url)
            if let img = Self.firstFrame(from: data) {
                if let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: file, options: .atomic)
                }
                mem.setObject(img, forKey: key as NSString)
            }
        } catch {
            appendFailure(key: key, message: error.localizedDescription)
            try? Data().write(to: dir.appendingPathComponent(key + ".err"), options: .atomic)
        }
        await state.markDone(key: key)
    }

    /// 失败原因落盘（最多保留 40 行），方便诊断加载不出的情况
    private func appendFailure(key: String, message: String) {
        let f = dir.appendingPathComponent("../petdex-preview-errors.log")
        var lines = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        lines += "\(Int(Date().timeIntervalSince1970)) \(key): \(message)\n"
        let tail = lines.split(separator: "\n").suffix(40).joined(separator: "\n")
        try? tail.write(toFile: f.path, atomically: true, encoding: .utf8)
    }

    /// petdex 图册 8 列 × N 行，帧 192×208；取第 0 行第一个非空帧（idle 形象）
    static func firstFrame(from data: Data) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = sheet.width, h = sheet.height
        let fw = w / 8
        guard fw > 0 else { return nil }
        let fh0 = Double(w) / 8 * 208.0 / 192.0
        let rows = max(1, Int((Double(h) / fh0).rounded()))
        let fh = h / rows
        for c in 0..<min(4, 8) {
            guard let frame = sheet.cropping(to: CGRect(x: c * fw, y: 0, width: fw, height: fh)),
                  !isBlank(frame) else { continue }
            let rep = NSBitmapImageRep(cgImage: frame)
            let img = NSImage(size: NSSize(width: fw, height: fh))
            img.addRepresentation(rep)
            return img
        }
        return nil
    }

    private static func isBlank(_ img: CGImage) -> Bool {
        guard let data = img.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { return true }
        let n = CFDataGetLength(data)
        var opaque = 0
        var i = 3
        while i < n {
            if bytes[i] > 20 { opaque += 1 }
            i += 4
        }
        return Double(opaque) / Double(max(1, img.width * img.height)) < 0.02
    }
}

private struct PetdexPreview: View {
    let pet: GalleryPet
    @State private var img: NSImage?

    var body: some View {
        Group {
            if let img {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                Text(String(pet.displayName.prefix(1)).uppercased())
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: pet.slug) {
            guard let url = URL(string: pet.spritesheetUrl) else { return }
            let store = PetdexPreviewStore.shared
            // 轮询缓存（下载泵独立于视图运行）：先查一次，未命中就入队，每 0.6s 查一次，最多 ~45s
            if let hit = store.cachedImage(for: url) {
                img = hit
                return
            }
            store.enqueue(url)
            for _ in 0..<75 {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if Task.isCancelled { return }
                if let hit = store.cachedImage(for: url) {
                    img = hit
                    return
                }
            }
        }
    }
}

struct PetdexGalleryView: View {
    @EnvironmentObject var i18n: I18NManager
    @EnvironmentObject var viewModel: PetViewModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var gallery = PetdexGallery.shared
    @State private var busy: String?

    private let cols = [GridItem(.adaptive(minimum: 132, maximum: 180), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(i18n["gallery.search"], text: $gallery.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                if gallery.loading { ProgressView().controlSize(.small) }
                Button(i18n["gallery.close"]) { dismiss() }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.25)

            if let e = gallery.error, gallery.all.isEmpty {
                VStack(spacing: 8) {
                    Text(e).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Button(i18n["gallery.retry"]) { gallery.load(force: true) }
                        .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(gallery.results) { pet in
                            card(pet)
                        }
                    }
                    .padding(16)
                }
                .scrollIndicators(.never)
            }

            Divider().opacity(0.25)
            HStack {
                Text(i18n["gallery.count"] + " \(gallery.all.count)")
                    .font(.system(size: 11.5)).foregroundStyle(.tertiary)
                Spacer()
                Text("petdex.dev").font(.system(size: 11.5)).foregroundStyle(.quaternary)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .frame(width: 640, height: 520)
        .onAppear {
            gallery.load()
            let vm = viewModel
            gallery.viewModelToast = { [weak vm] msg in vm?.showToast(msg) }
        }
    }

    private func card(_ pet: GalleryPet) -> some View {
        let isInstalled = gallery.installed.contains(pet.slug)
        let working = busy == pet.slug
        return VStack(spacing: 6) {
            Button {
                if let url = URL(string: "https://petdex.dev/pets/\(pet.slug)") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor.opacity(0.10))
                    PetdexPreview(pet: pet)
                        .padding(10)
                }
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .aspectRatio(1, contentMode: .fit)

            Text(pet.displayName)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)

            Button {
                guard !isInstalled, !working else { return }
                busy = pet.slug
                gallery.install(pet) { ok in
                    busy = nil
                    if ok {
                        viewModel.refreshCharacters()
                        viewModel.showToast("\(pet.displayName) ✓")
                    } else {
                        viewModel.showToast("安装失败：\(pet.displayName)")
                    }
                }
            } label: {
                Text(isInstalled ? i18n["gallery.installed"]
                                 : (working ? i18n["gallery.installing"] : i18n["gallery.install"]))
                    .font(.system(size: 11.5))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .disabled(isInstalled || working)
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
