import SwiftUI

@main
struct PinCheck {
    @MainActor static func main() throws {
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
        let older = book.capture("先核对报价，再安排沟通")!
        book.arrange(older,parts:[Part(text:"先核对报价，再安排沟通",project:"",title:"核对报价")])
        book.items[0].date = Calendar.current.date(byAdding:.day,value:-1,to:Date())!
        let latest = book.capture("整理访谈；核对交付")!
        book.arrange(latest,parts:[],captureTitle:"访谈计划")
        let child = book.items[1].id
        let idea = book.capture("记录交互设计参考")!
        book.arrange(idea,parts:[Part(text:"记录交互设计参考",project:"",title:"动效图鉴")])
        book.moveBatch(idea,to:.idea)
        let thought = book.capture("复盘产品定位")!
        book.arrange(thought,parts:[],captureTitle:"产品定位")
        book.moveBatch(thought,to:.thought)
        try storage.save(book)
        let desk = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        func sections(_ kind:Kind = .task,filter:SectionFilter = .all,query:String = "",range:InboxRange = .week) -> ColumnSections {
            let list = InboxList(items:desk.book.items,range:range,filter:filter,query:query,now:Date())
            return ColumnSections(days:list.days(for:kind),foldDone:kind == .task && filter == .all && query.isEmpty)
        }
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
            try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/" + name + ".png"))
        }
        func click(_ target:NSWindow,_ x:CGFloat,_ y:CGFloat) {
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                target.sendEvent(NSEvent.mouseEvent(with:type,location:CGPoint(x:x,y:target.contentView!.bounds.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:target.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!)
            }
            settle()
        }
        func choose(_ title:String,_ x:CGFloat,_ y:CGFloat) {
            let center = NotificationCenter.default
            let token = center.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main) { event in
                guard let menu = event.object as? NSMenu else { return }
                DispatchQueue.main.async {
                    let index = menu.indexOfItem(withTitle:title)
                    menu.cancelTracking()
                    if index >= 0 { menu.performActionForItem(at:index) }
                }
            }
            click(window,x,y)
            center.removeObserver(token)
        }
        settle()
        try snapshot(window,"pinStart")
        choose("置顶",326,441)
        check(sections().pinned.map(\.id) == [older] && sections().days.count == 1,"三点菜单跨日期置顶且原位无重复")
        choose("置顶",661,204)
        choose("置顶",997,204)
        check(sections(.idea).pinned.first?.id == idea && sections(.thought).pinned.first?.id == thought,"点子、想法独立置顶")
        try snapshot(window,"pins")
        let saved = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        check(saved.book.items.filter { $0.pinnedAt != nil }.count == 3,"重启保留三列的置顶")
        choose("取消置顶",325,204)
        check(sections().pinned.isEmpty && sections().days.last?.batches.first?.id == older,"取消置顶后恢复原日期顺序")
        desk.edit(older) { $0.pinnedAt = Date(timeIntervalSince1970:1) }
        desk.edit(child) { $0.pinnedAt = Date() }
        settle()
        try snapshot(window,"pinGroup")
        let grouped = sections()
        check(grouped.pinned.map(\.id) == [latest,older] && grouped.pinned.first?.tasks.map(\.id) == [child,latest] && grouped.days.isEmpty,"最近置顶在前，保留主标题及同组子项")
        check(sections(query:"整理访谈").pinned.count == 1 && sections(range:.today).pinned.count == 1 && sections(filter:.review).pinned.isEmpty,"搜索、日期和状态筛选仍生效")
        desk.edit(older) { $0.stage = .done }
        check(sections().pinned.last?.id == older && sections(filter:.done).pinned.first?.id == older,"手动置顶优先于已完成折叠")
        desk.edit(older) { $0.pinnedAt = nil }
        check(sections().finished.map(\.id) == [older],"已完成事项取消置顶后恢复折叠")
        desk.moveToTrash([child])
        check(sections().pinned.isEmpty && sections().days.first?.count == 1,"移至回收站后不再占位置")
        desk.restore(child)
        desk.update { $0.moveBatch(latest,to:.idea) }
        check(sections().pinned.isEmpty && sections(.idea).pinned.map(\.id) == [latest,idea],"恢复后置顶随组换栏")
    }
}
