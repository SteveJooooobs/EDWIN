import SwiftUI

// 新旧两个测试应用均在临时目录运行，不打开真实收件箱。
@main @MainActor
final class RestartCheck:NSObject,NSApplicationDelegate {
    private let window = NSWindow(contentRect:NSRect(x:0,y:0,width:640,height:512),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    static var folder:URL { Bundle.main.bundleURL.deletingLastPathComponent() }

    static func require(_ condition:Bool,_ message:String) {
        if !condition { print(message); exit(1) }
    }

    static func main() throws {
        if Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String == "0.2.9" {
            try Data("\(ProcessInfo.processInfo.processIdentifier)".utf8).write(to:folder.appendingPathComponent("started"))
            return
        }
        let app = NSApplication.shared
        let delegate = RestartCheck()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        let defaults = UserDefaults.standard
        defer { defaults.removePersistentDomain(forName:Bundle.main.bundleIdentifier!) }
        let update = AppUpdate(defaults:defaults)
        update.checkAtLaunch()
        Self.require(!update.automatic && !update.checking,"意外启动了自动检查")
        update.automatic = true
        Self.require(AppUpdate(defaults:defaults).automatic,"自动检查未保存")
        update.automatic = false
        Self.require(!AppUpdate(defaults:defaults).automatic,"自动检查未关闭")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView:Host())
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+8) { print("旧进程未能退出"); exit(1) }
    }

    struct Host:View {
        @State private var open = false
        var body:some View {
            Text("测试收件箱").onAppear { open = true }.sheet(isPresented:$open) { Panel() }
        }
    }

    struct Panel:View {
        @Environment(\.dismiss) private var dismiss
        var body:some View {
            Text("测试更新").frame(width:320,height:160).interactiveDismissDisabled(true)
                .onAppear {
                    Task { @MainActor in
                        do {
                            try await Task.sleep(for:.milliseconds(600))
                            RestartCheck.require(NSApp.windows.contains { $0.attachedSheet != nil },"没有打开测试弹窗")
                            try await AppUpdate.closeSettings { dismiss() }
                            RestartCheck.require(!NSApp.windows.contains { $0.attachedSheet != nil },"弹窗仍未关闭")
                            try AppUpdate.restart(installed:Bundle.main.bundleURL,staged:RestartCheck.folder.appendingPathComponent("新版.app"))
                        } catch { print(error.localizedDescription); exit(1) }
                    }
                }
        }
    }
}
