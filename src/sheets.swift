import SwiftUI

struct PreviewView: View {
    @ObservedObject var desk: Desk
    let item: Item
    let session: Session?
    @State var bodyText: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(item.target.copyOnly ? "复制给 " + item.target.rawValue : "发送给 " + item.target.rawValue).font(.title2.bold())
            Text(item.role.rawValue + " · " + (item.path.isEmpty ? "未关联项目" : item.path)).textSelection(.enabled)
            if let session {
                Text(session.title + " · " + session.id).lineLimit(3).textSelection(.enabled)
            } else if item.target == .codex { Text("新建会话") }
            if item.target == .codex {
                Text(item.role == .developer ? "开发任务允许 Codex 修改项目文件。" : "本次请求以只读模式运行。").foregroundStyle(.secondary)
            } else if item.target == .orca {
                if session?.path.isEmpty == true { Text("此聊天未关联项目，请核对工作区。").bold() }
                Text("沿用 Orca 会话的执行权限，可能修改文件。").foregroundStyle(.secondary)
            }
            Editor(text:$bodyText,height:320,label:"本次交接内容")
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(item.target.copyOnly ? "复制交接内容" : "确认发送") {
                    desk.confirm(item,body:bodyText)
                    dismiss()
                }.buttonStyle(.borderedProminent).disabled(bodyText.clean.isEmpty)
            }.controlSize(.large)
        }.padding(24).frame(width:640)
    }
}

struct FeedbackView: View {
    @ObservedObject var desk: Desk
    let item: Item
    @State private var result = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("回填结果 · " + item.role.rawValue).font(.title2.bold())
            Editor(text:$result,height:192,label:"反馈或修正记录")
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("保存结果") {
                    desk.edit(item.id) { $0.record(result,stage:.review) }
                    dismiss()
                }.buttonStyle(.borderedProminent).disabled(result.clean.isEmpty)
            }
        }.padding(24).frame(width:544)
    }
}

struct SettingsView: View {
    @ObservedObject var desk: Desk
    @State var path = ""
    @State private var tab = "项目"
    @State private var role = Role.developer
    @Environment(\.dismiss) private var dismiss

    private func bind<T>(_ key: WritableKeyPath<Notebook,T>) -> Binding<T> {
        Binding(get:{ desk.book[keyPath:key] },set:{ value in desk.update { $0[keyPath:key] = value } })
    }
    private func project<T>(_ key:WritableKeyPath<Project,T>) -> Binding<T> {
        Binding(get:{ (desk.book.projects[path] ?? Project())[keyPath:key] },set:{ value in
            desk.update { $0.projects[path]?[keyPath:key] = value }
        })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Picker("设置",selection:$tab) {
                ForEach(["项目","角色","通用规则","产品设计","快捷键"],id:\.self) { Text($0).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            switch tab {
            case "快捷键":
                ShortcutSettings(manager:desk.shortcuts)
            case "角色":
                Picker("角色",selection:$role) {
                    ForEach(Role.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Editor(text:Binding(get:{ desk.book.rules[role] ?? "" },set:{ value in desk.update { $0.rules[role] = value } }),height:208,label:"角色职责")
            case "产品设计":
                Text("界面与体验任务的设计要求").font(.headline)
                Editor(text:bind(\.design),height:232,label:"设计要求")
            case "通用规则":
                Text("每次交接都附带的要求").font(.headline)
                Editor(text:bind(\.common),height:232,label:"通用规则")
            default:
                Picker("项目",selection:$path) {
                    Text("选择项目").tag("")
                    ForEach(desk.book.projects.keys.sorted(),id:\.self) { key in
                        Text(projectTitle(key,desk.book.projects)).tag(key)
                    }
                }
                if let current = desk.book.projects[path] {
                    Text(path).textSelection(.enabled).foregroundStyle(.secondary)
                    TextField("项目别名",text:project(\.alias)).textFieldStyle(.roundedBorder)
                    Text("项目背景与验收条件").font(.headline)
                    Editor(text:project(\.background),height:112,label:"项目背景")
                    Picker("默认接收方",selection:Binding(get:{ current.owner },set:{ owner in
                        desk.update { book in book.projects[path]?.owner = owner; book.projects[path]?.thread = "" }
                    })) {
                        ForEach(Destination.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }
                    if !current.owner.copyOnly {
                        let options = desk.catalog.defaults(Item(original:"",text:"",path:path,target:current.owner))
                        Picker("默认会话",selection:project(\.thread)) {
                            Text(current.owner == .codex ? "新建会话" : "每次选择").tag("")
                            if !current.thread.isEmpty && !options.contains(where: { $0.id == current.thread }) {
                                Text("会话不可用，请重选").tag(current.thread)
                            }
                            ForEach(options) { session in Text(sessionTitle(session)).tag(session.id) }
                        }
                    }
                }
            }
            if tab != "快捷键" {
                Spacer(minLength:0)
                HStack {
                    Button("刷新项目与会话") { desk.refresh() }.disabled(desk.refreshing)
                    Spacer()
                    Button("完成") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.borderedProminent)
                }
            }
        }.padding(24).frame(width:608,height:456)
    }
}
