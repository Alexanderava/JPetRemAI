// PetdexImport.swift
// 把 petdex 格式的宠物（pet.json + spritesheet）转换成 ShimejiEE 可直接加载的帧序列

import Foundation
import AppKit
import AppKit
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
    ///
    /// Walk/Run 的循环是 [shime1, shime2, shime1, shime3]：
    ///   shime1 = 正面站立（接触帧），shime2/3 = 侧面跑姿里**互补的步幅对**。
    ///   之前取 (2,0)/(2,2) 相位几乎一样，走起来一顿一顿；用下半身像素差挑出 f5↔f6 这对。
    private static let mapping: [Int: (row: Int, frame: Int)] = [
        1: (0, 0), 2: (2, 5), 3: (2, 6), 4: (4, 3),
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

    /// 映射表版本：改了 mapping 或 conf 生成逻辑就 +1，启动时会自动重转换旧宠物
    /// v2 = 步幅对修复；v3 = 每套角色独立 actions.xml（眨眼/张嘴/侧面行走）
    /// v7 = Walk/Run/Dash 跑姿统一翻转成朝左（引擎约定）+ runFlip 标记(mapping.json)
    /// v8 = 跑步跨步调密（velocity 减小/帧停留加长）
    /// v9 = Run 提速一档(-3/3),Dash -6/3(22:跑起来有点慢)
    /// v10 = 帧停留 3→2 消除「单脚跳」感(22 反馈)
    /// v11 = 迈步减半 Run -2/Dash -3(22 反馈)
    /// v12 = 迈步再减半 Run -1/Dash -2(整数最小步距)
    /// v13 = 修复原子转换丢 behaviors.xml(conf 目录先建再写)
    static let mappingVersion = 13

    /// 源图册 URL（图库装的宠物本机没有源文件，靠它重转换）
    static func sourceURLFile(for installedName: String) -> URL {
        URL(fileURLWithPath: Bundle.main.bundlePath + "/Contents/Resources/img/\(installedName)/source.txt")
    }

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

    /// 直接拿一张图册文件转换（在线图库用）；sourceURL 用于日后映射升级时重新下载
    /// 并发保护：启动自愈 refreshStale 与图库安装可能同时写同一目录
    private static let convertLock = NSLock()
    /// 最近一次转换失败的原因（供安装 UI 提示，比静默 false 友好）
    static var lastConvertError: String?

    @discardableResult
    static func convertSheet(id: String, displayName: String, sheetURL: URL,
                             remoteURL: URL? = nil) -> Bool {
        convertLock.lock()
        defer { convertLock.unlock() }
        lastConvertError = nil

        let imgBase = Bundle.main.bundlePath + "/Contents/Resources/img"
        // v6:目录名直接用 id(不再加 pd_ 前缀);旧 pd_ 目录由 installedIDs/翻译层兼容
        let outDir = URL(fileURLWithPath: imgBase).appendingPathComponent(id)
        // v7:重转前先读旧标记——跑步帧朝向(runFlip)是人工/图库确认的素材事实,必须跨重转保留
        let oldMarker = (try? Data(contentsOf: outDir.appendingPathComponent("mapping.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        // v14:旧标记优先(人工/历史确认);首次导入自动检测跑姿朝向(Vision 人脸),
        //      检不出时回退翻转——保证 petdex 下载的角色不会倒跑
        var runFlip = oldMarker?["runFlip"] as? Bool
        // v9:原子转换——实际写到临时目录,全部成功后才替换;中途失败不再丢已装角色
        let workDir = URL(fileURLWithPath: imgBase).appendingPathComponent(".wip-\(id)")
        try? FileManager.default.removeItem(at: workDir)
        // 预检可写（分享场景：app 在 /Applications 普通用户或签名保护下 bundle 不可写）
        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            lastConvertError = "无法写入 App 目录（\(error.localizedDescription)）——请把 App 移到用户目录（如桌面/家目录）后再安装在线宠物"
            return false
        }

        guard let src = CGImageSourceCreateWithURL(sheetURL as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            lastConvertError = "图册解析失败"
            return false
        }

        let cols = 8, frameW = 192, frameH = 208
        let rows = max(1, sheet.height / frameH)
        let canvas = 128
        let scale = CGFloat(canvas) / CGFloat(frameH)

        func frameImage(_ row: Int, _ idx: Int) -> CGImage? {
            let r = min(max(row, 0), rows - 1)
            let c = min(max(idx, 0), cols - 1)
            return sheet.cropping(to: CGRect(x: c * frameW, y: r * frameH, width: frameW, height: frameH))
        }

        // 首次导入:裁 run 行首帧做朝向检测(官方规范 row1 = running-right)
        if runFlip == nil {
            if let probe = frameImage(1, 0) {
                runFlip = FacingDetector.shouldFlip(
                    nsImage: NSImage(cgImage: probe, size: NSSize(width: frameW, height: frameH)))
            } else {
                runFlip = true
            }
        }

        // 首次导入:裁 run 行首帧做朝向检测(官方规范 row1 = running-right)
        if runFlip == nil {
            if let probe = frameImage(1, 0) {
                runFlip = FacingDetector.shouldFlip(
                    nsImage: NSImage(cgImage: probe, size: NSSize(width: frameW, height: frameH)))
            } else {
                runFlip = true
            }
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
            write(out, to: workDir.appendingPathComponent("shime\(i).png"))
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
                    write(icon, to: workDir.appendingPathComponent("icon.png"))
                    write(icon, to: workDir.appendingPathComponent("avatar.png"))
                }
            }
        }

        // 每套角色独立 actions.xml：
        //  - Stand 用 idle 行全部帧 → 会眨眼/张嘴（全局版是单帧定格 250 tick）
        //  - Walk/Run/Dash 全程用侧面跑姿 → 走路不再「走一步回一次头」
        //  - Sit 用 waiting 行 → 坐着也有小动作
        //  - v6: Cheer/Shy/Pose 三个新动作 → 进右键「觸發行為」菜单
        generatePerSetConf(outDir: workDir, id: id, sheet: sheet, rows: rows,
                           frameW: frameW, frameH: frameH, canvas: canvas, scale: scale,
                           runFlip: runFlip ?? true)

        // 写映射版本标记 + 图库源地址（供日后映射升级自愈）
        var marker: [String: Any] = ["v": mappingVersion, "runFlip": runFlip ?? true]
        if let remoteURL { marker["source"] = remoteURL.absoluteString }
        if let data = try? JSONSerialization.data(withJSONObject: marker) {
            try? data.write(to: workDir.appendingPathComponent("mapping.json"))
        }
        // v9:全部写完才原子替换——转换失败不损已装角色
        try? FileManager.default.removeItem(at: outDir)
        try? FileManager.default.moveItem(at: workDir, to: outDir)
        return true
    }

    /// 该帧是否基本为空（alpha 覆盖太少）——空帧混进循环会让宠物闪没
    private static func isBlank(_ image: CGImage) -> Bool {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let buf = ctx.data else { return true }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = buf.assumingMemoryBound(to: UInt8.self)
        var opaque = 0
        let total = w * h
        var i = 3
        let limit = total * 4
        while i < limit {
            if px[i] > 16 { opaque += 1 }
            i += 4
        }
        return Double(opaque) / Double(total) < 0.02
    }

    /// 从指定行挑出非空帧，写成本套角色自己的帧文件，返回写出的文件序号
    /// flip=true 时水平翻转（row1 是右向跑，翻转后供引擎当左向源图使用，向右跑时引擎再镜像回去）
    private static func exportRowFrames(_ sheet: CGImage, row: Int, prefix: String,
                                        outDir: URL, frameW: Int, frameH: Int,
                                        canvas: Int, scale: CGFloat, flip: Bool = false) -> [Int] {
        let cols = 8
        var kept: [Int] = []
        for c in 0..<cols {
            guard let piece = sheet.cropping(to: CGRect(x: c * frameW, y: row * frameH,
                                                        width: frameW, height: frameH)),
                  !isBlank(piece) else { continue }
            guard let ctx = CGContext(data: nil, width: canvas, height: canvas,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))
            if flip {
                ctx.translateBy(x: CGFloat(canvas), y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            let w = CGFloat(frameW) * scale
            let h = CGFloat(frameH) * scale
            ctx.draw(piece, in: CGRect(x: (CGFloat(canvas) - w) / 2, y: 0, width: w, height: h))
            guard let out = ctx.makeImage() else { continue }
            write(out, to: outDir.appendingPathComponent("\(prefix)\(kept.count).png"))
            kept.append(c)
        }
        return kept
    }

    /// 生成 pd_<id>/conf/actions.xml（引擎优先读 img/<set>/conf/）
    private static func generatePerSetConf(outDir: URL, id: String, sheet: CGImage, rows: Int,
                                           frameW: Int, frameH: Int, canvas: Int, scale: CGFloat,
                                           runFlip: Bool) {
        let globalPath = Bundle.main.bundlePath + "/Contents/Resources/conf/actions.xml"
        guard var xml = try? String(contentsOfFile: globalPath, encoding: .utf8) else { return }

        // v7 朝向定案(实证):引擎约定「无后缀源图朝左」(ImagePairLoader:右图 null 时自动镜像)。
        //   官方规范 row1=running-right(朝右) → 导出时统一翻转成朝左,
        //   向右走 lookRight=true 引擎镜像回朝右 ✓ 向左走原图朝左 ✓。
        //   素材朝向因作者而异(爱蜜莉雅 row1 朝左/蕾姆·菜月昴 row1 朝右,实测) →
        //   runFlip 标记(mapping.json,图库 UI 可切换)允许按角色微调,重转时保留。
        //   v6 注释「row1 原始朝左」为视觉误判,已纠正。
        let idleRow = 0, runRow = 1, waitRow = 6
        guard rows > waitRow else { return }

        // v6：三个新可触发动作的源行。标准 petdex 布局(9 行):
        //   row5=大笑 row7=看书/抱物卖萌 row8=害羞笑
        // 自定义布局(rem-xl 蕾姆): row4=张臂欢呼 row5=低头害羞 row8=托腮卖萌
        let standard = (cheer: 5, shy: 8, pose: 7)
        let remxl = (cheer: 4, shy: 5, pose: 8)
        let specialRows = (id == "rem-xl") ? remxl : standard

        let idleIdx = exportRowFrames(sheet, row: idleRow, prefix: "idle", outDir: outDir,
                                      frameW: frameW, frameH: frameH, canvas: canvas, scale: scale)
        let runIdx = exportRowFrames(sheet, row: runRow, prefix: "run", outDir: outDir,
                                     frameW: frameW, frameH: frameH, canvas: canvas, scale: scale,
                                     flip: runFlip)
        let waitIdx = exportRowFrames(sheet, row: waitRow, prefix: "wait", outDir: outDir,
                                      frameW: frameW, frameH: frameH, canvas: canvas, scale: scale)
        let cheerIdx = rows > specialRows.cheer
            ? exportRowFrames(sheet, row: specialRows.cheer, prefix: "cheer", outDir: outDir,
                              frameW: frameW, frameH: frameH, canvas: canvas, scale: scale) : []
        let shyIdx = rows > specialRows.shy
            ? exportRowFrames(sheet, row: specialRows.shy, prefix: "shy", outDir: outDir,
                              frameW: frameW, frameH: frameH, canvas: canvas, scale: scale) : []
        let poseIdx = rows > specialRows.pose
            ? exportRowFrames(sheet, row: specialRows.pose, prefix: "pose", outDir: outDir,
                              frameW: frameW, frameH: frameH, canvas: canvas, scale: scale) : []

        func poses(_ prefix: String, _ idx: [Int], velocity: String, duration: Int) -> String {
            idx.enumerated().map { i, _ in
                "<Pose Image=\"/\(prefix)\(i).png\" ImageAnchor=\"64,128\" Velocity=\"\(velocity)\" Duration=\"\(duration)\"/>"
            }.joined(separator: "\n                ")
        }

        // Stand：眨眼/张嘴循环
        if idleIdx.count >= 3 {
            xml = patchAnimation(xml, action: "Stand",
                                 poses: poses("idle", idleIdx, velocity: "0,0", duration: 25))
        }
        // Sit：waiting 行小动作
        if waitIdx.count >= 3 {
            xml = patchAnimation(xml, action: "Sit",
                                 poses: poses("wait", waitIdx, velocity: "0,0", duration: 25))
        }
        // Walk/Run/Dash：全程侧面跑姿，朝向由引擎按目标自动镜像
        // v8:petdex 跑步跨步太大(22 反馈)——velocity 调小+帧停留加长,步子变密变慢
        // v9:22 反馈跑起来有点慢 → Run 提回 -3/3,Dash -6/3(介于 v7 与 v8 之间)
        // v10:22 反馈单帧停留太久像「单脚跳」→ Duration 3→2 加快帧切换,velocity 微调保速度
        // v11:22 反馈迈步再缩短一倍 → Run -3→-2、Dash -6→-3(步距减半,步频不变)
        // v12:22 再报迈步还是太长 → Run -2→-1(整数最小步距)、Dash -3→-2
        if runIdx.count >= 4 {
            let walk = poses("run", runIdx, velocity: "-1,0", duration: 4)
            let run = poses("run", runIdx, velocity: "-1,0", duration: 2)
            let dash = poses("run", runIdx, velocity: "-2,0", duration: 2)
            xml = patchAnimation(xml, action: "Walk", poses: walk)
            xml = patchAnimation(xml, action: "Run", poses: run)
            xml = patchAnimation(xml, action: "Dash", poses: dash)
        }

        // v6：三个新动作(Action 与 Behavior 同名,菜单「觸發行為」直接列出)
        // ⚠️ 全局 actions.xml 里有 2 处 </ActionList>(实测),必须在【第一处】前插入,
        //    replace 全替换会插两份 → 引擎报「找到了重複的動作」(实测弹窗"无法建立:蕾姆")
        func appendAction(_ name: String, prefix: String, idx: [Int], duration: Int) {
            guard idx.count >= 2, xml.range(of: "<Action Name=\"\(name)\"") == nil else { return }
            let anim = "<Action Name=\"\(name)\" Type=\"Stay\" BorderType=\"Floor\">\n" +
                "            <Animation>\n                " +
                poses(prefix, idx, velocity: "0,0", duration: duration) +
                "\n            </Animation>\n        </Action>"
            if let r = xml.range(of: "</ActionList>") {
                xml.insert(contentsOf: anim + "\n    ", at: r.lowerBound)
            } else {
                xml = xml + "\n" + anim
            }
        }
        appendAction("Cheer", prefix: "cheer", idx: cheerIdx, duration: 12)
        appendAction("Shy", prefix: "shy", idx: shyIdx, duration: 15)
        appendAction("Pose", prefix: "pose", idx: poseIdx, duration: 15)

        // v13:原子转换后 workDir 是全新目录,必须先建 conf/ 再写——
        //     否则 behaviors.xml 写入静默失败,引擎 Cheer 等行为构建失败(实测)
        let confDir = outDir.appendingPathComponent("conf")
        try? FileManager.default.createDirectory(at: confDir, withIntermediateDirectories: true)

        // per-set behaviors.xml:全局拷贝 + 追加三个非 Hidden 行为
        // → 引擎右键「觸發行為」子菜单列出(getBehaviorNames + 非 Hidden 过滤)
        if let bxml = try? String(contentsOfFile: Bundle.main.bundlePath +
                "/Contents/Resources/conf/behaviors.xml", encoding: .utf8) {
            var bx = bxml
            var added = ""
            if cheerIdx.count >= 2 { added += "\n        <Behavior Name=\"Cheer\" Frequency=\"15\"/>" }
            if shyIdx.count >= 2 { added += "\n        <Behavior Name=\"Shy\" Frequency=\"15\"/>" }
            if poseIdx.count >= 2 { added += "\n        <Behavior Name=\"Pose\" Frequency=\"15\"/>" }
            if !added.isEmpty, let r = bx.range(of: "</BehaviorList>") {
                bx.insert(contentsOf: added + "\n    ", at: r.lowerBound)
                try? bx.write(to: outDir.appendingPathComponent("conf/behaviors.xml"),
                              atomically: true, encoding: .utf8)
            }
        }

        try? xml.write(to: confDir.appendingPathComponent("actions.xml"), atomically: true, encoding: .utf8)
    }

    /// 替换某个 Action 块里的 <Animation> 内容（精确匹配 Name="xxx"）
    private static func patchAnimation(_ xml: String, action: String, poses: String) -> String {
        let pattern = "(<Action Name=\"\(action)\"[^>]*>\\s*)<Animation>[\\s\\S]*?</Animation>"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return xml }
        let range = NSRange(xml.startIndex..., in: xml)
        return regex.stringByReplacingMatches(in: xml, options: [], range: range,
                                              withTemplate: "$1<Animation>\n                \(poses)\n            </Animation>")
    }

    private static func write(_ image: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    private static let imgBase = Bundle.main.bundlePath + "/Contents/Resources/img"

    /// 本机已安装(带 mapping.json 的目录=petdex 装的,内置角色没有)
    /// v5 起不再要求 pd_ 前缀——旧版装的目录名就是显示名(如 蕾姆/爱蜜莉雅)
    static func installedIDs() -> Set<String> {
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: imgBase) else { return [] }
        return Set(items.filter { item in
            let dir = URL(fileURLWithPath: imgBase).appendingPathComponent(item)
            return FileManager.default.fileExists(atPath: dir.appendingPathComponent("mapping.json").path)
        })
    }

    /// 映射版本落后于当前 mappingVersion 的宠物
    static func staleInstalledIDs() -> [String] {
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: imgBase) else { return [] }
        var stale: [String] = []
        for item in items {
            let markerURL = URL(fileURLWithPath: imgBase).appendingPathComponent(item).appendingPathComponent("mapping.json")
            guard let data = try? Data(contentsOf: markerURL),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let v = obj["v"] as? Int else {
                continue  // 没有 mapping.json = 内置角色,跳过
            }
            if v < mappingVersion { stale.append(item) }
        }
        return stale
    }

    /// 把旧映射的宠物用新映射重转换：优先本机源（~/.petdex、~/.codex），图库装的走 source.txt 重新下载
    /// 返回重转的宠物 id
    @discardableResult
    static func refreshStale() -> [String] {
        let stale = staleInstalledIDs()
        var done: [String] = []
        var fails: [String] = []
        let fm = FileManager.default
        // 调试:refreshStale 结果落文件(stdout 进 launchd 看不到)
        let dbg = "/tmp/jpet-refresh.log"
        defer {
            let line = "[\(Date())] stale=\(stale) done=\(done) fail=\(fails)\n"
            if let h = FileHandle(forWritingAtPath: dbg) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!) }
            else { try? line.write(toFile: dbg, atomically: true, encoding: .utf8) }
        }
        guard !stale.isEmpty else { return [] }

        for id in stale {
            // v5 起目录名就是 id 本身(不再加 pd_ 前缀);旧 pd_ 目录由 I18N/图库层兼容
            let outDir = URL(fileURLWithPath: imgBase).appendingPathComponent(id)
            let markerURL = outDir.appendingPathComponent("mapping.json")
            var remote: URL?
            if let data = try? Data(contentsOf: markerURL),
               let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let s = obj["source"] as? String {
                remote = URL(string: s)
            }

            // 1) 本机源
            for dir in searchDirs {
                let petDir = dir.appendingPathComponent(id)
                if fm.fileExists(atPath: petDir.path) {
                    var sheetName = "spritesheet.webp"
                    if let data = try? Data(contentsOf: petDir.appendingPathComponent("pet.json")),
                       let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                       let s = obj["spritesheetPath"] as? String, !s.isEmpty {
                        sheetName = s
                    }
                    if convertSheet(id: id, displayName: id, sheetURL: petDir.appendingPathComponent(sheetName)) {
                        done.append(id)
                        break
                    } else {
                        fails.append("\(id):local:\(lastConvertError ?? "?")")
                    }
                }
            }
            if done.contains(id) { continue }

            // 2) 远端源（图库装的）
            if let remote {
                if let data = try? Data(contentsOf: remote) {
                    let tmp = fm.temporaryDirectory.appendingPathComponent("stale-\(id).webp")
                    try? data.write(to: tmp)
                    if convertSheet(id: id, displayName: id, sheetURL: tmp, remoteURL: remote) {
                        done.append(id)
                    } else {
                        fails.append("\(id):remote-convert:\(lastConvertError ?? "?")")
                    }
                    try? fm.removeItem(at: tmp)
                } else {
                    fails.append("\(id):remote-download:\(remote.absoluteString)")
                }
            }
        }
        return done
    }
}
