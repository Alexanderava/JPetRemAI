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
                                               sheetURL: tmp)
            try? FileManager.default.removeItem(at: tmp)
            DispatchQueue.main.async {
                if ok { self.installed.insert(pet.slug) }
                completion(ok)
            }
        }.resume()
    }
}

// MARK: - 图库面板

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
        .onAppear { gallery.load() }
    }

    private func card(_ pet: GalleryPet) -> some View {
        let isInstalled = gallery.installed.contains(pet.slug)
        let working = busy == pet.slug
        return VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.10))
                Text(String(pet.displayName.prefix(1)).uppercased())
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 78)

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
