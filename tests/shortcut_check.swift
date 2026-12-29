import AppKit
import Carbon

@main
struct ShortcutCheck {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let domain = "test.workbench." + UUID().uuidString
        let preferences = UserDefaults(suiteName:domain)!
        defer { preferences.removePersistentDomain(forName:domain) }
        let manager = ShortcutManager(defaults:preferences)
        let initial = ShortcutPair()
        precondition(initial.quick.label == "Fn + Control + Option")
        precondition(initial.inbox.label == "Control + Option + I")
        var recorder = ShortcutRecording()
        precondition(recorder.input(flags:.function) == nil)
        precondition(recorder.input(flags:[.function,.control]) == nil)
        precondition(recorder.input(flags:[.function,.control,.option]) == nil)
        precondition(recorder.input(flags:[.control,.option]) == nil)
        precondition(recorder.input(flags:[]) == initial.quick)
        recorder = ShortcutRecording()
        precondition(recorder.input(flags:[.option,.control],key:kVK_ANSI_I) == initial.inbox)
        precondition(recorder.input(flags:[],key:kVK_Space)?.problem(system:[]) != nil)
        print("通过 松键保留完整修饰键组合、键盘录入、普通空格不注册")
        let off = Shortcut(modifiers:0)
        let disabled = ShortcutPair(quick:off,inbox:off)
        guard manager.value == disabled else { print("未配置却自动启用快捷键"); exit(1) }
        precondition(disabled.problem(system:[]) == nil)
        precondition(ShortcutPair(quick:off,inbox:initial.inbox).problem(system:[]) == nil)
        precondition(ShortcutPair(quick:off,inbox:Shortcut(modifiers:0,key:kVK_Space)).problem(system:[]) != nil)
        var trigger = ModifierTrigger()
        precondition(!trigger.pressed(off,flags:[]))
        var custom = initial
        custom.quick = Shortcut(modifiers:cmdKey | optionKey, key:kVK_Space)
        precondition(custom.problem(system:[custom.quick])?.contains("系统") == true)
        custom.quick = custom.inbox
        precondition(custom.problem(system:[]) != nil)
        custom.quick = Shortcut(modifiers:controlKey | optionKey)
        precondition(custom.problem(system:[]) != nil)
        custom.quick = Shortcut(modifiers:shiftKey, key:kVK_ANSI_A)
        precondition(custom.problem(system:[]) != nil)
        print("通过 默认快捷键、系统占用、重复、前缀冲突及普通输入保护")

        custom = initial
        custom.inbox = Shortcut(modifiers:cmdKey | optionKey | shiftKey, key:kVK_ANSI_J)
        precondition(manager.apply(custom) == nil)
        precondition(manager.start() == nil)
        defer { manager.stop() }
        precondition(ShortcutManager(defaults:preferences).value == custom)
        var invalid = custom
        invalid.quick = custom.inbox
        precondition(manager.apply(invalid) != nil)
        precondition(manager.value == custom && ShortcutManager(defaults:preferences).value == custom)
        let other = ShortcutManager(defaults:preferences)
        precondition(other.start() != nil, "应提示已注册的组合冲突")
        other.stop()
        var swapped = ShortcutPair(quick:custom.inbox,inbox:custom.quick)
        precondition(manager.apply(swapped) == nil)
        swapped.inbox = Shortcut(modifiers:controlKey | optionKey | shiftKey,key:kVK_ANSI_J)
        precondition(manager.apply(swapped) == nil)
        print("通过 自定义、保存后重读、快捷键互换与注册冲突")

        if let keys = Shortcut.systemKeys() {
            let spotlight = Shortcut(modifiers:cmdKey,key:kVK_Space)
            if keys.contains(spotlight) {
                invalid.quick = spotlight
                precondition(manager.apply(invalid)?.contains("系统") == true)
                print("通过 本机系统快捷键冲突提醒")
            }
        } else { fatalError("无法核对系统快捷键") }
        precondition(manager.apply(disabled) == nil)
        let reopened = ShortcutManager(defaults:preferences)
        precondition(reopened.value == disabled && reopened.start() == nil)
        precondition(other.start() == nil, "停用后应释放原组合")
        other.stop()
        reopened.stop()
        print("通过 未设置时停用、释放快捷键及重开保持停用")
        try checkWindows()
        print("快捷键自测完成")
    }

    @MainActor static func checkWindows() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let desk = try Desk(storage:Storage(directory:folder),sorter:{ _,_ in Arrangement() })
        let selected = UUID()
        desk.update { $0.items = [Item(id:selected,original:"测试事项",text:"测试事项",stage:.inbox)] }
        desk.selection = selected
        let windows = Windows(store:desk)
        let panel = windows.panel, inbox = windows.inbox
        let other = NSWindow(contentRect:NSRect(x:0,y:0,width:160,height:96),styleMask:.titled,backing:.buffered,defer:false)
        windows.enableShortcuts()
        defer { desk.shortcuts.stop(); panel.orderOut(nil); inbox.orderOut(nil); other.orderOut(nil) }
        func check(_ ok:@autoclosure () -> Bool,_ message:String) {
            // 等待 AppKit 完成窗口交接，避免在同一轮事件里连续切换焦点。
            let earliest = Date().addingTimeInterval(0.05)
            let end = Date().addingTimeInterval(2)
            repeat {
                if let event = app.nextEvent(matching:.any,until:Date().addingTimeInterval(0.03),inMode:.default,dequeue:true) {
                    app.sendEvent(event)
                }
            } while Date() < earliest || (!ok() && Date() < end)
            if !ok() {
                print("失败",message,"应用活跃",app.isActive,"收件箱",inbox.isVisible,inbox.isKeyWindow,"随手记",panel.isVisible,panel.isKeyWindow)
                exit(1)
            }
            print("通过",message)
        }
        let quick = desk.shortcuts.onQuick, box = desk.shortcuts.onInbox
        app.activate()
        box()
        check(app.isActive && inbox.isKeyWindow,"快捷键唤起收件箱")
        quick()
        check(panel.isKeyWindow && panel.firstResponder === windows.input,"从收件箱唤起随手记并聚焦")
        windows.input.string = "未提交草稿"
        quick()
        check(!panel.isVisible && windows.input.string == "未提交草稿" && desk.book.items.count == 1,"再次按键收起随手记，草稿不提交也不清空")
        quick()
        check(panel.isKeyWindow && windows.input.string == "未提交草稿","重唤随手记恢复草稿")
        other.makeKeyAndOrderFront(nil)
        check(panel.isVisible && !panel.isKeyWindow,"随手记可见但失焦")
        quick()
        check(panel.isKeyWindow && panel.firstResponder === windows.input,"失焦后按键重新聚焦随手记")
        box()
        check(inbox.isKeyWindow && !panel.isVisible,"随手记切回收件箱")
        other.makeKeyAndOrderFront(nil)
        check(inbox.isVisible && !inbox.isKeyWindow,"收件箱可见但失焦")
        box()
        check(inbox.isKeyWindow,"失焦后按键聚焦收件箱")
        box()
        check(!inbox.isVisible,"再次按键收起收件箱")
        box()
        check(inbox.isKeyWindow && desk.selection == selected,"重唤收件箱保留详情")
        windows.showInbox()
        check(inbox.isKeyWindow,"菜单栏和重新打开应用仍可直接唤起")
        other.makeKeyAndOrderFront(nil)
        inbox.miniaturize(nil)
        check(inbox.isMiniaturized,"收件箱已进入最小化状态")
        box()
        check(inbox.isKeyWindow && !inbox.isMiniaturized,"快捷键恢复最小化的收件箱")
    }
}
