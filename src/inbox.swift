import SwiftUI

struct Inbox: View {
    @ObservedObject var desk: Desk
    @ObservedObject var shortcuts: ShortcutManager
    @StateObject private var motion = BoardMotion()
    @State private var filter = SectionFilter.all
    @State private var range = InboxRange.week
    @State private var now = Date()
    @State private var query = ""
    @State private var settings = false
    @State private var calendarOpen = false
    @State private var picked = Date()

    var body: some View {
        let list = InboxList(items:desk.book.items,range:range,filter:filter,query:query,now:now)
        let active = desk.book.items.first { $0.id == desk.selection }
        GeometryReader { size in
            if let active {
                HStack(spacing:0) {
                    VStack(spacing:16) {
                        HStack {
                            Button { desk.selection = nil } label: {
                                Label("返回",systemImage:"chevron.left")
                            }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                            Spacer()
                            actions
                        }
                        column(active.category,list:list,selected:active)
                    }
                    .padding(16).frame(width:size.size.width * 6/16)
                    .background(Color(nsColor:.windowBackgroundColor))
                    .overlay(alignment:.trailing) { Divider() }
                    Detail(desk:desk,item:active).id(active.id).frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            } else {
                VStack(alignment:.leading,spacing:16) {
                    HStack(spacing:16) {
                        Text("收件箱").font(.title2.bold())
                        TextField("搜索标题、正文或项目",text:$query)
                            .textFieldStyle(.roundedBorder).frame(width:size.size.width * 5/16)
                        Spacer()
                        if desk.refreshing { ProgressView().controlSize(.small).help("正在更新项目与会话") }
                        actions
                    }
                    HStack(spacing:16) {
                        Picker("任务状态",selection:$filter) {
                            ForEach(SectionFilter.allCases,id:\.self) { option in
                                Text("\(option.rawValue) \(list.count(option))").tag(option)
                            }
                        }.labelsHidden().pickerStyle(.segmented).fixedSize()
                        Spacer()
                        if filter == .pending {
                            Label("全部日期",systemImage:"calendar").foregroundStyle(.secondary)
                        } else {
                            dateControls.fixedSize()
                        }
                    }.frame(height:24)
                    Divider()
                    if list.items.isEmpty {
                        empty
                    } else {
                        HStack(alignment:.top,spacing:0) {
                            ForEach(Kind.allCases,id:\.self) { kind in
                                let width = BoardDrag.column(kind,size:CGSize(width:size.size.width-48,height:0)).width
                                column(kind,list:list,selected:nil)
                                    .padding(.horizontal,16)
                                    .frame(width:width)
                                    .background(motion.drag?.target == kind ? Color.accentColor.opacity(0.07) : .clear,in:RoundedRectangle(cornerRadius:8))
                                    .overlay(alignment:.trailing) {
                                        if kind != .thought { Color(nsColor:.separatorColor).frame(width:1) }
                                    }
                            }
                        }
                        .coordinateSpace(name:"inboxBoard")
                        .onGeometryChange(for:CGSize.self) { $0.size } action: { motion.size = $0 }
                        .overlay {
                            if let drag = motion.drag, let lifted = motion.lifted {
                                DragPreview(drag:drag,content:lifted)
                            }
                        }
                    }
                }.padding(.horizontal,24).padding(.top,16)
            }
        }
        .environmentObject(motion)
        .safeAreaInset(edge:.bottom,spacing:0) {
            Text("everything in order,everything in motion。")
                .font(.system(size:10)).tracking(0.4).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity).padding(.vertical,8)
        }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in now = Date() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in now = Date() }
        .sheet(isPresented:$settings) { SettingsView(desk:desk) }
        .alert(Product.name,isPresented:Binding(get:{ !desk.error.isEmpty },set:{ if !$0 { desk.error = "" } })) { Button("好") {} } message: { Text(desk.error) }
    }

    private var actions:some View {
        HStack(spacing:8) {
            Button { settings = true } label: { Image(systemName:"gearshape") }
                .help("偏好设置").accessibilityLabel("偏好设置")
            Button { desk.onQuick() } label: { Label("随手记",systemImage:"square.and.pencil") }
                .keyboardShortcut("n").buttonStyle(.borderedProminent)
        }
    }

    private func column(_ kind:Kind,list:InboxList,selected:Item?) -> some View {
        var days = list.days(for:kind)
        if let selected, !list.items.contains(where:{ $0.id == selected.id }) {
            // 从待推进发出后，详情留在当前事项，返回三栏时仍按原条件筛选。
            days = InboxList(items:[selected]+list.items,range:.all,filter:.all,query:"",now:now).days(for:kind)
        }
        return InboxColumn(desk:desk,kind:kind,days:days,now:now,showAll:filter != .all || !query.clean.isEmpty)
            .id(kind)
    }

    private var empty:some View {
        VStack(spacing:16) {
            Image(systemName:query.isEmpty ? "tray" : "magnifyingglass").font(.system(size:36,weight:.light)).foregroundStyle(.secondary)
            Text(emptyTitle).font(.title3.weight(.medium))
            if desk.book.items.isEmpty {
                Button("记一件事") { desk.onQuick() }.buttonStyle(.borderedProminent).controlSize(.large)
                if shortcuts.value.quick != .off {
                    Text(shortcuts.value.quick.label).foregroundStyle(.secondary)
                }
            } else {
                Button("查看全部记录") { range = .all; filter = .all; query = "" }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    private var emptyTitle:String {
        if !query.clean.isEmpty { return "没有匹配的记录" }
        switch filter {
        case .pending: return "没有待推进任务"
        case .review: return "这段时间没有待验收任务"
        case .all: return "这段时间没有记录"
        }
    }

    private var dateControls:some View {
        HStack(spacing:8) {
            Menu {
                ForEach([InboxRange.today,.week,.month,.quarter,.all],id:\.self) { period in
                    Button(period.label) { range = period }
                }
            } label: {
                Label(range.label,systemImage:"calendar")
            }.accessibilityLabel("日期范围，" + range.label)
            Spacer(minLength:0)
            Button("今天") { range = .today }.disabled(range == .today)
            Button {
                if case .date(let date) = range { picked = date } else { picked = Date() }
                calendarOpen = true
            } label: { Text("指定日期") }
            .accessibilityLabel("指定日期").help("指定日期")
            .popover(isPresented:$calendarOpen) {
                VStack(spacing:16) {
                    DatePicker("指定日期",selection:$picked,in:...Date(),displayedComponents:.date)
                        .labelsHidden().datePickerStyle(.graphical)
                    Button("查看当天") { range = .date(picked); calendarOpen = false }.buttonStyle(.borderedProminent)
                }.padding(16)
            }
        }
    }

}

private struct InboxColumn: View {
    @ObservedObject var desk: Desk
    let kind:Kind
    let days:[InboxDay]
    let now:Date
    let showAll:Bool
    @EnvironmentObject private var motion:BoardMotion
    @State private var foldedDays: Set<Date> = []
    @State private var expanded: [UUID:Bool] = [:]
    @State private var renaming:UUID?
    @State private var draft = ""
    @FocusState private var focusedTitle:UUID?

    private var symbol:String {
        switch kind {
        case .task: return "checklist"
        case .idea: return "lightbulb"
        case .thought: return "cloud"
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:8) {
                Image(systemName:symbol).foregroundStyle(Color.accentColor).frame(width:16)
                Text(kind.rawValue).font(.headline)
                Text("\(days.reduce(0) { $0 + $1.count })").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
            }.frame(height:24)
            if days.isEmpty {
                Text("暂无" + kind.rawValue).font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity).padding(.top,32)
                Spacer()
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:16) {
                            ForEach(days) { day in
                                VStack(alignment:.leading,spacing:8) {
                                    dayHeader(day)
                                    if !foldedDays.contains(day.id) {
                                        ForEach(day.batches) { batch in
                                            batchView(batch).id(batch.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .onChange(of:motion.landing) {
                        guard let id = motion.landing,
                              let day = days.first(where:{ $0.batches.contains { $0.id == id } }) else { return }
                        foldedDays.remove(day.id)
                        DispatchQueue.main.async { reader.scrollTo(id) }
                    }
                }
            }
        }
        .onChange(of:days.map(\.id)) { foldedDays.removeAll() }
        .onChange(of:showAll) { expanded.removeAll(); foldedDays.removeAll() }
    }

    private func dayHeader(_ day:InboxDay) -> some View {
        let calendar = Calendar.current
        let date = calendar.isDate(day.id,equalTo:now,toGranularity:.year)
            ? day.id.formatted(.dateTime.month().day()) : day.id.formatted(.dateTime.year().month().day())
        let title = calendar.isDate(day.id,inSameDayAs:now) ? "今天 · " + date :
            (calendar.isDateInYesterday(day.id) ? "昨天 · " + date : date)
        let folded = foldedDays.contains(day.id)
        return Button {
            if folded { foldedDays.remove(day.id) } else { foldedDays.insert(day.id) }
        } label: {
            HStack(spacing:8) {
                Image(systemName:folded ? "chevron.right" : "chevron.down").font(.caption.bold()).frame(width:8)
                Text(title).font(.headline)
                Spacer()
                Text("\(day.count) 项").foregroundStyle(.secondary).font(.caption)
            }.frame(minHeight:24).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(folded ? "已收起" : "已展开")
    }

    private func batchView(_ batch:InboxBatch) -> some View {
        let single = batch.tasks.count == 1
        let selected = batch.tasks.contains { $0.id == desk.selection }
        let open = expanded[batch.id] ?? (!single && (selected || showAll || batch.tasks.contains { $0.stage.dispatching }))
        let block = VStack(alignment:.leading,spacing:8) {
            if single, let item = batch.tasks.first {
                card(item,disclosure:Binding(get:{ open },set:{ expanded[batch.id] = $0 }))
                if open {
                    Text(batch.original.clean).font(.callout).textSelection(.enabled)
                        .foregroundStyle(.secondary).padding(.horizontal,8)
                }
            } else {
                Button { expanded[batch.id] = !open } label: {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Image(systemName:open ? "chevron.down" : "chevron.right").font(.caption)
                        Text(batch.original.clean).lineLimit(open ? nil : 2).multilineTextAlignment(.leading)
                            .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                        Text("\(batch.tasks.count) 项").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,8).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(open ? "已展开" : "已收起")
                if open {
                    VStack(spacing:8) {
                        ForEach(batch.tasks) { item in card(item,disclosure:nil) }
                    }.padding(.leading,8).overlay(alignment:.leading) { Color(nsColor:.separatorColor).frame(width:1) }
                }
            }
        }
        return MovableBatch(batch:batch,kind:kind,desk:desk,editing:renaming != nil,content:block)
        .contextMenu {
            Button("复制原文") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(batch.original,forType:.string)
            }
        }
    }

    private func card(_ item:Item,disclosure:Binding<Bool>?) -> some View {
        let active = item.id == desk.selection
        return HStack(alignment:.top,spacing:8) {
            if let disclosure {
                Button { disclosure.wrappedValue.toggle() } label: {
                    Image(systemName:disclosure.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.caption).frame(width:16,height:24).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(disclosure.wrappedValue ? "收起原文" : "展开原文")
            }
            if renaming == item.id {
                cardContent(item,editing:true)
            } else {
                Button { desk.selection = item.id } label: {
                    cardContent(item,editing:false)
                }.buttonStyle(.plain)
            }
            Menu {
                Menu("分类") {
                    Picker("分类",selection:Binding(get:{ item.category },set:{ kind in
                        desk.edit(item.id) { $0.kind = kind }
                    })) {
                        ForEach(Kind.allCases,id:\.self) { type in Text(type.rawValue).tag(type) }
                    }.pickerStyle(.inline).labelsHidden()
                }
                Button("重命名") {
                    draft = item.heading
                    renaming = item.id
                }
            } label: {
                Image(systemName:"ellipsis").frame(width:24,height:24).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(.secondary)
                .help("更多操作").accessibilityLabel("更多操作").accessibilityValue(item.category.rawValue)
        }
        .frame(height:77).padding(.trailing,8)
        .padding(.leading,disclosure == nil ? 24 : 16)
        .background(active ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045),in:NoteOutline())
    }

    private func cardContent(_ item:Item,editing:Bool) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                if item.priority == .urgent { Image(systemName:"flag.fill").foregroundStyle(.orange).accessibilityLabel("紧急") }
                if editing {
                    TextField("事项标题",text:$draft)
                        .textFieldStyle(.plain)
                        .focused($focusedTitle,equals:item.id)
                        .onAppear { focusedTitle = item.id }
                        .onSubmit { saveTitle(item.id) }
                        .onExitCommand { renaming = nil }
                        .onChange(of:focusedTitle) {
                            if focusedTitle == nil { saveTitle(item.id) }
                        }
                } else {
                    Text(item.heading).lineLimit(1).help(item.heading)
                }
            }.font(.system(size:16,weight:.semibold))
            if !item.text.clean.isEmpty && item.text.clean.trimmingCharacters(in:.punctuationCharacters) != item.heading.trimmingCharacters(in:.punctuationCharacters) {
                Text(item.text.clean).font(.callout).foregroundStyle(Color.primary.opacity(0.70))
                    .multilineTextAlignment(.leading).lineLimit(2).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            HStack(spacing:8) {
                Text(item.date,format:.dateTime.hour().minute())
                if !item.path.isEmpty { Text(item.path.basename).lineLimit(1) }
                Spacer(minLength:0)
                if item.stage.dispatching { ProgressView().controlSize(.mini) }
                Text(item.stage.title).fixedSize()
                    .foregroundStyle(item.stage == .failed ? Color.red : item.stage.dispatching || item.stage == .review ? Color.accentColor : Color.secondary)
            }.font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).frame(height:64).contentShape(Rectangle())
    }

    private func saveTitle(_ id:UUID) {
        guard renaming == id else { return }
        renaming = nil
        if !draft.clean.isEmpty { desk.edit(id) { $0.rename(draft) } }
    }
}

struct Editor: View {
    @Binding var text: String
    var height: CGFloat = 96
    var label: String
    var body: some View {
        TextEditor(text:$text).font(.body).scrollContentBackground(.hidden)
            .padding(8).frame(height:height).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary)).accessibilityLabel(label)
    }
}

private struct ExecutionProgress: View {
    let start:Date
    let stage:Stage
    let activity:DispatchActivity?

    var body:some View {
        TimelineView(.periodic(from:start,by:1)) { tick in
            let elapsed = max(0,Int(tick.date.timeIntervalSince(start)))
            let quiet = tick.date.timeIntervalSince(activity?.date ?? start) >= 90
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Text(quiet ? "等待 Codex 返回" : (activity?.message ?? (stage == .sending ? "等待 Codex 接收" : "会话已建立")))
                    Spacer()
                    Text(String(format:"已用时 %02d:%02d",elapsed / 60,elapsed % 60)).monospacedDigit()
                }
                if let activity {
                    Text("最近更新 \(activity.date.formatted(.dateTime.hour().minute().second()))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if quiet {
                    Text("最近 90 秒没有新进度").foregroundStyle(.secondary)
                }
            }.padding(16).background(Color.accentColor.opacity(0.07),in:RoundedRectangle(cornerRadius:8))
        }
    }
}

