// ModelDownloadManager.swift
// 完整模型下载引擎 — 代理支持 + 多镜像 fallback + 重试机制

import SwiftUI
import Combine

class ModelDownloadManager: ObservableObject {
    static let shared = ModelDownloadManager()
    private var activePythonProcess: Process?
    private let pythonLock = NSLock()

    struct DownloadTask: Identifiable {
        let id = UUID()
        let modelName: String
        var urls: [URL]        // 多镜像 URL 列表
        let quantLabel: String
        let destFileName: String
        var currentUrlIndex = 0
        var retryCount = 0
        var status: Status = .pending
        var downloadedBytes: Int64 = 0
        var totalBytes: Int64 = 0
        var sessionTask: URLSessionDownloadTask?
        var speedBytesPerSec: Double = 0
        var lastBytes: Int64 = 0
        var lastTime: Date = Date()
        var error: String = ""

        enum Status: Equatable {
            case pending
            case downloading
            case completed(localPath: String)
            case failed(String)
            case cancelled

            var label: String {
                switch self {
                case .pending: return I18NManager.shared["status.queued"]
                case .downloading: return I18NManager.shared["status.downloading"]
                case .completed: return I18NManager.shared["status.downloaded"]
                case .failed: return I18NManager.shared["status.download_failed"]
                case .cancelled: return I18NManager.shared["status.download_cancelled"]
                }
            }
        }
    }

    @Published var downloads: [UUID: DownloadTask] = [:]
    @Published var overallProgress: Double = 0
    
    /// 存储的代理设置
    @AppStorage("downloadProxy") var storedProxy: String = ""
    @AppStorage("useHuggingFace") var useMirror: Bool = true

    /// 跟踪当前 URLSession 使用的代理；运行时变更时自动重建
    private var currentProxy: String = ""

