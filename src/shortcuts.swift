import AppKit
import Carbon

struct Shortcut: Codable, Hashable {
    var modifiers:Int
    var key:Int? = nil
    static let off = Shortcut(modifiers:0)
    var modifiersOnly:Bool { key == nil && self != .off }

    static let buttons:[(mask:Int,flag:NSEvent.ModifierFlags,name:String)] = [
        (kEventKeyModifierFnMask,.function,"Fn"), (controlKey,.control,"Control"),
        (optionKey,.option,"Option"), (shiftKey,.shift,"Shift"), (cmdKey,.command,"Command")
    ]
    static let keys:[(code:Int,name:String)] = {
        let codes = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6,
                     29,18,19,20,21,23,22,26,28,25,50,27,24,33,30,42,41,39,43,47,44]
        let symbols = zip(codes,"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789`-=[]\\;',./").map { ($0,String($1)) }
        return [(kVK_Space,"空格"),(kVK_Return,"回车"),(kVK_Tab,"Tab")] + symbols
    }()

    var label:String {
        var names = Self.buttons.filter { modifiers & $0.mask != 0 }.map(\.name)
        if let key, let name = Self.keys.first(where:{ $0.code == key })?.name { names.append(name) }
        return names.joined(separator:" + ")
    }

    var identifier:UInt32 { UInt32((modifiers << 8) | (key ?? 0)) }

    static func systemKeys() -> Set<Shortcut>? {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr, let values = array?.takeRetainedValue() as? [[String:Any]] else { return nil }
        return Set(values.compactMap { value in
            guard value[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = value[kHISymbolicHotKeyCode as String] as? Int,
                  let flags = value[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            return Shortcut(modifiers:flags,key:code)
        })
    }

    func problem(system:Set<Shortcut>) -> String? {
        if self == .off { return nil }
        if let key, !Self.keys.contains(where:{ $0.code == key }) {
            return "暂不支持这个按键，请换一个组合。"
        }
        if key == nil {
            return modifiers.nonzeroBitCount < 2 ? "只用修饰键时，请至少同时按两个。" : nil
        }
        if modifiers & (optionKey | controlKey | cmdKey) == 0 { return "带主键时，请至少按住 Control、Option 或 Command 之一。" }
        if system.contains(self) { return "“\(label)”已被系统占用，请换一个组合。" }
        if modifiers == cmdKey, let key, [kVK_ANSI_Q,kVK_ANSI_W,kVK_ANSI_C,kVK_ANSI_X,kVK_ANSI_V,kVK_ANSI_Z,kVK_ANSI_A,kVK_ANSI_N,kVK_ANSI_H,kVK_ANSI_M].contains(key) {
            return "“\(label)”与常用应用快捷键冲突，请换一个组合。"
        }
        return nil
    }
}

struct ShortcutPair: Codable, Equatable {
    static let disabled = ShortcutPair(quick:.off,inbox:.off)
    var quick = Shortcut(modifiers:kEventKeyModifierFnMask | controlKey | optionKey)
    var inbox = Shortcut(modifiers:controlKey | optionKey,key:kVK_ANSI_I)

    func problem(system:Set<Shortcut>) -> String? {
        if let message = quick.problem(system:system) ?? inbox.problem(system:system) { return message }
        if quick == .off || inbox == .off { return nil }
        if quick == inbox { return "随手记和收件箱不能使用相同的快捷键。" }
        if (quick.key == nil && quick.modifiers & inbox.modifiers == quick.modifiers) ||
           (inbox.key == nil && inbox.modifiers & quick.modifiers == inbox.modifiers) {
            return "两个组合会同时触发，请调整修饰键。"
        }
        return nil
    }
}

struct ShortcutRecording {
    private(set) var held = Shortcut.off

    mutating func input(flags:NSEvent.ModifierFlags,key:Int? = nil) -> Shortcut? {
        var current = Shortcut.off
        for button in Shortcut.buttons where flags.contains(button.flag) {
            current.modifiers |= button.mask
        }
        if let key { return Shortcut(modifiers:current.modifiers,key:key) }
        if held != .off && current.modifiers == 0 { return held }
        if current.modifiers.nonzeroBitCount > held.modifiers.nonzeroBitCount { held = current }
        return nil
    }
}

struct ModifierTrigger {
    private var held = false
    mutating func pressed(_ shortcut:Shortcut, flags:NSEvent.ModifierFlags) -> Bool {
        guard shortcut.modifiersOnly else { return false }
        var current = 0
        for button in Shortcut.buttons where flags.contains(button.flag) { current |= button.mask }
        defer { held = current & shortcut.modifiers == shortcut.modifiers }
        return current == shortcut.modifiers && !held
    }
}

@MainActor
final class ShortcutManager: ObservableObject {
    @Published private(set) var value:ShortcutPair
    var onQuick: () -> Void = {}
    var onInbox: () -> Void = {}
    var onRecorded: ((Shortcut) -> Void)? {
        didSet {
            if onRecorded == nil {
                // 录制主键后，等仍按着的修饰键松开再响应唤起。
                _ = quickTrigger.pressed(value.quick,flags:NSEvent.modifierFlags)
                _ = inboxTrigger.pressed(value.inbox,flags:NSEvent.modifierFlags)
            }
        }
    }
    private let defaults:UserDefaults
    private let storageKey = "globalShortcuts"
    private var registrations: [Shortcut:EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private var timer: Timer?
    private var quickTrigger = ModifierTrigger()
    private var inboxTrigger = ModifierTrigger()
    private static let signature:UInt32 = 0x50445742

    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        value = defaults.data(forKey:storageKey).flatMap { try? JSONDecoder().decode(ShortcutPair.self,from:$0) } ?? .disabled
    }

    func start() -> String? {
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(),{ _,event,context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,
                                    MemoryLayout<EventHotKeyID>.size,nil,&id) == noErr,
                  id.signature == 0x50445742 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated {
                let manager = Unmanaged<ShortcutManager>.fromOpaque(context).takeUnretainedValue()
                if let recording = manager.onRecorded {
                    if let shortcut = manager.registrations.keys.first(where:{ $0.identifier == id.id }) {
                        recording(shortcut)
                    }
                } else if id.id == manager.value.quick.identifier { manager.onQuick() }
                else if id.id == manager.value.inbox.identifier { manager.onInbox() }
            }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard status == noErr else { return "无法启用全局快捷键，请使用菜单栏。" }
        let system = Shortcut.systemKeys() ?? []
        var warnings:[String] = []
        for binding in [value.quick,value.inbox] where binding.key != nil {
            if let warning = binding.problem(system:system) ?? register(binding) { warnings.append(warning) }
        }
        updateTimer()
        return warnings.isEmpty ? nil : warnings.joined(separator:"\n")
    }

    private func register(_ binding:Shortcut) -> String? {
        guard let code = binding.key, registrations[binding] == nil else { return nil }
        let hotID = EventHotKeyID(signature:Self.signature,id:binding.identifier)
        var ref:EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(code),UInt32(binding.modifiers),hotID,
                                         GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&ref)
        guard status == noErr, let ref else { return "“\(binding.label)”被其他应用占用或无法注册，请换一个组合。" }
        registrations[binding] = ref
        return nil
    }

    func apply(_ draft:ShortcutPair) -> String? {
        guard let system = Shortcut.systemKeys() else { return "暂时无法核对系统快捷键，请稍后再试。" }
        if let problem = draft.problem(system:system) { return problem }
        guard let data = try? JSONEncoder().encode(draft) else { return "无法保存快捷键。" }
        // 先取得全部新组合，失败时不影响正在使用的两个入口。
        let previous = Set(registrations.keys)
        for binding in [draft.quick,draft.inbox] {
            if let failure = register(binding) {
                keep(previous)
                return failure
            }
        }
        keep([draft.quick,draft.inbox])
        defaults.set(data,forKey:storageKey)
        value = draft
        updateTimer()
        return nil
    }

    private func keep(_ keys:Set<Shortcut>) {
        for (key,ref) in registrations where !keys.contains(key) {
            UnregisterEventHotKey(ref)
            registrations.removeValue(forKey:key)
        }
    }

    private func updateTimer() {
        timer?.invalidate()
        guard value.quick.modifiersOnly || value.inbox.modifiersOnly else { return }
        // 纯修饰键没有普通键码，只读取当前按键状态。
        timer = Timer.scheduledTimer(withTimeInterval:0.03,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let flags = NSEvent.modifierFlags
                if self.quickTrigger.pressed(self.value.quick,flags:flags), self.onRecorded == nil { self.onQuick() }
                if self.inboxTrigger.pressed(self.value.inbox,flags:flags), self.onRecorded == nil { self.onInbox() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        keep([])
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
}
