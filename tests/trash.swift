import SwiftUI

@main
struct TrashCheck {
    @MainActor static func main() {
        do { try run() }
        catch { print("回收站自测失败",error); exit(1) }
        print("回收站自测完成")
    }

    @MainActor static func run() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let storage = try Storage(directory:folder)
        func check(_ ok:Bool,_ message:String) {
            print(ok ? "通过" : "失败",message)
            if !ok { exit(1) }
        }
        var book = Notebook()
        let group = book.capture("整理访谈；核对交付")!
        book.arrange(group,parts:[],captureTitle:"访谈计划")
        let sibling = book.items[1].id
        book.items[0].stage = .done
        book.items[0].comments = [Comment(text:"保留批注")]
        book.items[0].rename("访谈纪要")
        let completed = book.items[0].completedAt
        book.begin(group,body:"测试交接")
        book.finish(group,outcome:.reply("已整理","示例"))
        let idea = book.capture("我有一个点子，做个动效网站")!
        book.arrange(idea,parts:[Part(text:"为常见动效制作独立演示页面",project:"",title:"动效图鉴")])
        book.items[0].stage = .review
        let thought = book.capture("这是我的一个想法，整理工作笔记")!
        book.arrange(thought,parts:[Part(text:"把每周的零散想法汇总到一个页面",project:"",title:"每周笔记")])
        for i in book.items.indices { book.items[i].isSubtask = nil }
        try storage.save(book)
        let initial = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        initial.selection = group
        initial.moveToTrash([group])
        initial.moveToTrash([idea])
        initial.moveToTrash([thought])
        let desk = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        let removed = desk.book.trash
        check(initial.selection == nil && removed.map(\.id) == [thought,idea,group] && Set(removed.map(\.category)) == Set(Kind.allCases),"三类事项移入、关闭所选详情、重启及倒序")
        let list = InboxList(items:desk.book.items,range:.all,filter:.all,query:"",now:Date())
        check(list.items.map(\.id) == [sibling] && list.unseen.isEmpty && list.count(.done) == 0 && list.count(.pending) == 1 && list.count(.review) == 0,"收件箱及计数只保留同组未删项")
        check(InboxList(items:desk.book.items,range:.all,filter:.all,query:"动效",now:Date()).items.isEmpty,"搜索不返回回收站内容")
        desk.update { $0.moveBatch(group,to:.idea) }
        desk.restore(group)
        let restored = try storage.load().items.first { $0.id == group }
        check(restored?.category == .task && restored?.stage == .done && restored?.completedAt == completed && restored?.customTitle == "访谈纪要" && restored?.comments?.first?.text == "保留批注" && restored?.history.last?.result == "已整理","恢复保留已完成时间、分类、标题、批注和交接")
        desk.moveToTrash([group])
        desk.update { $0.purge([sibling]) }
        check(desk.book.items.contains { $0.id == sibling },"永久删除跳过回收站外的编号")
        let window = InboxWindow(contentRect:NSRect(x:0,y:0,width:1056,height:704),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.contentView = NSHostingView(rootView:Inbox(desk:desk,shortcuts:desk.shortcuts).background(Color(nsColor:.windowBackgroundColor)))
        window.center()
        app.activate()
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        func settle(_ time:Double = 0.32) {
            let end = Date().addingTimeInterval(time)
            while let event = app.nextEvent(matching:.any,until:end,inMode:.default,dequeue:true) {
                app.sendEvent(event)
                if Date() >= end { break }
            }
        }
        func snapshot(_ target:NSWindow,_ name:String) throws {
            let view = target.contentView!
            let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
            NSColor.windowBackgroundColor.setFill()
            NSRect(x:0,y:0,width:bitmap.pixelsWide,height:bitmap.pixelsHigh).fill(using:.destinationOver)
            NSGraphicsContext.restoreGraphicsState()
            try bitmap.representation(using:.png,properties:[:])!.write(to:Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name + ".png"))
        }
        func click(_ target:NSWindow,_ x:CGFloat,_ y:CGFloat) {
            if !target.isKeyWindow {
                app.activate()
                target.makeKeyAndOrderFront(nil)
                settle(0.15)
            }
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                target.sendEvent(NSEvent.mouseEvent(with:type,location:CGPoint(x:x,y:target.contentView!.bounds.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:target.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!)
            }
            settle()
        }
        settle()
        try snapshot(window,"trashBoard")
        click(window,124,680)
        guard let bin = window.attachedSheet else { print("回收站未打开");exit(1) }
        try snapshot(bin,"trash")
        click(bin,570,100)
        guard let alert = bin.attachedSheet else { print("未出现二次确认");exit(1) }
        try snapshot(alert,"trashAlert")
        func buttons(_ node:NSView) -> [NSButton] {
            if let button = node as? NSButton { return [button] }
            return node.subviews.flatMap { buttons($0) }
        }
        func answer(_ title:String,in host:NSWindow) {
            guard let panel = host.attachedSheet,let content = panel.contentView,
                  let button = buttons(content).first(where:{ $0.title == title }) else {
                print("未找到确认按钮",title,host.attachedSheet.map { buttons($0.contentView!).map(\.title) } ?? [])
                exit(1)
            }
            button.performClick(nil)
            settle()
            app.activate()
            host.makeKeyAndOrderFront(nil)
            settle()
        }
        answer("取消",in:bin)
        check(desk.book.trash.count == 3,"取消单项永久删除")
        click(bin,570,100)
        answer("永久删除",in:bin)
        let afterOne = try storage.load()
        check(afterOne.items.count == 3 && !afterOne.items.contains { $0.id == group },"永久删除一项后重读数据库")
        click(bin,480,100)
        check(desk.book.trash.map(\.id) == [idea],"单击恢复")
        desk.moveToTrash([thought])
        settle()
        click(bin,560,28)
        answer("取消",in:bin)
        check(desk.book.trash.count == 2,"取消清空")
        click(bin,560,28)
        answer("全部永久删除",in:bin)
        let saved = try storage.load()
        check(saved.items.map(\.id) == [sibling] && saved.trash.isEmpty,"清空只删除回收站中的两项")
        try snapshot(bin,"trashEmpty")
        click(bin,584,432)
        check(window.attachedSheet == nil,"关闭回收站")
        app.activate()
        window.makeKeyAndOrderFront(nil)
        desk.edit(sibling) { $0.stage = .done; $0.completionUnseen = nil }
        settle()
        click(window,310,68)
        try snapshot(window,"trashCompleted")
        let center = NotificationCenter.default
        let token = center.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main) { event in
            guard let menu = event.object as? NSMenu else { return }
            DispatchQueue.main.async {
                let index = menu.indexOfItem(withTitle:"移到回收站")
                menu.cancelTracking()
                if index >= 0 { menu.performActionForItem(at:index) }
            }
        }
        click(window,653,244)
        check(window.attachedSheet != nil && desk.book.trash.isEmpty,"移到回收站前确认")
        answer("取消",in:window)
        check(desk.book.trash.isEmpty,"取消保留已完成任务")
        click(window,653,244)
        answer("移到回收站",in:window)
        center.removeObserver(token)
        check(desk.book.trash.map(\.id) == [sibling],"从已完成页三点菜单移入回收站")
        desk.restore(sibling)
        let reopened = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        let survivor = InboxList(items:reopened.book.items,range:.all,filter:.all,query:"",now:Date()).days.first?.batches.first
        check(survivor?.showsHeader == true && survivor?.tasks.first?.cardHeading == "核对交付","旧记录仅剩一项时重启仍保留子任务标题")
        var pending = Notebook()
        let id = pending.capture("整理甲；整理乙")!
        pending.items[0].deletedAt = Date()
        pending.arrange(id,parts:[])
        check(pending.trash.count == 1 && !pending.items[0].busy,"整理期间删除不会拆分或阻止更新")
        pending.purge([id])
        pending.arrange(id,parts:[])
        check(pending.items.isEmpty,"迟到的整理结果不会重建永久删除项")
    }
}