    private func rebuildURLSession() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        config.waitsForConnectivity = true
        applyProxy(config)
        urlSession = URLSession(configuration: config, delegate: DownloadDelegate(manager: self), delegateQueue: .main)
        currentProxy = storedProxy
    }

    /// 模型存储目录 (app bundle 内)
    static var modelsDir: String {
        Bundle.main.bundlePath + "/Contents/Resources/models"
    }
    
    /// MLX 模型目录
    static var mlxModelsDir: String {
        Bundle.main.bundlePath + "/Contents/Resources/mlx-models"
    }

    private var urlSession: URLSession!
    private let maxRetries = 2           // 每个镜像最多重试 2 次
    private let maxMirrorFail = 2       // 连续失败 2 次后切换镜像
    
    /// 镜像源列表（按优先级）
    static let mirrors: [(name: String, base: String)] = [
        ("hf-mirror", "https://hf-mirror.com"),
        ("huggingface", "https://huggingface.co"),
        ("modelscope", "https://modelscope.cn"),
    ]
    
    /// 当前活跃代理
    var proxyURL: URL? {
        // 优先使用用户配置的代理
        if !storedProxy.isEmpty, let url = URL(string: storedProxy) {
            return url
        }
        // 检测系统代理（Surge/Clash 增强模式）
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        let httpEnable = (settings[kCFNetworkProxiesHTTPEnable as String] as? Int) == 1
        let httpsEnable = (settings[kCFNetworkProxiesHTTPSEnable as String] as? Int) == 1
        if httpEnable || httpsEnable,
           let host = settings[kCFNetworkProxiesHTTPProxy as String] as? String,
           let port = settings[kCFNetworkProxiesHTTPPort as String] as? Int {
            var comps = URLComponents()
            comps.scheme = "http"
            comps.host = host
            comps.port = port
            return comps.url
        }
        return nil
    }

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 3600        // 大文件 1 小时超时
        config.waitsForConnectivity = true
        config.httpMaximumConnectionsPerHost = 4
        
        // 应用代理到 URLSession
        applyProxy(config)
        
        urlSession = URLSession(configuration: config, delegate: DownloadDelegate(manager: self), delegateQueue: .main)
        currentProxy = storedProxy
        ensureModelsDir()
        
        print("[DownloadManager] 代理: \(storedProxy.isEmpty ? "系统代理" : storedProxy)")
    }
    
    private func applyProxy(_ config: URLSessionConfiguration) {
        // 1. 优先使用用户配置的代理
        if !storedProxy.isEmpty {
            if let proxyDict = Self.parseProxyURL(storedProxy) {
                config.connectionProxyDictionary = proxyDict
                print("[DownloadManager] 使用自定义代理: \(storedProxy)")
                return
            }
        }
        // 2. 尝试系统代理（Surge 增强模式通常设置系统 HTTP 代理）
        if let systemProxy = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
            let httpEnable = (systemProxy[kCFNetworkProxiesHTTPEnable as String] as? Int) == 1
            let httpsEnable = (systemProxy[kCFNetworkProxiesHTTPSEnable as String] as? Int) == 1
            if httpEnable || httpsEnable {
                config.connectionProxyDictionary = systemProxy as [AnyHashable: Any]
                let host = systemProxy[kCFNetworkProxiesHTTPProxy as String] as? String ?? "?"
                let port = systemProxy[kCFNetworkProxiesHTTPPort as String] as? Int ?? 0
                print("[DownloadManager] 使用系统代理: \(host):\(port)")
                return
            }
        }
        // 3. 回退：直接访问（无代理）
        print("[DownloadManager] ⚠️ 无代理，直接访问")
    }
    
    static func parseProxyURL(_ urlStr: String) -> [AnyHashable: Any]? {
        guard let url = URL(string: urlStr),
              let host = url.host,
              let port = url.port else { return nil }
        let scheme = url.scheme?.lowercased() ?? "http"
        if scheme == "http" || scheme == "https" {
            return [
                kCFNetworkProxiesHTTPEnable as String: true,
                kCFNetworkProxiesHTTPProxy as String: host,
                kCFNetworkProxiesHTTPPort as String: port,
                kCFNetworkProxiesHTTPSEnable as String: true,
                kCFNetworkProxiesHTTPSProxy as String: host,
                kCFNetworkProxiesHTTPSPort as String: port,
            ]
        }
        if scheme == "socks5" || scheme == "socks" {
            return [
                kCFNetworkProxiesSOCKSEnable as String: true,
                kCFNetworkProxiesSOCKSProxy as String: host,
                kCFNetworkProxiesSOCKSPort as String: port,
            ]
        }
        return nil
    }

    func ensureModelsDir() {
        try? FileManager.default.createDirectory(atPath: Self.modelsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: Self.mlxModelsDir, withIntermediateDirectories: true)
    }

    // MARK: - URL Construction with Multiple Mirrors
    
    /// 构造单个镜像的 URL
    static func hfURL(repo: String, file: String, mirrorIndex: Int = 0) -> URL? {
        let mirror = mirrors[mirrorIndex % mirrors.count]
        let path = "\(mirror.base)/\(repo)/resolve/main/\(file)"
        return URL(string: path)
    }
    
    /// 构造所有镜像的 URL 列表
    static func hfURLs(repo: String, file: String) -> [URL] {
        var urls: [URL] = []
        for mirror in mirrors {
            let path = "\(mirror.base)/\(repo)/resolve/main/\(file)"
            if let url = URL(string: path) { urls.append(url) }
        }
        return urls
    }

    // MARK: - Download

    /// 启动下载（支持多镜像 fallback）
    func startDownload(modelName: String, url: URL, quantLabel: String, destFileName: String = "") -> UUID {
        startDownloadMultiMirror(modelName: modelName, urls: [url], quantLabel: quantLabel, destFileName: destFileName)
    }
    
    /// 启动多镜像下载
    func startDownloadMultiMirror(modelName: String, urls: [URL], quantLabel: String, destFileName: String = "") -> UUID {
        let dest = destFileName.isEmpty ? (modelName.replacingOccurrences(of: " ", with: "-") + "-" + quantLabel + ".gguf") : destFileName
        
        // 代理变更时重建 URLSession
        if storedProxy != currentProxy { rebuildURLSession() }
        
        // 去重：清除同名同量化的旧任务
        for (id, task) in downloads where task.modelName == modelName && task.quantLabel == quantLabel {
            switch task.status {
            case .completed, .failed, .cancelled:
                downloads.removeValue(forKey: id)
            default:
                return id
            }
        }
        
        var task = DownloadTask(modelName: modelName, urls: urls, quantLabel: quantLabel, destFileName: dest)
        task.status = .downloading
        
        // 尝试第一个可用的 URL
        tryStartDownload(&task)
        
        if task.sessionTask == nil && task.status != .downloading {
            // 第一个 URL 就失败了，尝试下一个
            tryNextMirror(&task)
        }
        
        downloads[task.id] = task
        recalcProgress()
        return task.id
    }
    
    /// 尝试使用当前 URL 开始下载
    private func tryStartDownload(_ task: inout DownloadTask) {
        guard task.currentUrlIndex < task.urls.count else {
            task.status = .failed(I18NManager.shared["download.all_mirrors_down"])
            print("[Download] ❌ \(task.modelName) 所有镜像失败")
            return
        }
        
        let url = task.urls[task.currentUrlIndex]
        print("[Download] 🚀 \(task.modelName) 尝试镜像 \(Self.mirrors[task.currentUrlIndex % Self.mirrors.count].name): \(url.absoluteString)")
        
        let dt = urlSession.downloadTask(with: url)
        dt.resume()
        task.sessionTask = dt
    }
    
    /// 尝试下一个镜像
    private func tryNextMirror(_ task: inout DownloadTask) {
        task.currentUrlIndex += 1
        task.retryCount = 0  // reset retry count for new mirror
        task.sessionTask?.cancel()
        task.sessionTask = nil
        
        if task.currentUrlIndex < task.urls.count {
            print("[Download] 🔄 \(task.modelName) 切换到镜像 \(Self.mirrors[task.currentUrlIndex % Self.mirrors.count].name)")
            tryStartDownload(&task)
        } else {
            task.status = .failed(task.error.isEmpty ? I18NManager.shared["download.all_mirrors_failed"] : task.error)
        }
    }

    /// 取消下载
    func cancelDownload(id: UUID) {
        guard var task = downloads[id] else { return }
        task.sessionTask?.cancel()
        task.status = .cancelled
        downloads[id] = task
    }

    /// 重试下载（从第一个镜像重新开始）
    func retryDownload(id: UUID) {
        guard let task = downloads[id] else { return }
        downloads.removeValue(forKey: id)
        _ = startDownloadMultiMirror(modelName: task.modelName, urls: task.urls, quantLabel: task.quantLabel, destFileName: task.destFileName)
    }

    /// 删除已下载文件
    func deleteDownloadedFile(id: UUID) {
        guard let task = downloads[id], case .completed(let path) = task.status else { return }
        try? FileManager.default.removeItem(atPath: path)
        downloads.removeValue(forKey: id)
        recalcProgress()
    }

    /// 清理已完成/失败的下载
    func clearHistory() {
        downloads = downloads.filter {
            if case .downloading = $0.value.status { return true }
            if case .pending = $0.value.status { return true }
            return false
        }
        recalcProgress()
    }

    // MARK: - Query

    var activeCount: Int {
        downloads.values.filter {
            if case .downloading = $0.status { return true }
            if case .pending = $0.status { return true }
            return false
        }.count
    }

    var completedModels: [DownloadTask] {
        downloads.values.filter { if case .completed = $0.status { return true }; return false }
    }

    var totalDownloadedBytes: Int64 {
        downloads.values.reduce(0) { $0 + $1.downloadedBytes }
    }

    func progress(for id: UUID) -> Double {
        guard let task = downloads[id], task.totalBytes > 0 else { return 0 }
        return Double(task.downloadedBytes) / Double(task.totalBytes)
    }

    private func recalcProgress() {
        let active = downloads.values.filter { $0.totalBytes > 0 }
        guard !active.isEmpty else { overallProgress = 0; return }
        let done = active.reduce(0.0) { $0 + Double($1.downloadedBytes) }
        let total = active.reduce(0.0) { $0 + Double($1.totalBytes) }
        overallProgress = total > 0 ? done / total : 0
    }
    
    // MARK: - MLX Model Download (Swift-native, file-by-file, proxy-aware)
    
    @Published var mlxProgress: [String: Double] = [:]
    @Published var mlxStatusText: [String: String] = [:]
    @Published var mlxTasks: [String: DownloadTask] = [:]
    
    /// 主流 MLX 模型 HF 仓库 ↔ 文件名对应
    static let mlxModelRepos: [(name: String, repo: String)] = [
        ("MLX Gemma 4 E2B",  "mlx-community/gemma-4-e2b-4bit"),
        ("MLX Gemma 4 E4B",  "mlx-community/gemma-4-e4b-4bit"),
        ("MLX Gemma 4 26B MoE", "mlx-community/gemma-4-26b-moe-4bit"),
        ("MLX Gemma 4 31B",  "mlx-community/gemma-4-31b-4bit"),
        ("MLX Qwen 3.5 4B",   "mlx-community/Qwen3.5-4B-4bit"),
        ("MLX Qwen 3.5 9B",   "mlx-community/Qwen3.5-9B-4bit"),
        ("MLX Llama 3.1 8B",  "mlx-community/Meta-Llama-3.1-8B-Instruct-4bit"),
        ("MLX Mixtral 8x7B",  "mlx-community/Mixtral-8x7B-Instruct-v0.1-4bit"),
        ("MLX Qwen 3.6 27B",  "mlx-community/Qwen3.6-27B-4bit"),
        ("MLX DeepSeek V4 Flash", "mlx-community/DeepSeek-V4-Flash-4bit"),
        ("MLX Kimi K2.6",     "mlx-community/Kimi-K2.6-4bit"),
    ]
    
    /// MLX 模型文件列表（硬编码，skip 404）
    static func mlxFileList(repo: String) -> [String] {
        let base = [
            "config.json", "tokenizer.json", "tokenizer_config.json", "special_tokens_map.json",
            "chat_template.json", "chat_template.jinja",
            "generation_config.json", "preprocessor_config.json",
        ]
        let repoLower = repo.lowercased()
        // MLX 权重文件：model.safetensors 为标准命名（非 weights.safetensors）
        // model.safetensors.index.json 用于分片模型的元数据映射，404 自动跳过
        var safetensors = [
            "model.safetensors.index.json",
            "model.safetensors",
        ]
        // 大模型可能使用分片（404 自动跳过，不影响小模型）
        if repoLower.contains("27b") || repoLower.contains("31b") || repoLower.contains("mixtral") || repoLower.contains("35b") {
            safetensors += [
                "model-00001-of-00002.safetensors", "model-00002-of-00002.safetensors",
                "model-00001-of-00003.safetensors", "model-00002-of-00003.safetensors", "model-00003-of-00003.safetensors",
            ]
        }
        return base + safetensors
    }
    
    /// 下载 MLX 模型（优先 snapshot_download，fallback 到硬编码逐文件下载）
    func downloadMLXRepo(repo: String, completion: @escaping (Bool, String) -> Void) {
        // 先尝试 snapshot_download（Python huggingface_hub）
        DispatchQueue.main.async {
            self.objectWillChange.send()
            self.mlxProgress[repo] = 0.0
            self.mlxStatusText[repo] = I18NManager.shared["status.downloading"]
        }
        downloadMLXViaPython(repo: repo) { [weak self] ok, path in
            if ok {
                completion(true, path)
            } else {
                // snapshot_download 失败，fallback 到硬编码逐文件下载
                print("[MLX] snapshot_download 失败，使用 Swift 硬编码 fallback")
                self?.downloadMLXRepoFallback(repo: repo, completion: completion)
            }
        }
    }
    
    /// snapshot_download 方式（需要代理，最完整）
    private func downloadMLXViaPython(repo: String, completion: @escaping (Bool, String) -> Void) {
        DispatchQueue.global().async { [weak self] in
            guard let self = self else { return }
            let python = Bundle.main.bundlePath + "/Contents/Resources/python3/bin/python3.12"
            let destDir = Self.mlxModelsDir
            
            // 安全转义 Python 字符串中的单引号和反斜杠（防止注入）
            let safeRepo = repo.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            let safeDest = destDir.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            
            let proxyPart: String
            if !self.storedProxy.isEmpty {
                let safeProxy = self.storedProxy.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
                proxyPart = "os.environ['HTTPS_PROXY'] = '\(safeProxy)'\nos.environ['HTTP_PROXY'] = '\(safeProxy)'\n"
            } else {
                proxyPart = ""
            }
            
            let script = """
import sys, os
\(proxyPart)
os.environ['HF_HUB_ENABLE_HF_TRANSFER'] = '1'
os.environ['PYTHONUNBUFFERED'] = '1'
from huggingface_hub import snapshot_download
try:
    path = snapshot_download(repo_id='\(safeRepo)', cache_dir='\(safeDest)', resume_download=True, max_workers=4)
    sys.stdout.write("SUCCESS:" + path)
    sys.stdout.flush()
except Exception as e:
    sys.stderr.write("ERROR:" + str(e))
    sys.stderr.flush()
"""
            
            let proc = Process()
            self.activePythonProcess = proc
            proc.executableURL = URL(fileURLWithPath: python)
            proc.arguments = ["-c", script]
            
            var env = ProcessInfo.processInfo.environment
            env["PYTHONUNBUFFERED"] = "1"
            env["HF_HUB_ENABLE_HF_TRANSFER"] = "1"
            if !self.storedProxy.isEmpty {
                env["HTTPS_PROXY"] = self.storedProxy
                env["HTTP_PROXY"] = self.storedProxy
            }
            proc.environment = env
            
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            
            // 从 stderr 读取 tqdm 进度
            errPipe.fileHandleForReading.readabilityHandler = { fh in
                let data = fh.availableData
                if !data.isEmpty, let s = String(data: data, encoding: .utf8) {
                    for line in s.components(separatedBy: "\r") {
                        if let pct = self.parseTqdmPercent(line) {
                            DispatchQueue.main.async {
                                self.objectWillChange.send()
                                self.mlxProgress[repo] = Double(pct) / 100.0
                                self.mlxStatusText[repo] = I18NManager.shared["download.pct"].replacingOccurrences(of: "{pct}", with: "\(pct)")
                            }
                        }
                    }
                }
            }
            
            do {
                try proc.run()
                self.activePythonProcess = nil
                proc.waitUntilExit()
                
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: outData, encoding: .utf8) ?? ""
                
                if output.contains("SUCCESS:") {
                    let path = output.components(separatedBy: "SUCCESS:").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    DispatchQueue.main.async {
                        self.objectWillChange.send()
                        self.mlxProgress[repo] = 1.0
                        self.mlxStatusText[repo] = I18NManager.shared["status.downloaded"]
                        completion(true, path)
                    }
                } else {
                    DispatchQueue.main.async { completion(false, output.isEmpty ? I18NManager.shared["download.snapshot_failed"] : output) }
                }
            } catch {
                self.activePythonProcess = nil
                DispatchQueue.main.async { completion(false, I18NManager.shared["download.python_failed"].replacingOccurrences(of: "{error}", with: error.localizedDescription)) }
            }
        }
    }
    
    /// 终止所有正在进行的下载（App 退出时调用）
    func cancelAllDownloads() {
        // 1. 终止 URLSession 下载
        for (id, var task) in downloads where task.sessionTask != nil {
            task.sessionTask?.cancel()
            task.status = .cancelled
            downloads[id] = task
        }
        
        // 2. 终止 Python MLX 下载进程
        pythonLock.lock()
        if let proc = activePythonProcess, proc.isRunning {
            proc.terminate()
            activePythonProcess = nil
        }
        pythonLock.unlock()
    }
    
    /// 解析 tqdm 进度条百分比: "Fetching 11 files: 45%|█..." → 45
    private func parseTqdmPercent(_ line: String) -> Int? {
        guard let pctR = line.range(of: "%") else { return nil }
        let before = String(line[..<pctR.lowerBound]).components(separatedBy: .whitespaces)
        for chunk in before.reversed() {
            if let pct = Int(chunk) { return pct }
        }
        return nil
    }
    
    /// 从 HuggingFace API 获取 repo 真实文件列表（支持多镜像 fallback）
    private func fetchMLXFileListFromAPI(repo: String, mirrorIndex: Int = 0, completion: @escaping ([String]?) -> Void) {
        guard mirrorIndex < Self.mirrors.count else { completion(nil); return }
        let mirror = Self.mirrors[mirrorIndex]
        let apiURL = "\(mirror.base)/api/models/\(repo)/tree/main"
        var req = URLRequest(url: URL(string: apiURL)!)
        req.timeoutInterval = 15
        urlSession.dataTask(with: req) { [weak self] data, resp, error in
            guard let data = data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                DispatchQueue.main.async {
                    self?.fetchMLXFileListFromAPI(repo: repo, mirrorIndex: mirrorIndex + 1, completion: completion)
                }
                return
            }
            let fileNames = json.compactMap { $0["path"] as? String }
                .filter { !$0.lowercased().hasSuffix(".md") && $0 != ".gitattributes" }
            DispatchQueue.main.async { completion(fileNames) }
        }.resume()
    }

    /// MLX 下载 fallback：先尝试 HF API 获取真实文件列表，失败则用硬编码兜底
    private func downloadMLXRepoFallback(repo: String, completion: @escaping (Bool, String) -> Void) {
        // MLX fallback 也走 urlSession，代理变更时重建
        if storedProxy != currentProxy { rebuildURLSession() }
        let safeRepo = repo.replacingOccurrences(of: "/", with: "--")
        let destDir = (Self.mlxModelsDir as NSString).appendingPathComponent(safeRepo)
        
        do { try FileManager.default.createDirectory(atPath: destDir, withIntermediateDirectories: true) }
        catch { completion(false, I18NManager.shared["download.create_dir_failed"]); return }

        DispatchQueue.main.async {
            self.objectWillChange.send()
            self.mlxProgress[repo] = 0.0
            self.mlxStatusText[repo] = I18NManager.shared["download.fetching_list"]
        }

        // 1. 优先从 HF API 获取真实文件列表
        fetchMLXFileListFromAPI(repo: repo) { [weak self] apiFiles in
            guard let self = self else { return }
            let files = apiFiles ?? Self.mlxFileList(repo: repo)
            let source = (apiFiles != nil) ? "API" : "hardcoded"
            print("[MLX Fallback] \(repo): \(files.count) 个文件 (来源:\(source))")

            DispatchQueue.main.async {
                self.objectWillChange.send()
                self.mlxStatusText[repo] = I18NManager.shared["download.n_files"].replacingOccurrences(of: "{count}", with: String(files.count))
                self.downloadMLXFilesIterative(repo: repo, files: files, index: 0, mirrorIndex: 0, destDir: destDir, completion: completion)
            }
        }
    }
    
    /// 迭代式下载（非递归，避免栈溢出）
    private func downloadMLXFilesIterative(repo: String, files: [String], index: Int, mirrorIndex: Int = 0, destDir: String, completion: @escaping (Bool, String) -> Void) {
        if index >= files.count {
            DispatchQueue.main.async {
                self.objectWillChange.send()
                self.mlxProgress[repo] = 1.0
                self.mlxStatusText[repo] = I18NManager.shared["status.downloaded"]
            }
            print("[MLX Swift] ✅ \(repo) → \(destDir)")
            completion(true, destDir)
            return
        }
        
        let file = files[index]
        let encoded = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
        let mirrorBase = Self.mirrors[mirrorIndex].base
        let url = URL(string: "\(mirrorBase)/\(repo)/resolve/main/\(encoded)")!
        let destPath = (destDir as NSString).appendingPathComponent(file)
        
        // 确保子目录存在
        let parent = URL(fileURLWithPath: destPath).deletingLastPathComponent().path
        try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        
        DispatchQueue.main.async {
            self.objectWillChange.send()
            self.mlxStatusText[repo] = "\(file) (\(index + 1)/\(files.count))"
        }
        
        let downloadTask = urlSession.downloadTask(with: url) { [weak self] tempURL, response, error in
            guard let self = self else { return }
            let httpCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            
            // 404/410 文件不存在 → 尝试下一个镜像（不跳过，其他镜像可能有）
            if httpCode == 404 || httpCode == 410 {
                let nextMirror = mirrorIndex + 1
                if nextMirror < Self.mirrors.count {
                    print("[MLX Swift] 🔄 404 切换镜像 \(Self.mirrors[nextMirror].name) → \(file)")
                    self.downloadMLXFilesIterative(repo: repo, files: files, index: index, mirrorIndex: nextMirror, destDir: destDir, completion: completion)
                } else {
                    print("[MLX Swift] ⏭ 跳过不存在(所有镜像404): \(file)")
                    self.advanceMLXIndex(repo: repo, files: files, index: index, destDir: destDir, completion: completion)
                }
                return
            }
            
            guard httpCode == 200, let tempURL = tempURL, error == nil else {
                // 非 404 错误 → 尝试下一个镜像再跳过
                let nextMirror = mirrorIndex + 1
                if nextMirror < Self.mirrors.count {
                    print("[MLX Swift] 🔄 切换到镜像 \(Self.mirrors[nextMirror].name)")
                    self.downloadMLXFilesIterative(repo: repo, files: files, index: index, mirrorIndex: nextMirror, destDir: destDir, completion: completion)
                } else {
                    print("[MLX Swift] ⚠️ \(file) 所有镜像失败(HTTP \(httpCode))，跳过")
                    self.advanceMLXIndex(repo: repo, files: files, index: index, mirrorIndex: mirrorIndex, destDir: destDir, completion: completion)
                }
                return
            }
            
            do {
                try FileManager.default.removeItem(atPath: destPath)
                try FileManager.default.moveItem(at: tempURL, to: URL(fileURLWithPath: destPath))
                
                let progress = Double(index + 1) / Double(files.count)
                DispatchQueue.main.async { self.objectWillChange.send(); self.mlxProgress[repo] = progress }
                
                self.advanceMLXIndex(repo: repo, files: files, index: index, destDir: destDir, completion: completion)
            } catch {
                print("[MLX Swift] ⚠️ \(file) 保存失败，跳过: \(error.localizedDescription)")
                self.advanceMLXIndex(repo: repo, files: files, index: index, destDir: destDir, completion: completion)
            }
        }
        downloadTask.resume()
    }
    
    /// 辅助方法：推进 MLX 下载索引（统一进度更新逻辑）
    private func advanceMLXIndex(repo: String, files: [String], index: Int, mirrorIndex: Int = 0, destDir: String, completion: @escaping (Bool, String) -> Void) {
        let nextIndex = index + 1
        let progress = Double(nextIndex) / Double(files.count)
        DispatchQueue.main.async { self.objectWillChange.send(); self.mlxProgress[repo] = progress }
        downloadMLXFilesIterative(repo: repo, files: files, index: nextIndex, mirrorIndex: mirrorIndex, destDir: destDir, completion: completion)
    }

    // MARK: - Delegate
    class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
        weak var manager: ModelDownloadManager?

        init(manager: ModelDownloadManager) { self.manager = manager }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            guard let m = manager else { return }
            for (id, var task) in m.downloads where task.sessionTask == downloadTask {
                task.downloadedBytes = totalBytesWritten
                task.totalBytes = totalBytesExpectedToWrite
                let now = Date()
                let elapsed = now.timeIntervalSince(task.lastTime)
                if elapsed >= 0.5 && task.lastBytes > 0 {
                    task.speedBytesPerSec = Double(totalBytesWritten - task.lastBytes) / elapsed
                }
                task.lastBytes = totalBytesWritten
                task.lastTime = now
                DispatchQueue.main.async {
                    m.downloads[id] = task
                    m.recalcProgress()
                }
                break
            }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard let m = manager else { return }
            let httpResp = downloadTask.response as? HTTPURLResponse
            let statusCode = httpResp?.statusCode ?? 0
            
            for (id, var task) in m.downloads where task.sessionTask == downloadTask {
                // 如果用户已取消，跳过处理
                if case .cancelled = task.status { break }
                guard statusCode == 200 else {
                    task.retryCount += 1
                    task.error = "HTTP \(statusCode)"
                    print("[Download] ❌ \(task.modelName) HTTP \(statusCode)，重试 \(task.retryCount)/\(m.maxRetries)")
                    
                    if task.retryCount < m.maxRetries && task.currentUrlIndex < task.urls.count {
                        DispatchQueue.main.async {
                            m.tryNextMirror(&task)
                            m.downloads[id] = task
                        }
                    } else {
                        task.status = .failed("HTTP \(statusCode)")
                        DispatchQueue.main.async { m.downloads[id] = task }
                    }
                    break
                }
                
                let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
                guard fileSize > 0 else {
                    task.status = .failed(I18NManager.shared["download.file_empty"])
                    DispatchQueue.main.async { m.downloads[id] = task }
                    break
                }
                
                let dest = URL(fileURLWithPath: ModelDownloadManager.modelsDir).appendingPathComponent(task.destFileName)
                try? FileManager.default.removeItem(at: dest)
                do {
                    try FileManager.default.moveItem(at: location, to: dest)
                    task.status = .completed(localPath: dest.path)
                    task.downloadedBytes = task.totalBytes
                    DispatchQueue.main.async {
                        m.downloads[id] = task
                        m.recalcProgress()
                    }
                    let szLabel = fileSize < 1024 ? "\(fileSize) B" : fileSize < 1048576 ? String(format: "%.1f KB", Double(fileSize)/1024) : fileSize < 1073741824 ? String(format: "%.1f MB", Double(fileSize)/1048576) : String(format: "%.2f GB", Double(fileSize)/1073741824)
                    print("[Download] ✅ \(task.modelName) → \(task.destFileName) (\(szLabel))")
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: Notification.Name("modelDownloadComplete"), object: nil,
                                                        userInfo: ["file": task.destFileName, "path": dest.path])
                    }
                } catch {
                    task.status = .failed(I18NManager.shared["download.file_move_failed"].replacingOccurrences(of: "{error}", with: error.localizedDescription))
                    m.downloads[id] = task
                }
                break
            }
        }

        func urlSession(_ session: URLSession, task urlTask: URLSessionTask,
                        didCompleteWithError error: Error?) {
            guard let m = manager else { return }
            if let error = error {
                for (id, var dTask) in m.downloads where dTask.sessionTask == urlTask {
                    if case .completed = dTask.status { break }
                    if case .cancelled = dTask.status { break }
                    let nsErr = error as NSError
                    if nsErr.code == NSURLErrorCancelled {
                        dTask.status = .cancelled
                    } else {
                        dTask.retryCount += 1
                        dTask.error = error.localizedDescription
                        print("[Download] ❌ \(dTask.modelName) \(error.localizedDescription)，重试 \(dTask.retryCount)/\(m.maxRetries)")
                        
                        if dTask.retryCount < m.maxRetries {
                            DispatchQueue.main.async {
                                m.tryNextMirror(&dTask)
                                m.downloads[id] = dTask
                            }
                        } else {
                            dTask.status = .failed(error.localizedDescription)
                            m.downloads[id] = dTask
                        }
                    }
                    break
                }
                return
            }
            
            let httpResp = urlTask.response as? HTTPURLResponse
            let statusCode = httpResp?.statusCode ?? 0
            if statusCode != 0 && statusCode != 200 {
                for (id, var dTask) in m.downloads where dTask.sessionTask == urlTask {
                    if case .completed = dTask.status { break }
                    dTask.error = "HTTP \(statusCode)"
                    DispatchQueue.main.async {
                        m.tryNextMirror(&dTask)
                        m.downloads[id] = dTask
                    }
                    break
                }
            }
        }
    }
}