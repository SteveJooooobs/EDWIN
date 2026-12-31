import SwiftUI

private extension Stage {
    var color:NSColor {
        switch self {
        case .sorting,.inbox: return .systemGray
        case .paused: return .systemOrange
        case .working: return .systemGreen
        case .review: return .systemBlue
        case .done: return NSColor(srgbRed:0.82,green:0.58,blue:0.06,alpha:1)
        }
    }

    var dot:NSImage {
        let tint = color
        return NSImage(size:NSSize(width:12,height:12),flipped:false) { rect in
            tint.setFill()
            NSBezierPath(ovalIn:rect.insetBy(dx:1,dy:1)).fill()
            return true
        }
    }
}

private struct StageOptions:View {
    @Binding var stage:Stage
    var body:some View {
        Picker("任务状态",selection:$stage) {
            ForEach(Stage.manual,id:\.self) { value in
                Label { Text(value.title) } icon: { Image(nsImage:value.dot) }.tag(value)
            }
        }.pickerStyle(.inline).labelsHidden()
    }
}

struct Inbox: View {
    @ObservedObject var desk: Desk
    @ObservedObject var shortcuts: ShortcutManager
    @StateObject private var motion = BoardMotion()
    @State private var filter = SectionFilter.all
    private var byTask:Bool { desk.book.byTask == true }
    @State private var range = InboxRange.week
    @State private var now = Date()
    @State private var query = ""
    @State private var searchFocused = false
    @State private var centimeter:CGFloat = 48

    @State private var searchFolds:Set<InboxFold> = []
    @State private var settings = false
    @State private var trash = false
    @State private var calendarOpen = false
    @State private var picked = Date()
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var burst:StarBurst?
    @State private var starOrigin = CGPoint.zero

    private func measure(_ screen:NSScreen?) {
        guard let screen,let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let mm = CGDisplayScreenSize(number.uint32Value).width
        if mm > 0 { centimeter = (screen.frame.width*10/mm).rounded() }
    }

    private var statusFilter:some View {
        Menu {
            Picker("按状态筛选",selection:$filter) {
                Text("全部状态").tag(SectionFilter.all)
                ForEach([SectionFilter.pending,.paused,.working,.review,.done],id:\.self) { option in
                    if let stage = option.stage {
                        Label { Text(stage.title) } icon: { Image(nsImage:stage.dot) }.tag(option)
                    }
                }
            }.pickerStyle(.inline).labelsHidden()
        } label: {
            Label(filter.stage?.title ?? "状态",systemImage:"line.3.horizontal.decrease.circle")
        }.fixedSize().accessibilityLabel("按状态筛选")
    }

    private var shortcutFilter:Binding<SectionFilter?> {
        Binding(get:{ SectionFilter.shortcuts.contains(filter) ? filter : nil },set:{ if let value = $0 { filter = value } })
    }