struct Detail: View {
    @ObservedObject var desk: Desk
    let item: Item
    @State private var sheet: Sheet?
    enum Sheet: String, Identifiable {
        case preview, settings, feedback
        var id: String { rawValue }
    }
    private func field<T>(_ key: WritableKeyPath<Item,T>) -> Binding<T> {
        Binding(get:{ item[keyPath:key] },set:{ value in desk.edit(item.id) { $0[keyPath:key] = value } })
    }

    var sessions: [Session] { desk.catalog.options(item) }
    var selected: Session? { sessions.first { $0.id == item.thread } }
    var ready: Bool {
        guard !item.stage.busy && !item.text.clean.isEmpty else { return false }
        if item.target.copyOnly { return true }
        if item.target == .orca { return selected != nil }
        return !item.path.isEmpty && (item.thread.isEmpty || selected != nil)
    }
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        Text(item.stage.title).font(.title2.bold())
                        if item.stage.busy { ProgressView().controlSize(.small) }
                        if item.target == .codex, let url = CodexSession.link(item.thread) {
                            sessionButton(url)
                        }
                        Spacer()
                        Text(item.date,format:.dateTime.month().day().hour().minute()).foregroundStyle(.secondary)
                    }
                    if item.stage.dispatching, item.target == .codex, let entry = item.history.last {
                        ExecutionProgress(start:entry.date,stage:item.stage,activity:desk.activities[item.id])
                    }
                    if item.offline { Text("在线整理未返回，已按换行和分号拆分。").foregroundStyle(.secondary) }
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Text(item.category.rawValue).font(.headline)
                            Spacer()
                            Picker("优先级",selection:field(\.priority)) {
                                ForEach(Priority.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                            }.fixedSize()
                        }
                        Editor(text:field(\.text),label:"任务内容")
                    }.disabled(item.stage.busy)
                    routing.disabled(item.stage.busy)
                    if let last = item.history.last {
                        Divider()
                        if !last.result.isEmpty {
                            Text(last.state == .review ? "最新结果" : "处理记录").font(.headline)
                            ResultText(entry:last)
                        }
                        DisclosureGroup("交接记录（\(item.history.count)）") {
                            ForEach(item.history.reversed()) { entry in
                                VStack(alignment:.leading,spacing:8) {
                                    Divider()
                                    Text("\(entry.role.rawValue) · \(entry.target.rawValue) · \(entry.state.title)").bold()
                                    Text(entry.date.formatted()).font(.caption).foregroundStyle(.secondary)
                                    if !entry.thread.isEmpty {
                                        HStack(spacing:8) {
                                            Text(entry.thread).font(.caption).textSelection(.enabled)
                                            if entry.target == .codex, let url = CodexSession.link(entry.thread) {
                                                sessionButton(url)
                                            }
                                        }
                                    }
                                    if let receipt = entry.receipt { Text("回执 " + receipt).font(.caption).textSelection(.enabled) }
                                    if !entry.body.isEmpty { Text(entry.body).textSelection(.enabled) }
                                    if !entry.result.isEmpty { ResultText(entry:entry) }
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8)
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
            }
            Divider()
            HStack(spacing:8) {
                Menu("更多") {
                    if [.paused,.done].contains(item.stage) {
                        Button("重新处理") { desk.edit(item.id) { $0.record("重新处理",stage:.inbox) } }
                    } else {
                        Button("搁置") { desk.edit(item.id) { $0.record("暂时搁置",stage:.paused) } }
                    }
                    Button("刷新项目与会话") { desk.refresh() }
                    Button("项目与角色设置") { sheet = .settings }
                }.fixedSize()
                Button("回填结果") { sheet = .feedback }
                Spacer()
                if item.stage != .done {
                    Button(item.stage == .review ? "验收通过" : "标为完成") { desk.edit(item.id) { $0.record("本人确认完成",stage:.done) } }
                }
                Button(item.target.copyOnly ? "预览交接内容" : "预览发送") { sheet = .preview }
                    .buttonStyle(.borderedProminent).disabled(!ready)
            }.controlSize(.large).padding(.horizontal,24).padding(.vertical,16).disabled(item.stage.busy)
        }.sheet(item:$sheet) { mode in
            switch mode {
            case .settings: SettingsView(desk:desk, path:item.path)
            case .preview: PreviewView(desk:desk,item:item,session:selected,bodyText:desk.book.prompt(item))
            case .feedback: FeedbackView(desk:desk,item:item)
            }
        }
    }

    private func sessionButton(_ url:URL) -> some View {
        Button {
            if !NSWorkspace.shared.open(url) { desk.error = "无法打开会话，请检查 Codex 桌面应用。" }
        } label: {
            Label("在 Codex 中打开会话",systemImage:"arrow.up.right.square")
        }.buttonStyle(.link).fixedSize()
    }

    private var routing: some View {
        Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:16) {
            GridRow {
                Text("项目")
                HStack(spacing:8) {
                    Picker("项目",selection:Binding(get:{ item.path },set:{ path in
                        let project = desk.book.projects[path]
                        desk.edit(item.id) { $0.select(path,project:project) }
                    })) {
                        Text("未关联").tag("")
                        ForEach(desk.book.projects.keys.sorted { $0.basename.localizedStandardCompare($1.basename) == .orderedAscending },id:\.self) { path in
                            Text(projectTitle(path,desk.book.projects)).tag(path)
                        }
                    }.labelsHidden()
                    Button { desk.chooseFolder(item.id) } label:{ Image(systemName:"folder.badge.plus") }.help("选择项目目录").accessibilityLabel("选择项目目录")
                    Button { sheet = .settings } label:{ Image(systemName:"slider.horizontal.3") }.help("项目与角色设置").accessibilityLabel("项目与角色设置")
                }
            }
            GridRow {
                Text("角色")
                Picker("角色",selection:field(\.role)) {
                    ForEach(Role.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            GridRow {
                Text("接收方")
                Picker("接收方",selection:Binding(get:{ item.target },set:{ value in
                    desk.edit(item.id) { $0.target = value; $0.thread = "" }
                })) {
                    ForEach(Destination.allCases,id:\.self) { target in
                        Text(target.rawValue + (target.copyOnly ? "（手动转发）" : "")).tag(target)
                    }
                }.labelsHidden()
            }
            if !item.target.copyOnly {
                GridRow {
                    Text("会话")
                    if item.target == .codex && item.stage.dispatching {
                        Text(item.thread.isEmpty ? "等待 Codex 返回会话编号" : item.thread)
                            .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    } else {
                        Picker("会话",selection:field(\.thread)) {
                            Text(item.target == .orca ? (sessions.isEmpty ? "没有可用聊天" : "选择 Orca 聊天") : (item.path.isEmpty ? "先选择项目" : "新建会话")).tag("")
                            if !item.thread.isEmpty && selected == nil { Text(desk.refreshing ? "正在更新会话…" : "会话不可用，请重选").tag(item.thread) }
                            ForEach(sessions) { s in
                                Text(sessionTitle(s, recent:item.target == .codex && sessions.first?.id == s.id)).tag(s.id)
                            }
                        }.labelsHidden().frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
            if !item.stage.busy, let recent = desk.catalog.suggestion(item) {
                GridRow {
                    Color.clear.frame(width:0,height:0)
                    Button("续接最近会话 · " + sessionTitle(recent)) { desk.edit(item.id) { $0.thread = recent.id } }
                        .buttonStyle(.link).lineLimit(1).help(recent.title)
                }
            }
            GridRow {
                Color.clear.frame(width:0,height:0)
                Toggle("涉及界面或使用体验",isOn:field(\.ui))
            }
        }
    }
}

func projectTitle(_ path:String,_ projects:[String:Project]) -> String {
    let alias = projects[path]?.alias ?? ""
    let duplicate = projects.keys.filter { $0.basename == path.basename }.count > 1
    let name = duplicate ? (path as NSString).abbreviatingWithTildeInPath : path.basename
    return alias.isEmpty ? name : "\(alias) · \(name)"
}

func sessionTitle(_ session:Session,recent:Bool = false) -> String {
    (recent ? "最近 · " : "") + String(session.title.replacingOccurrences(of:"\n",with:" ").prefix(36)) + " · " + session.id.suffix(6)
}
