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
            Text(item.path.isEmpty ? "未关联项目" : item.path).textSelection(.enabled)
            if let session {
                Text(session.title + " · " + session.id).lineLimit(3).textSelection(.enabled)
            } else if item.target == .codex { Text("新建会话") }
            if item.target == .codex {
                Text(item.role == .developer ? "本次允许 Codex 修改项目文件。" : "本次请求以只读模式运行。").foregroundStyle(.secondary)
            } else if item.target == .orca {
                if session?.path.isEmpty == true { Text("此聊天未关联项目，请核对工作区。").bold() }
                Text("沿用 Orca 会话的执行权限，可能修改文件。").foregroundStyle(.secondary)
            } else if !item.target.copyOnly {
                Text(item.target == .claudeCode ? "单次发送，Claude Code 不使用工具。" : "单次发送，DSH 以只读模式运行。").foregroundStyle(.secondary)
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

struct ProjectPicker: View {
    let book:Notebook
    @Binding var path:String
    var emptyTitle = "未关联"
    @State private var open = false

    var body:some View {
        Button {
            open = true
        } label: {
            HStack {
                Text(path.isEmpty ? emptyTitle : projectTitle(path,book.projects))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Image(systemName:"chevron.up.chevron.down").font(.caption)
            }.contentShape(Rectangle())
        }
        .popover(isPresented:$open) {
            ProjectSearch(book:book,path:path,emptyTitle:emptyTitle) { value in
                if path != value { path = value }
                open = false
            }
        }
    }
}

private struct ProjectSearch: View {
    let book:Notebook
    let path:String
    let emptyTitle:String
    let choose:(String) -> Void
    @State private var query = ""
    @FocusState private var searching:Bool
    @Environment(\.dismiss) private var dismiss

    var body:some View {
        let matches = book.projectPaths(matching:query)
        VStack(spacing:8) {
            TextField("搜索项目、别名或路径",text:$query)
                .textFieldStyle(.roundedBorder).focused($searching)
                .onAppear { searching = true }
                .onExitCommand { dismiss() }
                .onSubmit { if let first = matches.first { choose(first) } }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if query.clean.isEmpty && !emptyTitle.isEmpty { row("") }
                    ForEach(matches,id:\.self) { row($0) }
                    if matches.isEmpty && (!query.clean.isEmpty || emptyTitle.isEmpty) {
                        Text("没有匹配的项目").foregroundStyle(.secondary).padding(8)
                    }
                }
            }.frame(height:256)
        }.padding(16).frame(width:400)
    }

    private func row(_ value:String) -> some View {
        let alias = book.projects[value]?.alias.clean ?? ""
        return Button { choose(value) } label: {
            HStack {
                VStack(alignment:.leading,spacing:0) {
                    Text(value.isEmpty ? emptyTitle : (alias.isEmpty ? value.basename : alias))
                    if !value.isEmpty {
                        Text((value as NSString).abbreviatingWithTildeInPath)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer()
                if path == value { Image(systemName:"checkmark").foregroundStyle(Color.accentColor) }
            }.padding(8).contentShape(Rectangle())
        }.buttonStyle(.plain).help(value.isEmpty ? emptyTitle : value)
    }
}

struct SettingsView: View {
    @ObservedObject var desk: Desk
    @ObservedObject private var updater:AppUpdate
    @State private var tab:String
    @Environment(\.dismiss) private var dismiss

    init(desk:Desk) {
        self.desk = desk
        updater = desk.updater
        _tab = State(initialValue:desk.updater.available != nil ? "检查更新" : "角色")
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Picker("设置",selection:$tab) {
                ForEach(["角色","提示词","快捷键","连接智能体","检查更新"],id:\.self) { Text($0).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).disabled(updater.installing)
            switch tab {
            case "连接智能体":
                ConnectionSettings(connections:desk.connections)
            case "检查更新":
                UpdateSettings(update:desk.updater,desk:desk)
            case "快捷键":
                ShortcutSettings(manager:desk.shortcuts)
            case "角色":
                RoleSettings(desk:desk)
            default:
                Text("通用提示词").font(.headline)
                Editor(text:Binding(get:{ desk.book.common },set:{ value in
                    desk.update { $0.common = value }
                }),height:256,label:"通用提示词")
            }
            if tab != "快捷键" {
                Spacer(minLength:0)
                HStack {
                    Spacer()
                    Button("完成") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.borderedProminent).disabled(updater.installing)
                }
            }
        }.padding(24).frame(width:608,height:472).interactiveDismissDisabled(updater.installing)
    }
}