    var body: some View {
        let list = InboxList(items:desk.book.items,range:byTask ? .all : range,filter:filter,query:query,now:now)
        let active = desk.book.items.first { $0.id == desk.selection && $0.deletedAt == nil }
        GeometryReader { size in
            let width = min(size.size.width,InboxWindow.standardWidth)
            // 详情覆盖首页，保留三列各自的原生滚动位置。
            Group {
                VStack(alignment:.leading,spacing:16) {
                    HStack(spacing:16) {
                        Text("收件箱").font(.title2.bold())
                        InboxSearch(text:$query,focused:$searchFocused)
                            .frame(width:centimeter * (searchFocused || !query.isEmpty ? 3 : 1),height:24)
                            .animation(reduced ? nil : .easeInOut(duration:0.18),value:searchFocused || !query.isEmpty)
                            .onAppear { measure(NSScreen.main) }
                            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didChangeScreenNotification)) {
                                if let window = $0.object as? InboxWindow { measure(window.screen) }
                            }
                        statusFilter
                        Spacer()
                        if desk.refreshing { ProgressView().controlSize(.small).help("正在更新项目与会话") }
                        actions
                    }
                    HStack(spacing:16) {
                        Picker("任务状态",selection:shortcutFilter) {
                            ForEach(SectionFilter.shortcuts,id:\.self) { option in
                                Text("\(option.rawValue) \(list.count(option))").tag(Optional(option))
                            }
                        }.labelsHidden().pickerStyle(.segmented).fixedSize()
                        .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("inboxPage")) } action: { frame in
                            starOrigin = CGPoint(x:frame.maxX-frame.width/8,y:frame.midY)
                        }
                        .keyframeAnimator(initialValue:CGFloat.zero,trigger:burst?.id) { view,x in
                            view.offset(x:x)
                        } keyframes: { _ in
                            LinearKeyframe(burst == nil ? 0 : -2,duration:0.04)
                            LinearKeyframe(burst == nil ? 0 : 2,duration:0.05)
                            LinearKeyframe(burst == nil ? 0 : -1,duration:0.04)
                            LinearKeyframe(0,duration:0.05)
                        }
                        Picker("收件箱视图",selection:Binding(get:{ byTask },set:{ value in
                            desk.update { $0.byTask = value }
                        })) {
                            Text("事件").tag(true)
                            Text("日期").tag(false)
                        }.labelsHidden().pickerStyle(.segmented).frame(width:104)
                        Spacer()
                        if !byTask {
                            if filter == .pending || filter == .done {
                                Label("全部日期",systemImage:"calendar").foregroundStyle(.secondary)
                            } else {
                                dateControls.fixedSize()
                            }
                        }
                    }.frame(height:24)
                    Divider()
                    if list.items.isEmpty {
                        empty
                    } else {
                        HStack(alignment:.top,spacing:0) {
                            ForEach(Kind.allCases,id:\.self) { kind in
                                let columnWidth = BoardDrag.column(kind,size:CGSize(width:width-48,height:0)).width
                                column(kind,list:list,selected:nil)
                                    .padding(.leading,16)
                                    .frame(width:columnWidth)
                                    .background(motion.drag?.target == kind ? Color.accentColor.opacity(0.07) : .clear,in:RoundedRectangle(cornerRadius:8))
                                    .overlay(alignment:.trailing) {
                                        if kind != .thought { Color(nsColor:.separatorColor).frame(width:1) }
                                    }
                            }
                        }
                        .coordinateSpace(name:"inboxBoard")
                        .onPreferenceChange(BoardFrames.self) { motion.frames = $0 }
                        .onGeometryChange(for:CGSize.self) { $0.size } action: { motion.size = $0 }
                        .overlay {
                            if let drag = motion.drag, let lifted = motion.lifted {
                                DragPreview(drag:drag,content:lifted)
                                    .opacity(motion.hover == nil ? 1 : 0)
                                    .animation(.easeOut(duration:0.10),value:motion.hover != nil)
                                ZStack {
                                    if let hover = motion.hover {
                                        let title = drag.batch.tasks.first { $0.id == drag.child }?.heading ?? drag.batch.heading
                                        MergeRing(hover:hover,title:title,boardWidth:motion.size.width)
                                            .transition(.opacity)
                                    }
                                }.animation(.easeOut(duration:0.10),value:motion.hover?.target)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }.padding(.horizontal,24).padding(.vertical,16)
                    .frame(width:width).frame(maxWidth:.infinity)
            }
            .opacity(active == nil ? 1 : 0)
            .disabled(active != nil)
            .allowsHitTesting(active == nil)
            .accessibilityHidden(active != nil)
            if let active {
                HStack(spacing:0) {
                    VStack(spacing:16) {
                        HStack {
                            Button { desk.selection = nil } label: {
                                Label("返回",systemImage:"chevron.left")
                            }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                            Spacer()
                            actions
                        }.padding(.trailing,16)
                        column(active.category,list:list,selected:active)
                    }
                    .padding([.vertical,.leading],16).frame(width:width * 6/16)
                    .background(Color(nsColor:.windowBackgroundColor))
                    .overlay(alignment:.trailing) { Divider() }
                    Detail(desk:desk,item:active).id(active.id).frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
        }
        .coordinateSpace(name:"inboxPage")
        .overlay {
            if let burst {
                CompletionStars(burst:burst)
                    .allowsHitTesting(false).accessibilityHidden(true)
                    .task(id:burst.id) {
                        try? await Task.sleep(for:.seconds(StarBurst.duration))
                        if self.burst?.id == burst.id { self.burst = nil }
                    }
            }
        }
        .onChange(of:query) { searchFolds.removeAll() }
        .onChange(of:filter) {
            searchFolds.removeAll()
            burst = nil
            guard filter == .done else { return }
            let ids = list.unseen
            guard !ids.isEmpty,desk.update({ $0.markSeen(ids) }),!reduced else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
            burst = StarBurst(origin:starOrigin)
        }
        .onChange(of:desk.selection) { burst = nil }
        .environmentObject(motion)
        .safeAreaInset(edge:.bottom,spacing:0) {
            Text("everything in order,everything in motion。")
                .font(.system(size:10)).tracking(0.4).foregroundStyle(.secondary)
                .frame(maxWidth:active == nil ? InboxWindow.standardWidth : .infinity).frame(height:32)
                .overlay(alignment:.leading) {
                    HStack(spacing:16) {
                        SettingsButton(update:desk.updater,desk:desk) { settings = true }
                        Button { trash = true } label: {
                            Label("回收站",systemImage:"trash").foregroundStyle(.secondary)
                        }.buttonStyle(.plain)
                    }.padding(.leading,24)
                }.padding(.bottom,8)
        }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in now = Date() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in now = Date() }
        .sheet(isPresented:$trash) { TrashView(desk:desk) }
        .sheet(isPresented:$settings) { SettingsView(desk:desk) }
        .alert(desk.pendingTrash?.title ?? "",isPresented:Binding(get:{ desk.pendingTrash != nil },set:{ if !$0 { desk.pendingTrash = nil } }),presenting:desk.pendingTrash) { request in
            Button("取消",role:.cancel) {}
            Button("移到回收站",role:.destructive) { desk.moveToTrash(request.ids) }
        } message: { _ in
            Text("移入后可以从回收站恢复。")
        }
        .alert(Product.name,isPresented:Binding(get:{ !desk.error.isEmpty },set:{ if !$0 { desk.error = "" } })) { Button("好") {} } message: { Text(desk.error) }
    }

