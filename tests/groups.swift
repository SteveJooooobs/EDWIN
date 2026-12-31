import SwiftUI

@main
struct LayoutCheck {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let storage = try Storage(directory:folder)
        var book = Notebook()
        let single = book.capture("明天确认时间")!
        book.arrange(single,parts:[],captureTitle:"确认时间")
        let group = book.capture("整理需求；核对交付")!
        book.arrange(group,parts:[],captureTitle:"EDWIN智能体计划")
        let sibling = book.items[1].id
        let other = book.capture("整理灵感；补充草图")!
        book.arrange(other,parts:[])
        book.moveBatch(other,to:.thought)
        for i in book.items.indices where book.items[i].captureID == other {
            book.items[i].captureTitle = "这是一个很长的想法标题，应该在气泡末尾逐渐淡出"
        }
        try storage.save(book)
        var desk = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        func openWindow() -> InboxWindow {
            let window = InboxWindow(contentRect:NSRect(x:0,y:0,width:1056,height:704),
                                     styleMask:[.titled,.resizable],backing:.buffered,defer:false)
            window.contentView = NSHostingView(rootView:Inbox(desk:desk,shortcuts:desk.shortcuts).background(Color(nsColor:.windowBackgroundColor)))
            window.center()
            app.activate()
            window.makeKeyAndOrderFront(nil)
            return window
        }
        var window = openWindow()
        var view:NSView { window.contentView! }
        defer { window.orderOut(nil) }
        func settle(_ time:Double = 0.2) {
            let end = Date().addingTimeInterval(time)
            while let event = app.nextEvent(matching:.any,until:end,inMode:.default,dequeue:true) {
                app.sendEvent(event)
                if Date() >= end { break }
            }
        }
        func check(_ ok:Bool,_ message:String) {
            print(ok ? "通过" : "失败",message)
            if !ok { exit(1) }
        }
        func snapshot(_ name:String) throws {
            let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/" + name + ".png"))
        }
        func event(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) -> NSEvent {
            let point = CGPoint(x:x,y:view.bounds.height-y)
            return NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        func mouse(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) {
            window.sendEvent(event(type,x,y))
            settle(0.025)
        }
        func click(_ x:CGFloat,_ y:CGFloat) {
            mouse(.leftMouseDown,x,y)
            mouse(.leftMouseUp,x,y)
            settle()
        }
        func reopen() throws {
            let previous = window
            desk = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
            window = openWindow()
            previous.orderOut(nil)
            settle(0.35)
        }
        func scrolls(_ node:NSView) -> [NSScrollView] {
            if let scroll = node as? NSScrollView { return [scroll] }
            return node.subviews.flatMap { scrolls($0) }
        }
        func editors(_ node:NSView) -> [NSTextView] {
            if let field = node as? NSTextView,field.isEditable { return [field] }
            return node.subviews.flatMap { editors($0) }
        }
        func key(_ code:UInt16,_ chars:String) {
            let press = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:window.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
            app.sendEvent(press)
            settle()
        }
        func menu(_ title:String,_ x:CGFloat,_ y:CGFloat,right:Bool = false) {
            let center = NotificationCenter.default
            let observer = center.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main) { event in
                guard let menu = event.object as? NSMenu else { return }
                DispatchQueue.main.async {
                    let index = menu.indexOfItem(withTitle:title)
                    menu.cancelTracking()
                    if index >= 0 { menu.performActionForItem(at:index) }
                }
            }
            if right {
                mouse(.rightMouseDown,x,y)
                mouse(.rightMouseUp,x,y)
                settle()
            } else { click(x,y) }
            center.removeObserver(observer)
        }
        if CommandLine.arguments.contains("--controls") {
            desk.edit(single) { $0.stage = .working }
            desk.edit(sibling) { $0.stage = .paused }
            settle(0.45)
            func search(_ v:NSView) -> NSSearchField? {
                if let field = v as? NSSearchField { return field }
                return v.subviews.lazy.compactMap { search($0) }.first
            }
            try snapshot("controlsStart")
            guard let field = search(view) else { print("失败 没有原生搜索框");exit(1) }
            let short = field.bounds.width
            check(short < 80 && field.currentEditor() == nil,"搜索默认短版且不抢焦点")
            func focusSearch() {
                let rect = field.convert(field.bounds,to:nil)
                let x = rect.midX,y = view.bounds.height-rect.midY
                app.postEvent(event(.leftMouseUp,x,y),atStart:true)
                window.sendEvent(event(.leftMouseDown,x,y))
                settle(0.4)
            }
            focusSearch()
            check(abs(field.bounds.width-3*short) < 3 && field.currentEditor() != nil,"点击搜索框展开为三倍并获得焦点")
            click(700,28)
            settle(0.3)
            check(field.currentEditor() == nil && abs(field.bounds.width-short) < 2,"未输入就点击外面也能收起")
            focusSearch()
            let editor = field.currentEditor() as! NSTextView
            editor.insertText("确认",replacementRange:NSRange(location:NSNotFound,length:0))
            settle()
            try snapshot("controlsExpanded")
            click(700,28)
            check(field.currentEditor() == nil && field.stringValue == "确认" && field.bounds.width > short*2,"有内容时点击外部保留宽度并退出编辑")
            key(0,"a")
            check(field.stringValue == "确认","失焦后不接收按键")
            focusSearch()
            field.currentEditor()?.selectAll(nil)
            key(51,"\u{7F}")
            click(700,28)
            settle(0.35)
            check(field.stringValue.isEmpty && abs(field.bounds.width-short) < 2,"空内容失焦后缩回")
            let box = field.convert(field.bounds,to:nil)
            menu("处理中",box.maxX+44,28)
            try snapshot("controlsFilter")
            click(120,224)
            check(desk.selection == single,"按处理中筛选后只显示符合状态的任务")
            desk.selection = nil
            settle()
            click(48,68)
            click(120,260)
            check(desk.selection == group,"从处理中切回全部快捷标签")
            desk.selection = nil
            settle()
            menu("搁置",box.maxX+44,28)
            click(120,260)
            check(desk.selection == sibling,"搁置筛选显示对应子任务")
            desk.selection = nil
            settle()
            menu("全部状态",box.maxX+44,28)
            menu("重命名",120,202,right:true)
            check((window.firstResponder as? NSTextView)?.isFieldEditor == true,"主任务右键重命名")
            key(53,"\u{1b}")
            menu("删除",120,202,right:true)
            check(window.attachedSheet != nil && desk.book.trash.isEmpty,"主任务右键删除先确认")
            func answer(_ title:String) {
                func buttons(_ view:NSView) -> [NSButton] {
                    if let button = view as? NSButton { return [button] }
                    return view.subviews.flatMap { buttons($0) }
                }
                guard let panel = window.attachedSheet,let content = panel.contentView,
                      let button = buttons(content).first(where:{ $0.title == title }) else { print("没有确认按钮",title);exit(1) }
                button.performClick(nil)
                settle(0.4)
            }
            answer("取消")
            check(desk.book.trash.isEmpty && window.attachedSheet == nil,"取消整组删除")
            menu("搁置",box.maxX+44,28)
            menu("删除",120,202,right:true)
            check(desk.pendingTrash?.ids == [group,sibling],"筛选后仍提示整组范围")
            answer("移到回收站")
            let saved = try storage.load()
            check(Set(saved.trash.map(\.id)) == [group,sibling],"仅目标组全部移入回收站")
            desk.restore(group)
            desk.restore(sibling)
            settle()
            desk.updater.available = Release(tag_name:"v0.3.1",assets:[],body:nil)
            desk.hasQuickDraft = { true }
            settle()
            try snapshot("controlsUpdate")
            click(102,680)
            check(desk.error.contains("草稿"),"设置旁直接进入更新，草稿未保存时停止并提示")
            return
        }
        if CommandLine.arguments.contains("--board") {
            settle(0.35)
            let center = NotificationCenter.default
            let observer = center.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main) { event in
                guard let menu = event.object as? NSMenu else { return }
                DispatchQueue.main.async {
                    let stages = menu.item(withTitle:"状态")?.submenu
                    stages?.update()
                    menu.cancelTracking()
                    if let stages,let i = stages.items.firstIndex(where:{ $0.title == "处理中" }) {
                        stages.performActionForItem(at:i)
                    }
                }
            }
            click(318,402)
            center.removeObserver(observer)
            try snapshot("boardStatus")
            check(desk.book.items.first { $0.id == single }?.stage == .working,"独立任务三点菜单切换处理中")
            desk.edit(single) { $0.comments = [Comment(text:"保留批注")]; $0.stage = .review }
            settle(0.4)
            try snapshot("boardInitial")
            menu("新增子任务",318,402)
            guard let input = window.firstResponder as? NSTextView,input.isFieldEditor else {
                print("失败 独立任务没有新增入口");exit(1)
            }
            input.insertText("确认参会名单",replacementRange:NSRange(location:NSNotFound,length:0))
            key(36,"\r")
            try snapshot("boardPromoted")
            let family = desk.book.items.filter { $0.captureID == single }
            check(family.count == 2 && family.allSatisfy { $0.isSubtask == true && $0.captureTitle == "确认时间" },"独立任务变成主任务")
            check(family[0].comments?.count == 1 && family[0].stage == .review && family[1].stage == .inbox,"原任务状态批注保留，新项独立待办")
            click(232,402)
            guard let title = window.firstResponder as? NSTextView,title.isFieldEditor else {
                print("失败 无法编辑主标题");exit(1)
            }
            title.selectAll(nil)
            title.insertText("会务安排",replacementRange:NSRange(location:NSNotFound,length:0))
            key(36,"\r")
            try reopen()
            check(desk.book.items.filter { $0.captureTitle == "会务安排" }.count == 2 && desk.book.items.first { $0.id == single }?.text == "明天确认时间","改组名持久化且不改正文")
            desk.edit(other) { $0.date = Calendar.current.date(byAdding:.day,value:-30,to:Date())! }
            settle()
            click(362,68)
            try snapshot("boardBlocks")
            check(desk.book.byTask == true,"事件切换为全部日期的任务块")
            try reopen()
            check(desk.book.byTask == true,"重启记住视图")
            click(416,68)
            check(desk.book.byTask == false,"日期切回原日期范围")
            func hover(_ y:CGFloat) {
                mouse(.leftMouseDown,120,402)
                mouse(.leftMouseDragged,120,364)
                mouse(.leftMouseDragged,120,y)
            }
            hover(204)
            settle(0.18)
            mouse(.leftMouseUp,120,204)
            settle(0.45)
            check(desk.book.items.filter { $0.captureID == single }.count == 2,"短暂停留不合并")
            hover(204)
            settle(0.35)
            try snapshot("boardHover")
            settle(0.55)
            try snapshot("boardReady")
            mouse(.leftMouseDragged,120,402)
            mouse(.leftMouseDragged,120,204)
            mouse(.leftMouseUp,120,204)
            settle(0.45)
            check(desk.book.items.filter { $0.captureID == single }.count == 2,"满环移开再回到目标需要重新计时")
            hover(204)
            settle(0.95)
            mouse(.leftMouseUp,120,204)
            settle(0.4)
            try snapshot("boardMerged")
            try reopen()
            let merged = desk.book.items.filter { $0.captureID == group }
            check(merged.count == 4 && Set(merged.compactMap(\.captureTitle)) == ["EDWIN智能体计划"],"主任务拖至另一组，满环松手后按目标标题合并")
            check(merged.first { $0.id == single }?.comments?.count == 1 && merged.first { $0.id == single }?.stage == .review,"合并保留子任务编号、状态和批注")
            desk.edit(other) { $0.date = Date() }
            settle()
            mouse(.leftMouseDown,120,262)
            mouse(.leftMouseDragged,152,262)
            settle(0.25)
            try snapshot("boardTension")
            mouse(.leftMouseDragged,170,262)
            settle(0.32)
            try snapshot("boardChild")
            mouse(.leftMouseDragged,810,204)
            settle(0.95)
            mouse(.leftMouseUp,810,204)
            settle(0.45)
            try snapshot("boardMoved")
            try reopen()
            let source = desk.book.items.filter { $0.captureID == group }
            let moved = desk.book.items.first { $0.id == group }
            check(source.count == 3 && moved?.captureID == other && moved?.category == .thought,"拖首个子任务仅移动该条，原组保留其余三条")
            check(source.contains { $0.id == sibling && $0.category == .task } && desk.book.items.count == 6,"跨栏合并保持其他成员和总数")
            window.setContentSize(NSSize(width:928,height:704))
            settle()
            try snapshot("boardNarrow")
            return
        }
        if CommandLine.arguments.contains("--subtask") {
            settle(0.4)
            click(120,204)
            try snapshot("subtaskHeader")
            menu("新增子任务",120,204,right:true)
            try snapshot("subtaskInput")
            guard let input = window.firstResponder as? NSTextView, input.isFieldEditor else {
                print("失败 加号没有唤起输入框");exit(1)
            }
            key(36,"\r")
            check(desk.book.items.count == book.items.count,"空白不创建")
            let raw = "补充清单；核对样例"
            input.insertText(raw,replacementRange:NSRange(location:NSNotFound,length:0))
            key(36,"\r")
            try snapshot("subtaskAdded")
            let children = desk.book.items.filter { $0.captureID == group }
            check(children.count == 3 && children.last?.original == raw && children.last?.text == raw,"同一主任务只新增一项并保留输入")
            let child = children.last!
            check(child.stage == .inbox && child.category == .task && child.isSubtask == true && !child.projectEnabled && child.history.isEmpty,"新增子任务独立待办")
            try reopen()
            check(desk.book.items.contains { $0.id == child.id && $0.captureTitle == "EDWIN智能体计划" },"重启后保留主任务标题和子任务")
            click(120,428)
            check(desk.selection == child.id,"保存后自动展开并可点进新子任务")
            try snapshot("subtaskSidebar")
            menu("新增子任务",120,148,right:true)
            guard let second = window.firstResponder as? NSTextView, second.isFieldEditor else {
                print("失败 详情侧栏未唤起输入框");exit(1)
            }
            second.insertText("取消测试",replacementRange:NSRange(location:NSNotFound,length:0))
            key(53,"\u{1b}")
            check(desk.book.items.count == book.items.count+1 && desk.selection == child.id,"侧栏取消不创建、不切换详情")
            menu("新增子任务",120,148,right:true)
            guard let next = window.firstResponder as? NSTextView, next.isFieldEditor else {
                print("失败 取消后无法重新输入");exit(1)
            }
            next.insertText("侧栏补充",replacementRange:NSRange(location:NSNotFound,length:0))
            settle()
            click(366,184)
            check(desk.book.items.last?.text == "侧栏补充" && desk.selection == child.id,"侧栏点勾保存并保持当前详情")
            desk.selection = nil
            let yesterday = Calendar.current.date(byAdding:.day,value:-1,to:Date())!
            desk.update { book in
                for index in book.items.indices where book.items[index].captureID == other {
                    book.items[index].date = yesterday
                    book.items[index].stage = .done
                }
            }
            window.setContentSize(NSSize(width:928,height:704))
            settle()
            try snapshot("subtaskNarrow")
            menu("新增子任务",720,202,right:true)
            guard let thought = window.firstResponder as? NSTextView, thought.isFieldEditor else {
                print("失败 窄窗口没有唤起输入框");exit(1)
            }
            thought.insertText("跨日补充",replacementRange:NSRange(location:NSNotFound,length:0))
            key(36,"\r")
            let updated = try storage.load()
            let list = InboxList(items:updated.items,range:.date(yesterday),filter:.all,query:"",now:Date())
            let batch = list.days(for:.thought).first?.batches.first
            check(batch?.id == other && batch?.tasks.count == 3 && batch?.tasks.last?.text == "跨日补充","跨日新增归入原日期的想法组")
            check(batch?.completed.count == 2 && batch?.remaining.count == 1 && Calendar.current.isDateInToday(updated.items.last!.date),"保留原完成状态和新增时间")
            desk.update { book in
                for n in 1...10 {
                    book.items.append(Item(captureID:group,captureDate:child.groupDate,original:raw,text:"示例子项 \(n)",stage:.inbox,isSubtask:true,kind:.task,captureTitle:child.captureTitle))
                }
            }
            settle()
            menu("新增子任务",120,202,right:true)
            guard let long = window.firstResponder as? NSTextView, long.isFieldEditor else {
                print("失败 长组没有唤起输入框");exit(1)
            }
            long.insertText("末项",replacementRange:NSRange(location:NSNotFound,length:0))
            key(36,"\r")
            settle()
            try snapshot("subtaskLong")
            check(scrolls(view).first!.documentVisibleRect.minY > 700,"长组保存后滚动到新增子任务")
            return
        }
        if CommandLine.arguments.contains("--project") {
            let path = "/tmp/示例项目"
            let comment = Comment(text:"下午再核对一次")
            desk.edit(sibling) {
                $0.path = path
                $0.target = .manual
                $0.comments = [comment]
                $0.thread = "示例会话"
            }
            desk.update {
                $0.begin(sibling,body:"查看交付清单")
                $0.finish(sibling,outcome:.reply("已核对清单","示例会话"))
            }
            try reopen()
            func current(_ id:UUID) -> Item { desk.book.items.first { $0.id == id }! }
            func toggleProject() {
                let task = current(desk.selection!)
                let text = editors(view).first { $0.string == task.text }!
                let scroll = text.enclosingScrollView!
                let frame = scroll.convert(scroll.bounds,to:nil)
                click(frame.maxX-16,view.bounds.height-frame.minY+16)
            }
            check(!current(group).projectEnabled && current(sibling).projectEnabled,"无项目默认关闭，已有配置保留")
            desk.selection = group
            settle()
            try snapshot("projectOff")
            guard let note = editors(view).first(where:{ $0.string.isEmpty }) else { print("找不到批注框");exit(1) }
            window.makeFirstResponder(note)
            note.insertText("先记下时间",replacementRange:NSRange(location:0,length:0))
            settle()
            toggleProject()
            try snapshot("projectOn")
            check(current(group).projectEnabled && note.string == "先记下时间","开启关联项目，批注草稿保留")
            toggleProject()
            check(!current(group).projectEnabled && current(sibling).projectEnabled,"各子任务独立开关")
            let rect = note.convert(note.bounds,to:nil)
            click(view.bounds.width-64,view.bounds.height-rect.minY-6)
            check(current(group).comments?.last?.text == "先记下时间","纯任务可以单独保存批注")
            desk.selection = sibling
            settle()
            try snapshot("projectHistory")
            let linked = current(sibling)
            click(980,398)
            toggleProject()
            try snapshot("projectSimple")
            check(!current(sibling).projectEnabled && current(sibling).linkedPath.isEmpty,"关闭后隐藏原项目")
            check(InboxList(items:desk.book.items,range:.all,filter:.all,query:"示例项目",now:Date()).items.isEmpty,"关闭后不再按项目匹配")
            desk.confirm(linked,body:"先前预览")
            check(current(sibling).history.count == 1,"关闭后旧预览不能交接")
            toggleProject()
            for include in [false,true] {
                if include { click(980,398) }
                click(980,632)
                settle()
                guard let sheet = window.attachedSheet,let preview = editors(sheet.contentView!).first else {
                    print("未打开预览");exit(1)
                }
                check(preview.string.contains(comment.text) == include,"重新开启后预览只含本次勾选的批注")
                let escape = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:sheet.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
                app.sendEvent(escape)
                settle(0.45)
                check(window.attachedSheet == nil && current(sibling).history.count == 1,"退出预览不发送")
            }
            toggleProject()
            try reopen()
            let restored = current(sibling)
            check(!restored.projectEnabled && restored.comments?.first?.id == comment.id && restored.history.count == 1,"重启后保持关闭，已有批注和交接记录保留")
            desk.selection = sibling
            settle()
            toggleProject()
            let again = current(sibling)
            check(again.linkedPath == path && again.target == .manual && again.thread == "示例会话" && again.stage == .inbox,"重新开启后恢复项目、接收方和会话，原状态不变")
            let lines = (1...12).map { "交付清单第\($0)行" }.joined(separator:"\n")
            desk.edit(sibling) { $0.text = lines }
            settle()
            let body = editors(view).first { $0.string == lines }!
            body.scrollToEndOfDocument(nil)
            settle()
            try snapshot("projectMultiline")
            toggleProject()
            check(!current(sibling).projectEnabled && current(sibling).text == lines,"正文滚到底仍可切换，内容完整")
            return
        }
        if CommandLine.arguments.contains("--scroll") {
            desk.update { book in
                book.items = []
                for kind in Kind.allCases {
                    for n in 1...48 {
                        let id = book.capture("测试记录 \(n)")!
                        book.arrange(id,parts:[],captureTitle:"\(kind.rawValue) \(n)")
                        book.items[0].kind = kind
                    }
                }
            }
            settle(0.4)
            func columns() -> [NSScrollView] {
                scrolls(view).sorted { $0.convert($0.bounds,to:nil).minX < $1.convert($1.bounds,to:nil).minX }
            }
            func scroll(_ list:NSScrollView,to y:CGFloat) {
                list.contentView.scroll(to:NSPoint(x:0,y:y))
                list.reflectScrolledClipView(list.contentView)
            }
            let offsets:[CGFloat] = [803,1237,1846]
            check(columns().count == 3,"首页三列均可滚动")
            for (list,y) in zip(columns(),offsets) { scroll(list,to:y) }
            settle()
            func positions() -> [CGFloat] { columns().map { $0.documentVisibleRect.minY } }
            check(positions() == offsets,"三列分别停在不同的便签中间")
            for (index,kind) in Kind.allCases.enumerated() {
                click(120+336*CGFloat(index),210)
                let original = desk.selection
                check(desk.book.items.first(where:{ $0.id == original })?.category == kind,"从长列表进入\(kind.rawValue)详情")
                guard let sidebar = scrolls(view).first(where:{ $0.frame.width == 380 }) else {
                    print("未找到详情侧栏");exit(1)
                }
                scroll(sidebar,to:320)
                settle()
                check(sidebar.documentVisibleRect.minY == 320,"详情侧栏独立滚动")
                if kind == .idea {
                    click(120,220)
                    check(desk.selection != nil && desk.selection != original,"详情侧栏换一条便签")
                }
                click(36,28)
                let after = positions()
                check(desk.selection == nil && after == offsets,"从\(kind.rawValue)返回后保留全部滚动位置 \(after)")
                click(120+336*CGFloat(index),210)
                check(desk.selection == original,"原位置再次点击仍是同一条便签")
                click(36,28)
            }
            return
        }
        settle(0.4)
        try snapshot("groups")
        click(120,166)
        try reopen()
        let folded = desk.book.folds?[SectionFilter.all.rawValue] ?? []
        let today = Calendar.current.startOfDay(for:book.items[0].date)
        check(folded.contains(.day(.task,today)) && !folded.contains(.day(.thought,today)),"日期按列保存")
        click(120,166)
        click(120,208)
        try reopen()
        click(126,68)
        click(48,68)
        try snapshot("fold")
        click(120,268)
        check(desk.selection == single,"收起主任务后重新读取数据库，仍能直接点开前移的下一张便签")
        desk.selection = nil
        settle()
        mouse(.leftMouseDown,120,208)
        for x:CGFloat in [144,260,430,304,120] { mouse(.leftMouseDragged,x,208) }
        mouse(.leftMouseUp,120,208)
        settle(0.4)
        check(desk.selection == nil && desk.book.items.filter { $0.category == .task }.count == 3,"标题拖回原位不换栏")
        click(120,208)
        click(120,268)
        check(desk.selection == group,"返回后再次点击标题，展开并进入首个子任务")
        click(100,144)
        try snapshot("groupDetail")
        click(100,208)
        check(desk.selection == single,"详情侧栏也能折叠并切换任务")
        desk.selection = nil
        settle()
        click(120,208)
        desk.edit(sibling) { $0.stage = .done }
        settle()
        try snapshot("groupPartial")
        click(120,324)
        try reopen()
        click(120,382)
        check(desk.selection == sibling,"主标题下的已完成子项可单独展开")
        desk.selection = nil
        desk.edit(group) { $0.stage = .done }
        settle()
        try snapshot("groupDone")
        click(120,332)
        try reopen()
        click(120,402)
        check(desk.selection == group,"整组已完成时默认折叠到底部并可展开")
        desk.selection = nil
        settle()
        if CommandLine.arguments.contains("--layout") {
            try verifyLayout()
            return
        }
        click(816,268)
        check(desk.selection == other,"打开想法正文")
        guard let body = editors(view).first(where:{ $0.string == "整理灵感" }),
              let note = editors(view).first(where:{ $0.string.isEmpty }) else {
            print("未找到正文或批注框");exit(1)
        }
        func focus(_ field:NSTextView) {
            let rect = field.convert(field.bounds,to:nil)
            let x = rect.minX+16, y = view.bounds.height-rect.maxY+8
            // 文本框在按下时就会等待松开事件。
            let down = event(.leftMouseDown,x,y)
            app.postEvent(event(.leftMouseUp,x,y),atStart:true)
            window.sendEvent(down)
            settle()
        }
        focus(body)
        body.setSelectedRange(NSRange(location:2,length:0))
        body.insertText("新",replacementRange:NSRange(location:NSNotFound,length:0))
        settle()
        check(window.firstResponder === body && body.selectedRange().location == 3,"正文中间编辑保持光标")
        click(760,96)
        check(!(window.firstResponder is NSTextView) && body.string == "整理新灵感","点击正文外结束输入")
        focus(body)
        focus(note)
        check(window.firstResponder === note,"从正文单击切入批注")
        note.insertText("留待讨论",replacementRange:NSRange(location:0,length:0))
        settle()
        focus(note)
        check(window.firstResponder === note,"点批注框内保持输入")
        click(760,96)
        check(!(window.firstResponder is NSTextView) && note.string == "留待讨论" && desk.hasCommentDraft,"点击批注外结束输入并保留草稿")
        try snapshot("groupNote")
        let rect = note.convert(note.bounds,to:nil)
        click(view.bounds.width-64,view.bounds.height-rect.minY-6)
        let saved = try storage.load()
        guard let item = saved.items.first(where:{ $0.id == other }),let comment = item.comments?.first else {
            print("批注未保存");exit(1)
        }
        check(item.text == "整理新灵感" && comment.text == "留待讨论" && !saved.prompt(item).contains(comment.text)
              && saved.prompt(item,selected:[comment.id]).contains("批注\n留待讨论"),"批注保存且仅在勾选后带入预览")

        func verifyLayout() throws {
            desk.update { book in
                for n in 1...12 {
                    let id = book.capture("这是很长的便签说明，用于检查单行文字在右侧自然渐隐并为滚动条留出空间。")!
                    book.arrange(id,parts:[],captureTitle:"便签 \(n)")
                }
            }
            for width:CGFloat in [928,1056,1456] {
                window.setContentSize(NSSize(width:width,height:704))
                settle(0.35)
                let lists = scrolls(view)
                lists.forEach { $0.flashScrollers() }
                settle(0.1)
                try snapshot("cards-\(Int(width))")
                let expected = (min(width,1056)-48)/3-16
                check(lists.count == 2 && lists.allSatisfy { abs($0.frame.width-expected) < 1 },"窗口宽度 \(Int(width)) 下各列宽度符合上限")
                if width == 1056,let scroll = lists.first {
                    scroll.scrollerStyle = .legacy
                    scroll.autohidesScrollers = false
                    scroll.hasVerticalScroller = true
                    settle()
                    try snapshot("cards-scrollbar")
                    check(scroll.verticalScroller?.isHidden == false && scroll.contentSize.width < scroll.frame.width,"常显滚动条独立占位")
                    scroll.scrollerStyle = .overlay
                    scroll.autohidesScrollers = true
                }
            }
            click(320,216)
            settle()
            try snapshot("wideDetail")
            check(desk.selection != nil,"放大窗口后在居中的任务列进入详情")
            check(scrolls(view).contains { $0.frame.width == 380 },"宽屏详情侧栏包含左边距共 396 点")
        }
    }
}
