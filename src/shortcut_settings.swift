import SwiftUI

struct ShortcutSettings: View {
    let manager: ShortcutManager
    @State private var draft: ShortcutPair
    @State private var failure: String?
    @State private var system: Set<Shortcut> = []
    @Environment(\.dismiss) private var dismiss

    init(manager:ShortcutManager) {
        self.manager = manager
        _draft = State(initialValue:manager.value)
    }

    var body:some View {
        let issue = draft.problem(system:system) ?? failure
        VStack(alignment:.leading,spacing:24) {
            ShortcutRow(title:"唤起 " + Product.quick,binding:$draft.quick)
            Divider()
            ShortcutRow(title:"唤起 " + Product.inbox,binding:$draft.inbox)
            if let issue {
                Label(issue,systemImage:"exclamationmark.triangle").foregroundStyle(.red)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            HStack(spacing:8) {
                Button("全部停用") { draft = .disabled }
                Button("使用预设") { draft = ShortcutPair() }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if let message = manager.apply(draft) { failure = message }
                    else { dismiss() }
                }.disabled(issue != nil).buttonStyle(.borderedProminent)
            }
        }
        .padding(.top,8)
        .onAppear { system = Shortcut.systemKeys() ?? [] }
        .onChange(of:draft) { failure = nil }
    }
}

private struct ShortcutRow: View {
    let title:String
    @Binding var binding:Shortcut

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(binding == .off ? "已停用" : binding.label).foregroundStyle(.secondary)
            }
            HStack(spacing:8) {
                ForEach(Shortcut.buttons,id:\.mask) { button in
                    Toggle(button.name,isOn:Binding(get:{
                        binding.modifiers & button.mask != 0
                    },set:{ enabled in
                        if enabled { binding.modifiers |= button.mask }
                        else { binding.modifiers &= ~button.mask }
                    })).toggleStyle(.checkbox)
                }
                Spacer(minLength:0)
                Picker(title + "主键",selection:$binding.key) {
                    Text("无主键").tag(nil as Int?)
                    Divider()
                    ForEach(Shortcut.keys,id:\.code) { key in
                        Text(key.name).tag(Optional(key.code))
                    }
                }.labelsHidden().fixedSize()
            }
        }
    }
}