private struct RoleSettings: View {
    @ObservedObject var desk:Desk
    @State private var path = ""
    @State private var roles:[RolePreset] = []
    @State private var selected:UUID?
    @State private var deleting = false
    @State private var choosingProject = false
    @FocusState private var naming:Bool

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:16) {
                Text("按项目配置").font(.headline)
                ProjectPicker(book:desk.book,path:$path,emptyTitle:"通用")
                Text("仅保存预设，暂不用于发送").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment:.top,spacing:16) {
                VStack(spacing:8) {
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing:8) {
                                ForEach(roles) { role in
                                    let active = selected == role.id
                                    Button { selected = role.id } label: {
                                        Text(role.name.clean.isEmpty ? "未命名角色" : role.name)
                                            .lineLimit(1).padding(.horizontal,16)
                                            .frame(maxWidth:.infinity).frame(height:40)
                                            .background(active ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:8,style:.continuous))
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain).id(role.id).help(role.name)
                                        .accessibilityAddTraits(active ? .isSelected : [])
                                }
                            }
                        }
                        .onChange(of:selected) { if let selected { reader.scrollTo(selected) } }
                    }
                    Button {
                        if path.isEmpty { choosingProject = true }
                        else { addRole() }
                    } label: {
                        Label("新增角色",systemImage:"plus")
                            .frame(maxWidth:.infinity).frame(height:40)
                            .background(Color.accentColor.opacity(0.07),in:RoundedRectangle(cornerRadius:8,style:.continuous))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .popover(isPresented:$choosingProject) {
                        ProjectSearch(book:desk.book,path:path,emptyTitle:"") { project in
                            path = project
                        }
                    }
                }.font(.headline).frame(width:160)
                if let index = roles.firstIndex(where:{ $0.id == selected }) {
                    VStack(alignment:.leading,spacing:8) {
                        if path.isEmpty {
                            Text(roles[index].name).font(.headline).frame(height:24)
                        } else {
                            HStack(spacing:8) {
                                TextField("角色名称",text:field(roles[index].id,\.name))
                                    .textFieldStyle(.roundedBorder).focused($naming)
                                Button { deleting = true } label: { Image(systemName:"trash") }
                                    .buttonStyle(.plain).foregroundStyle(.secondary)
                                    .help("删除角色").accessibilityLabel("删除角色")
                            }.frame(height:24)
                        }
                        Editor(text:field(roles[index].id,\.prompt),height:248,label:"角色提示词")
                    }
                    .alert("删除“\(roles[index].name)”？",isPresented:$deleting) {
                        Button("取消",role:.cancel) {}
                        Button("删除",role:.destructive) {
                            roles.remove(at:index)
                            selected = roles.first?.id
                            save()
                        }
                    } message: { Text("将从当前项目移除这个角色及其提示词。") }
                } else {
                    Text(roles.isEmpty ? "点击新增角色" : "选择角色").foregroundStyle(.secondary)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }.frame(height:280)
        }.onChange(of:path,initial:true) {
            roles = desk.book.presets(for:path)
            selected = roles.first?.id
            if choosingProject {
                choosingProject = false
                addRole()
            }
        }
    }

    private func addRole() {
        let new = RolePreset(name:"新角色",prompt:"")
        roles.append(new)
        selected = new.id
        save()
        DispatchQueue.main.async { naming = true }
    }

    private func field(_ id:UUID,_ key:WritableKeyPath<RolePreset,String>) -> Binding<String> {
        Binding(get:{ roles.first(where:{ $0.id == id })?[keyPath:key] ?? "" },set:{ value in
            guard let i = roles.firstIndex(where:{ $0.id == id }) else { return }
            roles[i][keyPath:key] = value
            save()
        })
    }

    private func save() {
        desk.update { book in
            if path.isEmpty {
                for (role,preset) in zip(Role.allCases,roles) { book.rules[role] = preset.prompt }
            } else {
                book.projects[path]?.presets = roles
            }
        }
    }
}
