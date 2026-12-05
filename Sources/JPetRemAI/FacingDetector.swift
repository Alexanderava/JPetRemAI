import AppKit
import Vision

// MARK: - 跑姿朝向检测(petdex 导入时自动决定 runFlip)
// ShimejiEE 引擎约定「跑姿源图朝左」;petdex 素材作者各异,朝右的必须镜像。
// 用 Vision 检测跑姿首帧里的人脸位置:脸中心偏左 = 朝左(不翻转),
// 偏右 = 朝右(需翻转);检测不到脸时回退「翻转」(petdex 素材统计上多朝右)。

enum FacingDetector {
    /// true = 素材朝左(符合引擎约定,无需翻转);false = 朝右(需翻转);nil = 检测不出
    static func isFacingLeft(imageURL: URL) -> Bool? {
        guard let img = NSImage(contentsOf: imageURL),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }

        let faceReq = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([faceReq])

        if let face = faceReq.results?.first {
            // boundingBox 原点左下,midX 0..1
            return face.boundingBox.midX < 0.5
        }

        // 脸检不到时退而用人体检测(半身/全身 chibi)
        let humanReq = VNDetectHumanRectanglesRequest()
        try? handler.perform([humanReq])
        if let human = humanReq.results?.first {
            // 人体框中心略偏一侧也说明朝向弱信号,但不可靠——仍回退默认
            _ = human
        }
        return nil
    }

    /// 导入用:应否翻转(朝右 or 检测失败 → true)
    static func shouldFlip(runFrameURL: URL) -> Bool {
        if let left = isFacingLeft(imageURL: runFrameURL) {
            return !left          // 朝右 → 翻转
        }
        return true               // 检测失败:petdex 素材多朝右,默认翻转
    }

    /// 内存图直接检测(导入时从图册裁出的 run 首帧)
    static func shouldFlip(nsImage: NSImage) -> Bool {
        guard let cg = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return true
        }
        let faceReq = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([faceReq])
        if let face = faceReq.results?.first {
            return face.boundingBox.midX >= 0.5   // 脸偏右 → 需翻转
        }
        return true                               // 检不出 → 默认翻转
    }
}