    private var actions:some View {
        HStack(spacing:8) {
            Button { desk.onQuick() } label: { Label("随手记",systemImage:"square.and.pencil") }
                .keyboardShortcut("n").buttonStyle(.borderedProminent)
        }
    }

    private var folds:Binding<Set<InboxFold>> {
        if !query.clean.isEmpty { return $searchFolds }
        let key = filter.rawValue
        return Binding(get:{ desk.book.folds?[key] ?? [] },set:{ value in
            desk.update { book in
                if book.folds == nil { book.folds = [:] }
                book.folds?[key] = value
            }
        })
    }

    private func column(_ kind:Kind,list:InboxList,selected:Item?) -> some View {
        var days = list.days(for:kind)
        if let selected, !list.items.contains(where:{ $0.id == selected.id }) {
            // 手动改变状态后，详情留在当前事项，返回三栏时仍按原条件筛选。
            days = InboxList(items:[selected]+list.items,range:.all,filter:.all,query:"",now:now).days(for:kind)
        }
        return InboxColumn(desk:desk,kind:kind,days:days,now:now,showAll:filter != .all || !query.clean.isEmpty,byCompletion:filter == .done,byTask:byTask,folds:folds,addSubtask:addSubtask)
            .id(kind)
    }

    private func addSubtask(_ batch:InboxBatch,_ raw:String) -> UUID? {
        guard !raw.clean.isEmpty,let first = batch.tasks.first else { return nil }
        let item = Item(captureID:batch.id,captureDate:first.groupDate,original:raw,text:raw.clean,
                        stage:.inbox,isSubtask:true,kind:first.category,captureTitle:batch.heading)
        let target:SectionFilter = filter.matches(.inbox) ? filter : .pending
        let day = Calendar.current.startOfDay(for:item.groupDate)
        guard desk.update({ book in
            if !batch.isGroup { book.nameGroup(batch.id,batch.heading) }
            book.items.append(item)
            book.folds?[target.rawValue]?.remove(.group(batch.id))
            book.folds?[target.rawValue]?.remove(.day(first.category,day))
        }) else { return nil }
        if !query.clean.isEmpty {
            searchFolds.remove(.group(batch.id))
            searchFolds.remove(.day(first.category,day))
            if InboxList(items:[item],range:.all,filter:.all,query:query,now:now).items.isEmpty { query = "" }
        }
        filter = target
        return item.id
    }

