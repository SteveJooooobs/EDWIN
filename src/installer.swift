import Foundation
import CryptoKit

struct InstallError:LocalizedError {
    let message:String
    init(_ message:String) { self.message = message }
    var errorDescription:String? { message }
}

struct DownloadProgress:Sendable {
    let received:Int64
    let total:Int64
    var fraction:Double? { total > 0 ? min(1,Double(received)/Double(total)) : nil }
    var label:String {
        let bytes = ByteCountFormatter.string(fromByteCount:received,countStyle:.file)
        guard let fraction else { return "已下载 " + bytes }
        let size = ByteCountFormatter.string(fromByteCount:total,countStyle:.file)
        return "\(Int(fraction*100))% · \(bytes) / \(size)"
    }
}

struct Package {
    let url:URL
    let digest:String
    var size:Int64 = 0

    typealias ProgressHandler = @Sendable (DownloadProgress) -> Void

    static func fetch(_ url:URL, to file:URL, size:Int64 = 0, progress:ProgressHandler? = nil) async throws {
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:45)
        request.setValue("EDWIN",forHTTPHeaderField:"User-Agent")
        var observation:NSKeyValueObservation?
        defer { observation?.invalidate() }
        try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
            let task = URLSession.shared.downloadTask(with:request) { download,response,error in
                if let error { continuation.resume(throwing:error); return }
                guard let download,let http = response as? HTTPURLResponse,http.statusCode == 200,http.url?.scheme == "https" else {
                    continuation.resume(throwing:InstallError("下载失败，请稍后重试。"))
                    return
                }
                continuation.resume(with:Result { try FileManager.default.moveItem(at:download,to:file) })
            }
            if let progress {
                observation = task.observe(\.countOfBytesReceived) { task,_ in
                    let total = task.countOfBytesExpectedToReceive
                    progress(DownloadProgress(received:task.countOfBytesReceived,total:total > 0 ? total : size))
                }
            }
            task.resume()
        }
    }

    static func metadata(_ url:String) async throws -> Data {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:file) }
        try await fetch(URL(string:url)!,to:file)
        return try Data(contentsOf:file)
    }

    func download(in folder:URL,progress:ProgressHandler? = nil) async throws -> URL {
        let file = folder.appendingPathComponent(url.lastPathComponent)
        try await Self.fetch(url,to:file,size:size,progress:progress)
        let data = try Data(contentsOf:file,options:.mappedIfSafe)
        let actual = digest.hasPrefix("sha512-") ? "sha512-" + Data(SHA512.hash(data:data)).base64EncodedString()
            : "sha256:" + SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        guard actual == digest else { throw InstallError("下载文件校验失败，已取消安装。") }
        return file
    }
}

struct Release:Decodable {
    struct Asset:Decodable {
        let name:String
        let browser_download_url:URL
        let digest:String?
        let size:Int64?
    }
    let tag_name:String
    let assets:[Asset]
    let body:String?
    static let repository = "SteveJooooobs/EDWIN"
    static let publicKey = "FjxyB1HHRZfXZZbOB7ObombKVjF4xXBrc6EUyJZKRSE="
    #if arch(arm64)
    static let arch = "arm64", chip = "arm64", triple = "aarch64"
    #else
    static let arch = "x86_64", chip = "x64", triple = "x86_64"
    #endif

    static func latest(_ repo:String = repository) async throws -> Release {
        let data = try await Package.metadata("https://api.github.com/repos/\(repo)/releases/latest")
        return try JSONDecoder().decode(Release.self,from:data)
    }

    func package(_ name:String) throws -> Package {
        guard let asset = assets.first(where:{ $0.name == name }),let digest = asset.digest,
              asset.browser_download_url.scheme == "https", asset.browser_download_url.host == "github.com",
              asset.browser_download_url.lastPathComponent == name, digest.hasPrefix("sha256:") else {
            throw InstallError("未找到适合这台 Mac 的可校验安装包。")
        }
        return Package(url:asset.browser_download_url,digest:digest,size:asset.size ?? 0)
    }

    func version(after current:String) throws -> String? {
        guard tag_name.range(of:#"^v[0-9]+\.[0-9]+\.[0-9]+$"#,options:.regularExpression) != nil else {
            throw InstallError("无法识别发布版本。")
        }
        let version = String(tag_name.dropFirst())
        return version.compare(current,options:.numeric) == .orderedDescending ? version : nil
    }

    func verify(_ file:URL) throws {
        let prefix = "EDWIN-Signature "
        let line = body?.components(separatedBy:.newlines).first { $0.hasPrefix(prefix) } ?? ""
        let digest = SHA256.hash(data:try Data(contentsOf:file,options:.mappedIfSafe))
        let key = try Curve25519.Signing.PublicKey(rawRepresentation:Data(base64Encoded:Self.publicKey)!)
        guard let signature = Data(base64Encoded:String(line.dropFirst(prefix.count))),
              key.isValidSignature(signature,for:Data(file.lastPathComponent.utf8) + Data(digest)) else {
            throw InstallError("发布签名无效，已取消更新。")
        }
    }

    func stage(after current:String, in folder:URL,progress:Package.ProgressHandler? = nil) async throws -> URL {
        guard let version = try version(after:current) else { throw InstallError("当前已是最新版本。") }
        let package = try package("EDWIN-\(version)-macOS-\(Self.arch).dmg")
        progress?(DownloadProgress(received:0,total:package.size))
        let dmg = try await package.download(in:folder,progress:progress)
        return try unpack(dmg,in:folder,version:version)
    }

