import Foundation

@main
struct UpdateCheck {
    static func main() async throws {
        precondition(DownloadProgress(received:30,total:120).fraction == 0.25)
        precondition(DownloadProgress(received:40,total:0).fraction == nil)
        precondition(DownloadProgress(received:120,total:120).label.hasPrefix("100%"))
        let release = Release(tag_name:"v0.2.10",assets:[],body:nil)
        let upgrade = try release.version(after:"0.2.9")
        let current = try release.version(after:"0.2.10")
        let downgrade = try release.version(after:"0.3.0")
        precondition(upgrade == "0.2.10" && current == nil && downgrade == nil)
        precondition((try? release.package("EDWIN-0.2.10-macOS-arm64.dmg")) == nil)
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:folder) }
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        let old = folder.appendingPathComponent("当前.app")
        let new = folder.appendingPathComponent("待安装.app")
        try Data("原版本".utf8).write(to:old)
        try Data("新版本".utf8).write(to:new)
        precondition((try? release.verify(new)) == nil)
        precondition((try? Installer.swap(old,folder.appendingPathComponent("不存在"))) == nil)
        try Installer.swap(old,new)
        let updated = try Data(contentsOf:old)
        try Installer.swap(old,new)
        let restored = try Data(contentsOf:old)
        precondition(updated == Data("新版本".utf8) && restored == Data("原版本".utf8))
        print("通过 版本比较、缺包、拒绝无签名包、替换失败和回退")
        if CommandLine.arguments.contains("--published") {
            let latest = try await Release.latest()
            let (events,sink) = AsyncStream.makeStream(of:DownloadProgress.self)
            let app = try await latest.stage(after:"0.2.6",in:folder) { sink.yield($0) }
            sink.finish()
            var progress:[Double] = []
            for await event in events {
                if let fraction = event.fraction { progress.append(fraction) }
            }
            precondition(progress.first == 0 && progress.last == 1 && progress == progress.sorted())
            print("下载进度",progress.map { Int($0*100) })
            let version = try String(contentsOfFile:"VERSION",encoding:.utf8).clean
            precondition(latest.tag_name == "v" + version && fm.fileExists(atPath:app.path))
            print("通过 GitHub 下载与安装前验证",version)
        } else if CommandLine.arguments.count == 3 {
            let url = URL(fileURLWithPath:CommandLine.arguments[1])
            let signature = CommandLine.arguments[2]
            let test = Release(tag_name:"v0.2.6",assets:[],body:"<!--\r\nEDWIN-Signature " + signature + "\r\n-->")
            let app = try test.unpack(url,in:folder,version:"0.2.6")
            let install = folder.appendingPathComponent("安装")
            try fm.createDirectory(at:install,withIntermediateDirectories:false)
            let installed = install.appendingPathComponent("EDWIN.app")
            try fm.createDirectory(at:installed,withIntermediateDirectories:false)
            try Installer.swap(installed,app)
            try Installer.run("/usr/bin/codesign",["--verify","--strict",installed.path])
            let fake = folder.appendingPathComponent(url.lastPathComponent)
            try Data("测试篡改".utf8).write(to:fake)
            precondition((try? test.verify(fake)) == nil)
            print("通过 本地签名、挂载、核验应用、替换临时应用、拒绝篡改")
        }
    }
}
