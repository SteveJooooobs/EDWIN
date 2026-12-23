import SwiftUI

@MainActor
final class AppUpdate:ObservableObject {
    let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    @Published var available:Release?
    @Published var message = ""
    @Published var busy = false

    func check() {
        guard !busy else { return }
        message = "正在检查更新…"
        busy = true
        available = nil
        Task {
            defer { busy = false }
            do {
                let latest = try await Release.latest()
                if let version = try latest.version(after:current) {
                    _ = try latest.package("EDWIN-\(version)-macOS-\(Release.arch).dmg")
                    available = latest
                    message = "发现新版本 " + version
                } else { message = "当前已是最新版本" }
            } catch { message = error.localizedDescription }
        }
    }

    func install(_ desk:Desk) {
        guard let available,!busy else { return }
        busy = true
        message = "正在下载并校验安装包…"
        Task {
            defer { busy = false }
            do {
                let fm = FileManager.default
                let installed = Bundle.main.bundleURL
                guard installed.pathExtension == "app",fm.isWritableFile(atPath:installed.deletingLastPathComponent().path) else {
                    throw InstallError("请先把 EDWIN 移到可写的应用程序目录。")
                }
                let folder = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:installed,create:true)
                defer { try? fm.removeItem(at:folder) }
                let staged = try await available.stage(after:current,in:folder)
                guard !desk.book.items.contains(where:{$0.busy}),desk.connections.busy.isEmpty,
                      desk.connections.signingIn == nil,!desk.hasQuickDraft(),!desk.hasCommentDraft else {
                    throw InstallError("请先保存草稿，等正在处理的任务结束后再更新。")
                }
                try Installer.swap(installed,staged)
                let relaunch = Process()
                relaunch.executableURL = URL(fileURLWithPath:"/bin/sh")
                relaunch.arguments = ["-c",#"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#,"edwin",String(ProcessInfo.processInfo.processIdentifier),installed.path]
                do { try relaunch.run() } catch {
                    try Installer.swap(installed,staged)
                    throw error
                }
                message = "正在重启…"
                DispatchQueue.main.async { NSApp.terminate(nil) }
            } catch { message = error.localizedDescription }
        }
    }
}

struct UpdateSettings:View {
    @ObservedObject var update:AppUpdate
    let desk:Desk
    var body:some View {
        VStack(spacing:16) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:64,height:64)
            Text("EDWIN " + update.current).font(.title2.bold())
            if update.busy { ProgressView().controlSize(.small) }
            if !update.message.isEmpty {
                Text(update.message).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let body = update.available?.body?.components(separatedBy:"### Mac 安装").first {
                ScrollView {
                    Text(body.replacingOccurrences(of:"### ",with:"").clean).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:88)
            }
            HStack {
                Button("检查更新") { update.check() }
                if update.available != nil {
                    Button("安装并重启") { update.install(desk) }.buttonStyle(.borderedProminent)
                }
            }.disabled(update.busy)
            Link("在 GitHub 查看版本",destination:URL(string:"https://github.com/\(Release.repository)/releases/latest")!)
        }.frame(maxWidth:.infinity).padding(.top,16)
    }
}