    private var empty:some View {
        VStack(spacing:16) {
            Image(systemName:query.isEmpty ? "tray" : "magnifyingglass").font(.system(size:36,weight:.light)).foregroundStyle(.secondary)
            Text(emptyTitle).font(.title3.weight(.medium))
            if !desk.book.items.contains(where:{ $0.deletedAt == nil }) {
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
        case .done: return "暂无已完成任务"
        case .paused,.working: return "没有符合状态的任务"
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

private struct SettingsButton:View {
    @ObservedObject var update:AppUpdate
    let desk:Desk
    let open:() -> Void

    var body:some View {
        Button(action:open) {
            Label("设置",systemImage:"gearshape").foregroundStyle(.secondary)
        }.buttonStyle(.plain).disabled(update.installing)
        if let release = update.available {
            if update.installing {
                HStack(spacing:8) {
                    ProgressView(value:update.progress?.fraction).progressViewStyle(.circular).controlSize(.small)
                    if let fraction = update.progress?.fraction {
                        Text(fraction,format:.percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                }.help(update.message).accessibilityLabel("正在更新 EDWIN")
            } else {
                Button { update.install(desk) } label: {
                    Image(systemName:"arrow.down.circle.fill").font(.system(size:18))
                        .foregroundStyle(Color.accentColor).frame(width:24,height:24).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(update.busy)
                    .help("下载并安装 EDWIN " + release.tag_name + "，完成后自动重启")
                    .accessibilityLabel("下载并安装更新")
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
    let byCompletion:Bool
    let byTask:Bool
    @Binding var folds:Set<InboxFold>
    let addSubtask:(InboxBatch,String) -> UUID?
    @State private var adding:UUID?
    @State private var newText = ""
    @State private var draftID = UUID()
    @FocusState private var focusedInput:Bool
    @State private var added:UUID?
    private var foldDone:Bool { kind == .task && !showAll }
    @EnvironmentObject private var motion:BoardMotion
    @State private var renamingGroup:UUID?
    @FocusState private var groupFocused:Bool
    @State private var groupDraft = ""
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
        let sections = ColumnSections(days:days,foldDone:foldDone)
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:8) {
                Image(systemName:symbol).foregroundStyle(Color.accentColor).frame(width:16)
                Text(kind.rawValue).font(.headline)
                Text("\(days.reduce(0) { $0 + $1.count })").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
            }.frame(height:24).padding(.trailing,16)
            if days.isEmpty {
                Text("暂无" + kind.rawValue).font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity).padding(.top,32).padding(.trailing,16)
                Spacer()
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:16) {
                            if !sections.pinned.isEmpty {
                                VStack(alignment:.leading,spacing:8) {
                                    Text("置顶").font(.system(size:15,weight:.bold)).frame(height:24)
                                    ForEach(sections.pinned) { batch in
                                        batchView(batch).id(batch.id)
                                    }
                                }.id("pinned")
                            }
                            if byTask {
                                ForEach(sections.days.flatMap(\.batches)) { batch in
                                    batchView(batch).id(batch.id)
                                }
                            } else {
                                ForEach(sections.days) { day in
                                    VStack(alignment:.leading,spacing:8) {
                                        dayHeader(day)
                                        if !folds.contains(.day(kind,day.id)) {
                                            ForEach(day.batches) { batch in
                                                batchView(batch).id(batch.id)
                                            }
                                        }
                                    }
                                }
                            }
                            if !sections.finished.isEmpty {
                                VStack(alignment:.leading,spacing:8) {
                                    Divider()
                                    Text("已完成").font(.headline).foregroundStyle(.secondary).frame(height:24)
                                    ForEach(sections.finished) { batch in
                                        batchView(batch).id(batch.id)
                                    }
                                }
                            }
                        }.padding(.trailing,16)
                    }
                    .onChange(of:adding) {
                        if adding != nil { reader.scrollTo("subtaskInput") }
                    }
                    .onChange(of:added) {
                        if let added { reader.scrollTo(added) }
                    }
                    .onChange(of:sections.pinned.first?.tasks.first?.pinnedAt) { previous,current in
                        if let current, current > (previous ?? .distantPast) {
                            reader.scrollTo("pinned",anchor:.top)
                        }
                    }
                    .onChange(of:motion.landing) {
                        guard let id = motion.landing,
                              let day = days.first(where:{ $0.batches.contains { $0.id == id } }) else { return }
                        if !byTask && folds.contains(.day(kind,day.id)) { folds.remove(.day(kind,day.id)) }
                        if folds.contains(.group(id)) { folds.remove(.group(id)) }
                        DispatchQueue.main.async { reader.scrollTo(id) }
                    }
                }
            }
        }
        .onChange(of:adding != nil && !newText.isEmpty) { _,hasDraft in
            if hasDraft { desk.subtaskDrafts.insert(draftID) }
            else { desk.subtaskDrafts.remove(draftID) }
        }
        .onDisappear { desk.subtaskDrafts.remove(draftID) }
    }

    private func dayHeader(_ day:InboxDay) -> some View {
        let calendar = Calendar.current
        let date = calendar.isDate(day.id,equalTo:now,toGranularity:.year)
            ? day.id.formatted(.dateTime.month().day()) : day.id.formatted(.dateTime.year().month().day())
        let title = calendar.isDate(day.id,inSameDayAs:now) ? "今天 · " + date :
            (calendar.isDateInYesterday(day.id) ? "昨天 · " + date : date)
        let key = InboxFold.day(kind,day.id)
        let folded = folds.contains(key)
        return Button {
            folds.formSymmetricDifference([key])
        } label: {
            HStack(spacing:8) {
                Text(title).font(.system(size:15,weight:.bold))
                Spacer()
                Text("\(day.count) 项").foregroundStyle(.secondary).font(.caption)
                Image(systemName:folded ? "chevron.right" : "chevron.down")
                    .font(.caption.bold()).foregroundStyle(.secondary).frame(width:8)
            }.frame(minHeight:24).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(folded ? "已收起" : "已展开")
    }

    private func batchView(_ batch:InboxBatch) -> some View {
        let completed = foldDone ? batch.completed : []
        let remaining = foldDone ? batch.remaining : batch.tasks
        let done = remaining.isEmpty
        let key = done ? InboxFold.finished(batch.id) : .group(batch.id)
        let open = done ? folds.contains(key) : !folds.contains(key)
        let block = VStack(alignment:.leading,spacing:8) {
            if batch.showsHeader {
                groupHeader(batch,open:open,key:key)
                if adding == batch.id {
                    subtaskInput(batch).padding(.leading,16).id("subtaskInput")
                }
                if open {
                    VStack(spacing:8) {
                        ForEach(done ? completed : remaining) { item in childCard(item,batch:batch).id(item.id) }
                        if !done && !completed.isEmpty { disclosure(batch,items:completed,whole:false) }
                    }.padding(.leading,16)
                }
            } else if remaining.isEmpty {
                disclosure(batch,items:completed,whole:true)
            } else if let item = remaining.first {
                card(item,heading:batch.heading,standalone:batch)
            }
            if !batch.showsHeader && adding == batch.id {
                subtaskInput(batch).padding(.leading,16).id("subtaskInput")
            }
        }
        .background(alignment:.leading) {
            if batch.showsHeader && open {
                Color.secondary.opacity(0.35).frame(width:1).frame(width:8).padding(.top,16)
            }
        }
        return MovableBatch(batch:batch,kind:kind,desk:desk,editing:renaming != nil || adding != nil || renamingGroup != nil,content:block,
                            liftChild:{ AnyView(card($0,heading:$0.heading)) })
        .contextMenu {
            if batch.showsHeader {
                addButton(batch)
                Button("重命名") { editGroup(batch) }
            }
            Button("复制原文") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(batch.original,forType:.string)
            }
            if batch.showsHeader {
                Divider()
                Button("删除",role:.destructive) { desk.requestGroupTrash(batch) }
            }
        }
    }

    private func groupHeader(_ batch:InboxBatch,open:Bool,key:InboxFold) -> some View {
        let toggle = { folds.formSymmetricDifference([key]) }
        return GeometryReader { geo in
            HStack(spacing:8) {
                Circle().fill(.secondary).frame(width:8,height:8)
                HStack(spacing:8) {
                    if renamingGroup == batch.id {
                        TextField("主任务标题",text:$groupDraft)
                            .textFieldStyle(.plain).focused($groupFocused)
                            .onAppear { groupFocused = true }
                            .onSubmit { saveGroup(batch.id) }
                            .onExitCommand { renamingGroup = nil }
                            .onChange(of:groupFocused) { if !groupFocused { saveGroup(batch.id) } }
                        Button { saveGroup(batch.id) } label: {
                            Image(systemName:"checkmark").frame(width:24,height:24).contentShape(Rectangle())
                        }.accessibilityLabel("保存标题")
                    } else {
                        Button(action:toggle) {
                            fadingLine(batch.heading,width:16)
                                .frame(maxWidth:.infinity,minHeight:32,alignment:.leading)
                                .contentShape(Rectangle())
                        }.help(batch.heading).accessibilityLabel(batch.heading).accessibilityValue(open ? "已展开" : "已收起")
                        Button { editGroup(batch) } label: {
                            Image(systemName:"pencil").foregroundStyle(.secondary)
                                .frame(width:24,height:24).contentShape(Rectangle())
                        }.help("重命名").accessibilityLabel("重命名")
                    }
                }
                .font(.headline).padding(.leading,16).padding(.trailing,8)
                .frame(width:(geo.size.width-16)*2/3,height:32)
                .background(Color.primary.opacity(0.08).gradient,in:Capsule())
                .background(Color(nsColor:.windowBackgroundColor),in:Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false))
                Spacer(minLength:0)
                Button(action:toggle) {
                    HStack(spacing:8) {
                        Text("\(batch.tasks.count) 项").font(.caption)
                        Image(systemName:open ? "chevron.down" : "chevron.right")
                            .font(.caption.bold()).frame(width:8)
                    }.foregroundStyle(.secondary).fixedSize().frame(height:32).contentShape(Rectangle())
                }.accessibilityLabel(open ? "收起子任务" : "展开子任务")
            }.buttonStyle(.plain)
        }.frame(height:32)
    }

    private func editGroup(_ batch:InboxBatch) {
        groupDraft = batch.heading
        renamingGroup = batch.id
    }

    private func saveGroup(_ id:UUID) {
        guard renamingGroup == id else { return }
        renamingGroup = nil
        if !groupDraft.clean.isEmpty { desk.update { $0.nameGroup(id,groupDraft) } }
    }

    private func addButton(_ batch:InboxBatch) -> some View {
        Button("新增子任务") {
            if adding != batch.id { newText = "" }
            adding = batch.id
            focusedInput = true
        }.disabled(batch.tasks.contains { $0.stage == .sorting })
    }

    private func subtaskInput(_ batch:InboxBatch) -> some View {
        func save() {
            guard let id = addSubtask(batch,newText) else { focusedInput = true; return }
            adding = nil
            added = id
        }
        return HStack(spacing:8) {
            TextField("新增子任务",text:$newText)
                .textFieldStyle(.roundedBorder).focused($focusedInput)
                .onAppear { focusedInput = true }
                .onSubmit(save).onExitCommand { adding = nil }
            Button { adding = nil } label: { Image(systemName:"xmark").frame(width:24,height:24).contentShape(Rectangle()) }
                .accessibilityLabel("取消")
            Button(action:save) { Image(systemName:"checkmark").frame(width:24,height:24).contentShape(Rectangle()) }
                .accessibilityLabel("保存子任务").disabled(newText.clean.isEmpty)
        }.buttonStyle(.plain).frame(height:32)
    }

    @ViewBuilder private func disclosure(_ batch:InboxBatch,items:[Item],whole:Bool) -> some View {
        let key = whole ? InboxFold.finished(batch.id) : .completedChildren(batch.id)
        let open = folds.contains(key)
        Button {
            folds.formSymmetricDifference([key])
        } label: {
            HStack(spacing:8) {
                Image(systemName:"checkmark.circle").foregroundStyle(Color(nsColor:Stage.done.color)).frame(width:16)
                Text(whole ? batch.heading : "已完成 \(items.count) 项").lineLimit(1)
                Spacer(minLength:0)
                if whole && items.count > 1 { Text("\(items.count) 项").font(.caption) }
                Image(systemName:open ? "chevron.down" : "chevron.right").font(.caption.bold()).frame(width:8)
            }.font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal,8).frame(height:32).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(open ? "已展开" : "已收起")
        if open {
            ForEach(items) { item in
                if whole { card(item,heading:batch.heading,standalone:batch) }
                else { childCard(item,batch:batch) }
            }
        }
    }

    private func childCard(_ item:Item,batch:InboxBatch) -> some View {
        card(item,heading:item.heading)
            .followingCard(motion.offset(for:MergeTarget(id:batch.id,kind:kind,child:item.id)))
            .background(BoardFrames.region(batch.id,kind:kind,child:item.id))
            .opacity(motion.drag?.child == item.id ? 0 : 1)
            .contextMenu {
                Button("复制原文") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.original,forType:.string)
                }
            }
    }

