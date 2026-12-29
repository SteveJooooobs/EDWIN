import SwiftUI

@MainActor
final class AppUpdate:ObservableObject {
    let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    @Published var available:Release?
    @Published var message = ""
    @Published private(set) var checking = false
    @Published private(set) var installing = false
    @Published private(set) var progress:DownloadProgress?
    @Published var automatic:Bool {
        didSet { defaults.set(automatic,forKey:"checkUpdatesOnLaunch") }
    }
    private let defaults:UserDefaults
    var busy:Bool { checking || installing }

    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        automatic = defaults.bool(forKey:"checkUpdatesOnLaunch")
    }

    func checkAtLaunch() {
        if automatic { check() }
    }

    func check() {
        guard !busy else { return }
        message = "正在检查更新…"
        checking = true
        available = nil
        Task {
            defer { checking = false }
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

    private func ensureReady(_ desk:Desk) throws {
        guard !desk.book.items.contains(where:{$0.busy}),desk.connections.busy.isEmpty,
              desk.connections.signingIn == nil,!desk.hasQuickDraft(),!desk.hasCommentDraft,desk.subtaskDrafts.isEmpty else {
            throw InstallError("请先保存草稿，等正在处理的任务结束后再更新。")
        }
    }

    func install(_ desk:Desk,dismiss:(() -> Void)? = nil) {
        guard let available,!busy else { return }
        installing = true
        message = "正在下载安装包…"
        Task {
            defer { installing = false; progress = nil }
            var dismissed = false
            do {
                try ensureReady(desk)
                let fm = FileManager.default
                let installed = Bundle.main.bundleURL
                guard installed.pathExtension == "app",fm.isWritableFile(atPath:installed.deletingLastPathComponent().path) else {
                    throw InstallError("请先把 EDWIN 移到可写的应用程序目录。")
                }
                let folder = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:installed,create:true)
                defer { try? fm.removeItem(at:folder) }
                let staged = try await available.stage(after:current,in:folder) { value in
                    Task { @MainActor in
                        guard self.installing,value.received >= (self.progress?.received ?? 0) else { return }
                        self.progress = value
                        if value.fraction == 1 { self.message = "下载完成，正在校验安装包…" }
                    }
                }
                try ensureReady(desk)
                message = "正在安装并重启…"
                dismissed = true
                try await Self.closeSettings { dismiss?() }
                try ensureReady(desk)
                try Self.restart(installed:installed,staged:staged)
            } catch {
                message = error.localizedDescription
                if dismissed || dismiss == nil { desk.error = message }
            }
        }
    }

    // SwiftUI 弹窗仍挂在主窗口时，AppKit 会取消退出请求。
    static func closeSettings(_ dismiss:() -> Void) async throws {
        dismiss()
        for _ in 0..<60 {
            if !NSApp.windows.contains(where:{ $0.attachedSheet != nil }) && NSApp.modalWindow == nil { return }
            try await Task.sleep(for:.milliseconds(50))
        }
        throw InstallError("设置窗口未能关闭，请关闭弹窗后重新安装。")
    }

    static func restart(installed:URL,staged:URL) throws {
        try Installer.swap(installed,staged)
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath:"/bin/sh")
        relaunch.arguments = ["-c",#"""
            n=0
            while kill -0 "$1" 2>/dev/null; do
                n=$((n+1))
                [ "$n" -lt 100 ] || exit 1
                sleep 0.1
            done
            exec /usr/bin/open "$2"
            """#,"edwin",String(ProcessInfo.processInfo.processIdentifier),installed.path]
        do { try relaunch.run() } catch {
            try Installer.swap(installed,staged)
            throw error
        }
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}

struct UpdateSettings:View {
    @ObservedObject var update:AppUpdate
    let desk:Desk
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:16) {
            HStack(spacing:16) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:56,height:56)
                VStack(alignment:.leading,spacing:8) {
                    Text("EDWIN " + update.current).font(.title2.bold())
                    if !update.message.isEmpty {
                        Text(update.message).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength:0)
                if update.checking { ProgressView().controlSize(.small) }
            }
            Divider()
            if update.installing {
                VStack(spacing:8) {
                    ProgressView(value:update.progress?.fraction).progressViewStyle(.linear)
                        .accessibilityLabel("安装包下载进度")
                    if let progress = update.progress {
                        Text(progress.label).monospacedDigit().foregroundStyle(.secondary)
                    }
                }.frame(height:88)
            } else if let body = update.available?.body?.components(separatedBy:"### Mac 安装").first {
                ScrollView {
                    Text(body.replacingOccurrences(of:"### ",with:"").clean).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:88)
            }
            HStack {
                Toggle("启动时自动检查更新",isOn:$update.automatic).toggleStyle(.checkbox)
                Spacer()
                Button("检查更新") { update.check() }
                if update.available != nil {
                    Button("安装并重启") { update.install(desk) { dismiss() } }.buttonStyle(.borderedProminent)
                }
            }.disabled(update.busy)
            Link("在 GitHub 查看版本",destination:URL(string:"https://github.com/\(Release.repository)/releases/latest")!)
                .frame(maxWidth:.infinity,alignment:.leading)
        }.padding(.top,16)
    }
}
