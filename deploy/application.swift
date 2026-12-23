import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class Application: NSObject, NSApplicationDelegate {
    private var windows: Windows!
    private var status: NSStatusItem!
    private var changes: NSWindow?
    private var shortcutTitles: AnyCancellable?

    static func main() {
        let app = NSApplication.shared
        let delegate = Application()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        do {
            let support = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            let storage = try Storage(directory:support.appendingPathComponent("PersonalWorkbench"))
            let desk = try Desk(storage:storage)
            windows = Windows(store:desk)
            setupMenu()
            windows.enableShortcuts()
            desk.start()
            windows.showInbox()
            log.info("EDWIN 启动")
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法打开 EDWIN 数据"
            alert.informativeText = "请检查应用支持目录、数据库格式和可用空间。"
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification:Notification) {
        windows?.store.connections.stopLogin()
        windows?.store.shortcuts.stop()
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        windows?.showInbox()
        return true
    }

    private func setupMenu() {
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let mark = NSApp.applicationIconImage.copy() as! NSImage
        mark.size = NSSize(width:20,height:20)
        status.button?.image = mark
        status.button?.setAccessibilityLabel(Product.name)
        status.button?.toolTip = Product.name
        let tray = NSMenu()
        let quick = tray.addItem(withTitle:Product.quick,action:#selector(Windows.quick),keyEquivalent:"")
        let inbox = tray.addItem(withTitle:Product.inbox,action:#selector(Windows.showInbox),keyEquivalent:"")
        quick.target = windows
        inbox.target = windows
        shortcutTitles = windows.store.shortcuts.$value.sink { settings in
            quick.title = Product.quick + (settings.quick == .off ? "" : "    " + settings.quick.label)
            inbox.title = Product.inbox + (settings.inbox == .off ? "" : "    " + settings.inbox.label)
        }
        tray.addItem(.separator())
        tray.addItem(withTitle:"更新记录",action:#selector(showChanges),keyEquivalent:"").target = self
        tray.addItem(withTitle:"退出 " + Product.name,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = tray
        let bar = NSMenu()
        let appMenu = NSMenu()
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = appMenu
        appMenu.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(withTitle:"退出 " + Product.name,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = NSMenu(title:"编辑")
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = edit
        for (name, key, action) in [("撤销","z","undo:"),("重做","Z","redo:"),("剪切","x","cut:"),("复制","c","copy:"),("粘贴","v","paste:"),("全选","a","selectAll:")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        NSApp.mainMenu = bar
    }

    @objc func showChanges() {
        if changes == nil {
            guard let url = Bundle.main.url(forResource:"version_history",withExtension:"md"),
                  let text = try? String(contentsOf:url,encoding:.utf8),
                  let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String else { return }
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:528,height:352),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            window.title = Product.name + " 更新记录 · " + version
            window.contentView = NSHostingView(rootView:Notes(text:text,version:version))
            window.isReleasedWhenClosed = false
            window.center()
            changes = window
        }
        NSApp.activate()
        changes?.makeKeyAndOrderFront(nil)
    }
}
