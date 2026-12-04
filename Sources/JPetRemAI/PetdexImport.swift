// PetdexImport.swift
// 把 petdex 格式的宠物（pet.json + spritesheet）转换成 ShimejiEE 可直接加载的帧序列

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum PetdexImport {

    struct Pet: Identifiable {
        let id: String          // 目录名
        let displayName: String
        let dir: URL
        var installedName: String { "pd_\(id)" }
    }

    /// 图标/帧命名沿用全局 actions.xml 的约定（shime1...shime46）
    /// 行序：0 idle / 1 run-right / 2 run-left / 3 waving / 4 jumping / 5 failed / 6 waiting / 7 running / 8 review
    private static let mapping: [Int: (row: Int, frame: Int)] = [
        1: (0, 0), 2: (2, 0), 3: (2, 2), 4: (4, 3),
        5: (0, 1), 6: (0, 2), 7: (0, 3), 8: (0, 4), 9: (0, 5), 10: (0, 6),
        11: (6, 0), 12: (7, 0), 13: (7, 1), 14: (7, 2),
        15: (6, 1), 16: (6, 2), 17: (6, 3),
        18: (4, 0), 19: (4, 1), 20: (2, 4), 21: (5, 0), 22: (4, 0),
        23: (7, 3), 24: (7, 4), 25: (7, 5),
        26: (6, 4), 27: (6, 5), 28: (6, 6), 29: (6, 7),
        30: (3, 0), 31: (3, 1), 32: (3, 2), 33: (3, 3),
        34: (2, 1), 35: (2, 3), 36: (2, 5), 37: (3, 4),
        38: (3, 5), 39: (3, 6), 40: (3, 7), 41: (0, 7),
        42: (1, 0), 43: (1, 1), 44: (1, 2), 45: (1, 3), 46: (1, 4),
    ]

    static var searchDirs: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent(".petdex/pets"),
            home.appendingPathComponent(".codex/pets"),
        ]
    }

    /// 扫描本机已安装的 petdex 宠物
    static func scan() -> [Pet] {
        var result: [Pet] = []
        var seen = Set<String>()
        for dir in searchDirs {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
            ) else { continue }
            for item in items {
                let json = item.appendingPathComponent("pet.json")
                guard FileManager.default.fileExists(atPath: json.path) else { continue }
                let id = item.lastPathComponent
                guard !seen.contains(id) else { continue }
                seen.insert(id)
                var name = id
                if let data = try? Data(contentsOf: json),
                   let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let n = obj["displayName"] as? String, !n.isEmpty {
                    name = n
                }
                result.append(Pet(id: id, displayName: name, dir: item))
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    /// 转换成 ShimejiEE 帧序列，写进 App 内的 img/pd_<id>
    @discardableResult
    static func convert(_ pet: Pet) -> Bool {
        var sheetName = "spritesheet.webp"
        if let data = try? Data(contentsOf: pet.dir.appendingPathComponent("pet.json")),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let s = obj["spritesheetPath"] as? String, !s.isEmpty {
            sheetName = s
        }
        return convertSheet(id: pet.id,
                            displayName: pet.displayName,
                            sheetURL: pet.dir.appendingPathComponent(sheetName))
    }

    /// 直接拿一张图册文件转换（在线图库用）
    @discardableResult
    static func convertSheet(id: String, displayName: String, sheetURL: URL) -> Bool {
        let imgBase = Bundle.main.bundlePath + "/Contents/Resources/img"
        let outDir = URL(fileURLWithPath: imgBase).appendingPathComponent("pd_\(id)")
        try? FileManager.default.removeItem(at: outDir)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        guard let src = CGImageSourceCreateWithURL(sheetURL as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return false }

        let cols = 8, frameW = 192, frameH = 208
        let rows = max(1, sheet.height / frameH)
        let canvas = 128
        let scale = CGFloat(canvas) / CGFloat(frameH)

        func frameImage(_ row: Int, _ idx: Int) -> CGImage? {
            let r = min(max(row, 0), rows - 1)
            let c = min(max(idx, 0), cols - 1)
            return sheet.cropping(to: CGRect(x: c * frameW, y: r * frameH, width: frameW, height: frameH))
        }

        for i in 1...46 {
            let m = mapping[i] ?? (0, 0)
            guard let srcFrame = frameImage(m.row, m.frame),
                  let ctx = CGContext(data: nil, width: canvas, height: canvas,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))
            let w = CGFloat(frameW) * scale
            let h = CGFloat(frameH) * scale
            ctx.draw(srcFrame, in: CGRect(x: (CGFloat(canvas) - w) / 2, y: 0, width: w, height: h))
            guard let out = ctx.makeImage() else { continue }
            write(out, to: outDir.appendingPathComponent("shime\(i).png"))
        }

        // 列表缩略图
        if let idle = frameImage(0, 0), let ctx = CGContext(
            data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.clear(CGRect(x: 0, y: 0, width: 128, height: 128))
            if let square = idle.cropping(to: CGRect(x: 0, y: 0, width: frameH, height: frameH)) {
                ctx.draw(square, in: CGRect(x: 0, y: 0, width: 128, height: 128))
                if let icon = ctx.makeImage() {
                    write(icon, to: outDir.appendingPathComponent("icon.png"))
                    write(icon, to: outDir.appendingPathComponent("avatar.png"))
                }
            }
        }
        return true
    }

    private static func write(_ image: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    /// 本机已安装（img 里已存在 pd_ 目录）
    static func installedIDs() -> Set<String> {
        let imgBase = Bundle.main.bundlePath + "/Contents/Resources/img"
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: imgBase) else { return [] }
        return Set(items.filter { $0.hasPrefix("pd_") }.map { String($0.dropFirst(3)) })
    }
}
