import AppKit
import Carbon

@main
struct ShortcutCheck {
    @MainActor static func main() {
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
    }
}