    func unpack(_ dmg:URL,in folder:URL,version:String) throws -> URL {
        try verify(dmg)
        let app = try Installer.extract(dmg,app:"EDWIN.app",in:folder)
        try Installer.run("/usr/bin/codesign",["--verify","--strict",app.path])
        try Installer.run("/usr/bin/lipo",["-verify_arch",Self.arch,app.appendingPathComponent("Contents/MacOS/EDWIN").path])
        guard let info = Bundle(url:app)?.infoDictionary, info["CFBundleIdentifier"] as? String == "local.personal.Workbench",
              info["CFBundleShortVersionString"] as? String == version,
              let minimum = info["LSMinimumSystemVersion"] as? String else {
            throw InstallError("安装包与发布版本不匹配。")
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard minimum.compare("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",options:.numeric) != .orderedDescending else {
            throw InstallError("此版本需要 macOS \(minimum) 或以上。")
        }
        return app
    }
}

enum Installer {
    static let fm = FileManager.default

    static func run(_ tool:String,_ args:[String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath:tool)
        task.arguments = args
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw InstallError("安装失败，请检查安装包和目录权限。") }
    }

    static func extract(_ dmg:URL, app:String, in folder:URL) throws -> URL {
        let mount = folder.appendingPathComponent("volume")
        let target = folder.appendingPathComponent(app)
        try fm.createDirectory(at:mount,withIntermediateDirectories:false)
        try run("/usr/bin/hdiutil",["attach","-readonly","-nobrowse","-noautoopen","-mountpoint",mount.path,dmg.path])
        defer { try? run("/usr/bin/hdiutil",["detach",mount.path]) }
        try run("/usr/bin/ditto",[mount.appendingPathComponent(app).path,target.path])
        return target
    }

    static func swap(_ installed:URL, _ staged:URL) throws {
        guard renamex_np(installed.path,staged.path,UInt32(RENAME_SWAP)) == 0 else {
            throw InstallError("无法替换应用，请将 EDWIN 移到可写的应用程序目录。")
        }
    }

    static func install(_ agent:LocalAgent, home:URL = fm.homeDirectoryForCurrentUser) async throws {
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:folder) }
        let bin = home.appendingPathComponent("Library/Application Support/PersonalWorkbench/bin")
        let apps = home.appendingPathComponent("Applications")
        let source:URL, target:URL
        let chip = Release.chip
        switch agent {
        case .codex,.claude:
            let archive:URL, entry:String
            if agent == .codex {
                let release = try await Release.latest("openai/codex")
                entry = "codex-\(Release.triple)-apple-darwin"
                archive = try await release.package(entry + ".tar.gz").download(in:folder)
            } else {
                let data = try await Package.metadata("https://registry.npmjs.org/@anthropic-ai%2fclaude-code-darwin-\(chip)/latest")
                guard let json = try JSONSerialization.jsonObject(with:data) as? Object,
                      let dist = json["dist"] as? Object, let path = dist["tarball"] as? String,
                      path.hasPrefix("https://registry.npmjs.org/@anthropic-ai/claude-code-darwin-\(chip)/-/"),
                      let url = URL(string:path), let digest = dist["integrity"] as? String else { throw InstallError("无法读取 Claude Code 版本。") }
                entry = "package/claude"
                archive = try await Package(url:url,digest:digest).download(in:folder)
            }
            try run("/usr/bin/tar",["-xzf",archive.path,"-C",folder.path,entry])
            source = folder.appendingPathComponent(entry)
            target = bin.appendingPathComponent(agent.rawValue)
            try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:source.path)
        case .orca:
            let release = try await Release.latest("stablyai/orca")
            let dmg = try await release.package("orca-macos-\(chip).dmg").download(in:folder)
            source = try extract(dmg,app:"Orca.app",in:folder)
            target = apps.appendingPathComponent("Orca.app")
        case .dsh:
            let text = String(decoding:try await Package.metadata("https://download.deepseek.com/dsh-desk/feeds/mac-\(chip)/stable-mac.yml"),as:UTF8.self)
            let lines = text.components(separatedBy:.newlines).map { $0.clean }
            guard let path = lines.first(where:{ $0.hasPrefix("https://download.deepseek.com/dsh-desk/bin/mac-\(chip)/") && $0.hasSuffix(".zip") }),
                  let url = URL(string:path), let index = lines.firstIndex(of:"sha512: >-"), index+1 < lines.count else {
                throw InstallError("无法读取 DeepSeek Harness 版本。")
            }
            let archive = try await Package(url:url,digest:"sha512-" + lines[index+1]).download(in:folder)
            try run("/usr/bin/ditto",["-x","-k",archive.path,folder.path])
            source = folder.appendingPathComponent("DeepSeek Harness.app")
            target = apps.appendingPathComponent("DeepSeek Harness.app")
        }
        let team:String
        switch agent {
        case .orca: team = "6CX3WHS9HZ"
        case .dsh: team = "NAN929V4UM"
        case .claude: team = "Q6L2SF6YDW"
        case .codex: team = "2DC432GLL2"
        }
        try run("/usr/bin/codesign",["--verify","--strict","-R","=anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"",source.path])
        if agent == .orca || agent == .dsh {
            guard fm.isExecutableFile(atPath:source.appendingPathComponent(agent.bundledCLI).path) else { throw InstallError("安装包中缺少命令行工具。") }
        } else { try run(source.path,["--version"]) }
        try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
        try fm.moveItem(at:source,to:target)
    }
}
