import SwiftUI

@main
struct GroupCheck {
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
        let desk = try Desk(storage:storage,sorter:{ _,_ in Arrangement() })
        let window = InboxWindow(contentRect:NSRect(x:0,y:0,width:1056,height:704),
                                 styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        let view = NSHostingView(rootView:Inbox(desk:desk,shortcuts:desk.shortcuts).background(Color(nsColor:.windowBackgroundColor)))
        window.contentView = view
        window.center()
        app.activate()
        window.makeKeyAndOrderFront(nil)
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
        settle(0.4)
        try snapshot("groups")
        click(120,208)
        try snapshot("fold")
        click(120,268)
        check(desk.selection == single,"收起主任务后，下一张便签前移且可点开")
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
        click(120,348)
        click(120,414)
        check(desk.selection == sibling,"主标题下的已完成子项可单独展开")
        desk.selection = nil
        desk.edit(group) { $0.stage = .done }
        settle()
        try snapshot("groupDone")
        click(120,356)
        click(120,426)
        check(desk.selection == group,"整组已完成时默认折叠到底部并可展开")
        desk.selection = nil
        settle()
        click(816,268)
        check(desk.selection == other,"打开想法正文")
        func editors(_ node:NSView) -> [NSTextView] {
            if let field = node as? NSTextView,field.isEditable { return [field] }
            return node.subviews.flatMap { editors($0) }
        }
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
    }
}