    private func card(_ item:Item,heading:String,standalone:InboxBatch? = nil) -> some View {
        let active = item.id == desk.selection
        return HStack(alignment:.top,spacing:8) {
            if renaming == item.id {
                cardContent(item,heading:heading,editing:true)
            } else {
                Button { desk.selection = item.id } label: {
                    cardContent(item,heading:heading,editing:false)
                }.buttonStyle(.plain)
            }
            Menu {
                if let standalone { addButton(standalone) }
                Button(item.pinnedAt == nil ? "置顶" : "取消置顶") {
                    desk.edit(item.id) { $0.pinnedAt = $0.pinnedAt == nil ? Date() : nil }
                }
                Menu("分类") {
                    Picker("分类",selection:Binding(get:{ item.category },set:{ kind in
                        desk.edit(item.id) { $0.kind = kind }
                    })) {
                        ForEach(Kind.allCases,id:\.self) { type in Text(type.rawValue).tag(type) }
                    }.pickerStyle(.inline).labelsHidden()
                }
                Button("重命名") {
                    draft = heading
                    renaming = item.id
                }
                Divider()
                Menu("状态") {
                    StageOptions(stage:Binding(get:{ item.stage },set:{ value in
                        desk.edit(item.id) { $0.stage = value }
                    }))
                }.disabled(item.stage == .sorting)
                Divider()
                Button("移到回收站",role:.destructive) { desk.requestTrash(item) }
            } label: {
                Image(systemName:"ellipsis").frame(width:24,height:24).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(.secondary)
                .help("更多操作").accessibilityLabel("更多操作").accessibilityValue(item.category.rawValue)
        }
        .frame(height:72).padding(.trailing,16)
        .padding(.leading,24)
        .background(active ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045),in:Capsule())
        .background(Color(nsColor:.windowBackgroundColor),in:Capsule())
    }

