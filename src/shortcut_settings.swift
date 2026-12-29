import SwiftUI
import Carbon

struct ShortcutSettings: View {
    let manager: ShortcutManager
    @State private var draft: ShortcutPair
    @State private var failure: String?
    @State private var system: Set<Shortcut> = []
    @State private var recording:WritableKeyPath<ShortcutPair,Shortcut>?
    @State private var input = ShortcutRecording()
    @State private var monitor:Any?
    @Environment(\.dismiss) private var dismiss

    init(manager:ShortcutManager) {
        self.manager = manager
        _draft = State(initialValue:manager.value)
    }

    var body:some View {
        let issue = draft.problem(system:system) ?? failure
        VStack(alignment:.leading,spacing:24) {
            row("唤起或收起随手记",\.quick)
            Divider()
            row("唤起或收起收件箱",\.inbox)
            if let issue {
                Label(issue,systemImage:"exclamationmark.triangle").foregroundStyle(.red)
                    .fixedSize(horizontal:false,vertical:true)
            } else if recording != nil {
                Text("同时按下想用的组合键，按 Esc 取消。").foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
            HStack(spacing:8) {
                Button("全部停用") { draft = .disabled; failure = nil }
                Button("使用预设") { draft = ShortcutPair(); failure = nil }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if let message = manager.apply(draft) { failure = message }
                    else { dismiss() }
                }.disabled(issue != nil || recording != nil).buttonStyle(.borderedProminent)
            }
        }
        .padding(.top,8)
        .onAppear { system = Shortcut.systemKeys() ?? [] }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) { _ in
            if recording != nil {
                stop()
                failure = "已取消录入。如果组合键唤起了系统功能，请换一组。"
            }
        }
    }

    private func row(_ title:String,_ key:WritableKeyPath<ShortcutPair,Shortcut>) -> some View {
        let current = draft[keyPath:key]
        let active = recording == key
        let label = active ? (input.held == .off ? "请按快捷键…" : input.held.label)
            : (current == .off ? "录入快捷键" : current.label)
        return HStack(spacing:8) {
            Text(title).font(.headline)
            Spacer()
            Button { start(key) } label: {
                Text(label).frame(minWidth:208)
            }.controlSize(.large).foregroundStyle(active ? Color.accentColor : Color.primary)
                .accessibilityLabel(title + "，" + label)
            Button { draft[keyPath:key] = .off; failure = nil } label: {
                Image(systemName:"xmark.circle.fill")
            }.buttonStyle(.plain).disabled(current == .off).help("停用").accessibilityLabel("停用" + title)
        }
    }

    private func start(_ key:WritableKeyPath<ShortcutPair,Shortcut>) {
        stop()
        failure = nil
        input = ShortcutRecording()
        recording = key
        manager.onRecorded = { finish($0) }
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.flagsChanged,.leftMouseDown,.rightMouseDown]) { event in
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                stop()
                return event
            }
            if event.type == .keyDown && event.keyCode == kVK_Escape {
                stop()
            } else if let shortcut = input.input(flags:event.modifierFlags,key:event.type == .keyDown ? Int(event.keyCode) : nil) {
                finish(shortcut)
            }
            return nil
        }
    }

    private func finish(_ shortcut:Shortcut) {
        guard let key = recording else { return }
        stop()
        system = Shortcut.systemKeys() ?? system
        var next = draft
        next[keyPath:key] = shortcut
        if let issue = next.problem(system:system) { failure = issue }
        else { draft = next }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        manager.onRecorded = nil
        recording = nil
    }
}