    private func fadingLine(_ text:String,width:CGFloat) -> some View {
        ViewThatFits(in:.horizontal) {
            Text(text).fixedSize()
            GeometryReader { area in
                Text(text).fixedSize()
                    .frame(width:area.size.width,height:area.size.height,alignment:.leading)
                    .clipped()
                    .mask {
                        HStack(spacing:0) {
                            Color.black
                            LinearGradient(colors:[.black,.clear],startPoint:.leading,endPoint:.trailing).frame(width:width)
                        }
                    }
            }
        }.lineLimit(1)
    }

    private func cardContent(_ item:Item,heading:String,editing:Bool) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                if item.pinnedAt != nil {
                    Image(systemName:"pin.fill").font(.caption).foregroundStyle(Color.accentColor).accessibilityLabel("已置顶")
                }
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
                    Text(heading).lineLimit(1).help(heading)
                }
            }.font(.system(size:16,weight:.semibold))
            if !item.text.clean.isEmpty && item.text.clean.trimmingCharacters(in:.punctuationCharacters) != heading.trimmingCharacters(in:.punctuationCharacters) {
                Spacer(minLength:0)
                let preview = item.text.clean.split(whereSeparator: \.isNewline).joined(separator:" ")
                fadingLine(preview,width:12)
                    .font(.system(size:NSFont.preferredFont(forTextStyle:.callout).pointSize-1))
                    .foregroundStyle(Color.primary.opacity(0.56))
                    .frame(height:16).padding(.trailing,3)
            }
            Spacer(minLength:0)
            HStack(spacing:8) {
                let date = byCompletion ? item.completedAt ?? item.date : item.date
                Text(date,format:!byTask && item.pinnedAt == nil ? .dateTime.hour().minute() : .dateTime.month().day().hour().minute())
                if !item.linkedPath.isEmpty { Text(item.linkedPath.basename).lineLimit(1) }
                Spacer(minLength:0)
                if item.dispatching { ProgressView().controlSize(.mini) }
                Text(item.stage.title).fixedSize()
                    .foregroundStyle(Color(nsColor:item.stage.color))
            }.font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).frame(height:56).contentShape(Rectangle())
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
    var bottomInset: CGFloat = 0
    var body: some View {
        TextEditor(text:$text).font(.body).scrollContentBackground(.hidden)
            .padding(8).frame(height:height).padding(.bottom,bottomInset)
            .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary)).accessibilityLabel(label)
    }
}

private struct ExecutionProgress: View {
    let start:Date
    let stage:Delivery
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
    @State private var preview = false
    @State private var selectedComments:Set<UUID> = []
    @State private var draft = ""

    private func field<T>(_ key: WritableKeyPath<Item,T>) -> Binding<T> {
        Binding(get:{
            let current = desk.book.items.first { $0.id == item.id } ?? item
            return current[keyPath:key]
        },set:{ value in desk.edit(item.id) { $0[keyPath:key] = value } })
    }

    var sessions: [Session] { desk.catalog.options(item) }
    var selected: Session? { sessions.first { $0.id == item.thread } }
    var ready: Bool {
        guard item.projectEnabled && !item.busy && !item.text.clean.isEmpty else { return false }
        if item.target.copyOnly { return true }
        if item.target == .orca { return selected != nil }
        return !item.path.isEmpty && (item.thread.isEmpty || selected != nil)
    }
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        if item.stage == .sorting {
                            Text("整理中").font(.headline)
                        } else {
                            Menu {
                                StageOptions(stage:field(\.stage))
                            } label: {
                                Text(item.stage.title).font(.title2.bold()).foregroundStyle(Color(nsColor:item.stage.color))
                            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("任务状态，" + item.stage.title)
                        }
                        if item.busy { ProgressView().controlSize(.small) }
                        if item.projectEnabled, item.target == .codex, let url = CodexSession.link(item.thread) {
                            sessionButton(url)
                        }
                        Spacer()
                        Text(item.date,format:.dateTime.month().day().hour().minute()).foregroundStyle(.secondary)
                    }
                    if item.projectEnabled, item.dispatching, item.target == .codex, let entry = item.history.last {
                        ExecutionProgress(start:entry.date,stage:entry.state,activity:desk.activities[item.id])
                    }
                    if item.projectEnabled && item.offline { Text("在线整理未返回，已按换行和分号拆分。").foregroundStyle(.secondary) }
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Text(item.category.rawValue).font(.headline)
                            Spacer()
                            Picker("优先级",selection:field(\.priority)) {
                                ForEach(Priority.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                            }.fixedSize()
                        }
                        Editor(text:field(\.text),label:"任务内容",bottomInset:24)
                            .overlay(alignment:.bottomTrailing) {
                                Toggle("关联项目",isOn:field(\.projectEnabled))
                                    .toggleStyle(.switch).controlSize(.small).fixedSize()
                                    .scaleEffect(0.8,anchor:.bottomTrailing)
                                    .padding([.trailing,.bottom],8)
                                    .disabled(item.busy)
                                    .onChange(of:item.projectEnabled) {
                                        if !item.projectEnabled { selectedComments.removeAll() }
                                    }
                            }
                    }.disabled(item.stage == .sorting)
                    if item.projectEnabled { routing.disabled(item.busy) }
                    Divider()
                    comments.disabled(item.stage == .sorting)
                    if item.projectEnabled, let last = item.history.last {
                        Divider()
                        if !last.result.isEmpty {
                            Text(last.state == .review ? "最新结果" : "处理记录").font(.headline)
                            ResultText(entry:last)
                        }
                        DisclosureGroup("交接记录（\(item.history.count)）") {
                            ForEach(item.history.reversed()) { entry in
                                VStack(alignment:.leading,spacing:8) {
                                    Divider()
                                    Text("\(entry.target.rawValue) · \(entry.state.title)").bold()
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
            if item.projectEnabled || item.stage != .done {
                Divider()
                HStack(spacing:8) {
                    if item.projectEnabled && !selectedComments.isEmpty {
                        Text("已选 \(selectedComments.count) 条批注").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if item.stage != .done {
                        Button("标为完成") { desk.edit(item.id) { $0.stage = .done } }
                            .disabled(item.stage == .sorting)
                    }
                    if item.projectEnabled {
                        Button(item.target.copyOnly ? "预览交接内容" : "预览发送") { preview = true }
                            .buttonStyle(.borderedProminent).disabled(!ready)
                    }
                }.controlSize(.large).padding(.horizontal,24).padding(.vertical,16)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if item.projectEnabled {
                Button("刷新项目与会话") { desk.refresh() }.disabled(desk.refreshing)
                Divider()
            }
            Button("移到回收站",role:.destructive) { desk.requestTrash(item) }
        }
        .sheet(isPresented:$preview,onDismiss:{ selectedComments.removeAll() }) {
            PreviewView(desk:desk,item:item,session:selected,bodyText:desk.book.prompt(item,selected:selectedComments))
        }
    }

    private var comments:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("批注").font(.headline)
            ForEach(item.comments ?? []) { comment in
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text(comment.date,format:.dateTime.month().day().hour().minute())
                            .foregroundStyle(.secondary)
                        Spacer()
                        if item.projectEnabled {
                            Toggle("带入预览",isOn:Binding(get:{ selectedComments.contains(comment.id) },set:{ checked in
                                if checked { selectedComments.insert(comment.id) }
                                else { selectedComments.remove(comment.id) }
                            })).toggleStyle(.checkbox)
                        }
                    }.font(.caption)
                    Text(comment.text).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                }.padding(.vertical,8)
            }
            HStack(alignment:.bottom,spacing:8) {
                Editor(text:$draft,height:64,label:"批注内容")
                    .onChange(of:draft) { _,text in desk.hasCommentDraft = !text.isEmpty }
                    .onDisappear { desk.hasCommentDraft = false }
                Button("添加批注") {
                    let comment = Comment(text:draft.clean)
                    if desk.edit(item.id,{ $0.comments = ($0.comments ?? []) + [comment] }) {
                        draft = ""
                    }
                }.disabled(draft.clean.isEmpty)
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
                    ProjectPicker(book:desk.book,path:Binding(get:{ item.path },set:{ path in
                        let project = desk.book.projects[path]
                        desk.edit(item.id) { $0.select(path,project:project) }
                    }))
                    Button { desk.chooseFolder(item.id) } label:{ Image(systemName:"folder.badge.plus") }.help("选择项目目录").accessibilityLabel("选择项目目录")
                }
            }
            GridRow {
                Text("接收方")
                Picker("接收方",selection:Binding(get:{ item.target },set:{ value in
                    desk.edit(item.id) { $0.target = value; $0.thread = "" }
                })) {
                    ForEach(Destination.allCases,id:\.self) { target in
                        Text((target == .deepSeek ? "DSH · DeepSeek Harness" : target.rawValue) + (target.copyOnly ? "（手动转发）" : "")).tag(target)
                    }
                }.labelsHidden()
            }
            if item.target.usesSessions {
                GridRow {
                    Text("会话")
                    if item.target == .codex && item.dispatching {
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
