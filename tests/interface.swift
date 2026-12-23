import SwiftUI

@main
struct InterfaceCheck {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let storage = try Storage(directory:folder)
        let page = folder.appendingPathComponent("动效 图鉴.HTML")
        let notesPath = folder.appendingPathComponent("notes.md")
        try Data().write(to:page)
        try Data().write(to:notesPath)
        let reply = "[动效图鉴 · 打开网站](<\(page.path)>) 已完成。\n\n查看[修改记录与待测项](notes.md)。"
        let linked = ResultLinks.render(reply,project:folder.path)
        precondition(linked.string == "动效图鉴 · 打开网站 已完成。\n\n查看修改记录与待测项。")
        func targets(_ value:NSAttributedString) -> [URL] {
            var urls:[URL] = []
            value.enumerateAttribute(.link,in:NSRange(location:0,length:value.length)) { link,_,_ in
                if let url = link as? URL { urls.append(url) }
            }
            return urls
        }
        let urls = targets(linked)
        precondition(urls.map(\.path) == [page.path,notesPath.path])
        precondition(ResultLinks.usesBrowser(urls[0]) && !ResultLinks.usesBrowser(urls[1]))
        let plain = ResultLinks.render("网页 `\(page.path)`，记录：\(notesPath.path)。",project:"")
        precondition(targets(plain).map(\.path) == [page.path,notesPath.path])
        let mixed = ResultLinks.render("[页面](\(page.absoluteString)) [外部](https://example.com) [无效](javascript:alert)",project:"")
        precondition(targets(mixed).count == 2 && targets(mixed)[0].path == page.path && targets(mixed)[1].scheme == "https")
        print("通过 回执链接、中文空格、相对路径、文件格式与网页地址")
        var book = Notebook()
        let id = book.capture("青松导出打不开；整理访谈")!
        book.arrange(id,parts:[Part(text:"修复导出乱码",project:"",ui:true),Part(text:"整理访谈",project:"",ui:false)],captureTitle:"青松|项目复盘")
        book.items[1].stage = .review
        book.items[0].path = folder.path
        book.projects[folder.path] = Project(alias:"演示项目")
        let yesterday = Calendar.current.date(byAdding:.day,value:-1,to:Date())!
        book.items.append(Item(original:"复核上周发货数据",date:yesterday,text:"核对发货单",stage:.done))
        try storage.save(book)
        let store = try Desk(storage:storage, sorter:{ _,_ in Arrangement() })
        var shortcut = ModifierTrigger()
        let original = ShortcutPair().quick
        precondition(!shortcut.pressed(original,flags:[.control,.option]))
        precondition(!shortcut.pressed(original,flags:[.function,.option]))
        precondition(!shortcut.pressed(original,flags:[.function,.control]))
        precondition(shortcut.pressed(original,flags:[.function,.control,.option]))
        precondition(!shortcut.pressed(original,flags:[.function,.control,.option]))
        precondition(!shortcut.pressed(original,flags:[]))
        precondition(shortcut.pressed(original,flags:[.function,.control,.option,.capsLock]))
        print("通过 三键组合、按住不重触发、松开重新触发")
        let windows = Windows(store:store)
        windows.showInbox()
        windows.quick()
        precondition(windows.panel.isVisible && windows.panel.firstResponder === windows.input)
        windows.input.string = "   "
        windows.save()
        precondition(windows.panel.isVisible && store.book.items.count == 3)
        windows.input.string = "青松项目导出打不开；另外明天整理访谈。"
        RunLoop.main.run(until:Date().addingTimeInterval(0.2))
        let panel = windows.panel.contentView!
        let quick = panel.bitmapImageRepForCachingDisplay(in:panel.bounds)!
        panel.cacheDisplay(in:panel.bounds,to:quick)
        try quick.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/panel.png"))
        print("文本区",windows.input.frame,windows.input.enclosingScrollView!.frame)
        precondition(windows.input.frame.width > 400 && windows.input.enclosingScrollView!.frame.height >= 80)
        func enter(_ flags:NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                windowNumber:windows.panel.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36)!
            windows.input.keyDown(with:event)
        }
        let split = ("青松项目导出打不开；" as NSString).length
        windows.input.setSelectedRange(NSRange(location:split,length:0))
        enter(.shift)
        let multiline = "青松项目导出打不开；\n另外明天整理访谈。"
        precondition(windows.input.string == multiline && windows.panel.isVisible && store.book.items.count == 3)
        windows.input.setMarkedText("pin",selectedRange:NSRange(location:3,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
        precondition(windows.input.hasMarkedText())
        enter()
        precondition(windows.panel.isVisible && store.book.items.count == 3, "组词时不能保存")
        windows.input.unmarkText()
        windows.input.string = multiline
        enter()
        let restored = try storage.load()
        precondition(restored.items.first?.original == multiline, "回车未保存换行后的完整原文")
        precondition(windows.input.string.isEmpty)
        print("通过 换行、组词不保存、回车保存与清空输入")
        precondition(!windows.panel.isVisible)
        precondition(windows.inbox.title == "EDWIN")
        precondition(windows.panel.title == "EDWIN 随手记")
        windows.inbox.close()
        precondition(!windows.inbox.isVisible)
        windows.showInbox()
        precondition(windows.inbox.isVisible)
        let end = Date().addingTimeInterval(0.5)
        while Date() < end { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
        precondition(store.book.items.count == 5)
        store.edit(store.book.items[0].id) {
            $0.kind = .idea
            $0.title = "青松导出异常"
            $0.text = "排查导出文件打不开的原因，核对文件格式和预览结果，并给出复现步骤。"
        }
        store.edit(store.book.items.last!.id) { $0.kind = .thought; $0.title = "复核上周发货" }
        store.selection = nil
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        func snapshot(_ name:String) throws {
            let target = windows.inbox.contentView!
            let bitmap = target.bitmapImageRepForCachingDisplay(in:target.bounds)!
            target.cacheDisplay(in:target.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/" + name + ".png"))
        }
        try snapshot("board")
        func mouse(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat = 208) {
            let point = CGPoint(x:x,y:windows.inbox.contentView!.bounds.height-y)
            let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:windows.inbox.windowNumber,
                context:nil,eventNumber:1,clickCount:1,pressure:1)!
            windows.inbox.sendEvent(event)
            RunLoop.main.run(until:Date().addingTimeInterval(0.025))
        }
        let initial = store.book.items.map(\.category)
        let firstTask = store.book.items.first(where: { $0.category == .task })!.id
        mouse(.leftMouseDown,120)
        for x:CGFloat in [136,224,376,480,348,220,120] { mouse(.leftMouseDragged,x) }
        mouse(.leftMouseUp,120)
        RunLoop.main.run(until:Date().addingTimeInterval(0.35))
        precondition(store.selection == nil && store.book.items.map(\.category) == initial,"拖回原位不进详情、不换栏")
        mouse(.leftMouseDown,120)
        mouse(.leftMouseUp,120)
        precondition(store.selection == firstTask,"下一次单击仍可打开详情")
        print("通过 拖到点子再回原位松手，随后正常点击")
        store.selection = nil
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        mouse(.leftMouseDown,120,336)
        mouse(.leftMouseUp,120,336)
        precondition(store.selection == id,"直接点开组内第一项")
        print("通过 无须展开即可点进子任务")
        store.update {
            $0.begin(id,body:"虚构演示")
            $0.receipt(id,number:"12345678-1234-4567-9876-123456789012")
            $0.executing(id)
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
        try snapshot("running")
        store.update { $0.finish(id,outcome:.reply(reply,"12345678-1234-4567-9876-123456789012")) }
        print("通过 三栏、执行中与待验收窗口切换")
        RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        func resultView(in parent:NSView) -> ResultTextView? {
            if let text = parent as? ResultTextView, text.window != nil { return text }
            for child in parent.subviews {
                if let result = resultView(in:child) { return result }
            }
            return nil
        }
        let result = resultView(in:windows.inbox.contentView!)!
        let layout = result.layoutManager!
        for (title, expected) in [("动效图鉴",page),("修改记录",notesPath)] {
            let index = (result.string as NSString).range(of:title).location
            let glyph = layout.glyphIndexForCharacter(at:index)
            let rect = layout.boundingRect(forGlyphRange:NSRange(location:glyph,length:1),in:result.textContainer!)
            let point = result.convert(NSPoint(x:rect.midX,y:rect.midY),to:nil)
            let event = NSEvent.mouseEvent(with:.rightMouseDown,location:point,modifierFlags:[],timestamp:0,
                windowNumber:windows.inbox.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            let menu = result.menu(for:event)!
            menu.update()
            precondition(menu.items.map(\.title) == ["直接打开","在 Finder 中显示","复制路径"])
            precondition(menu.items.allSatisfy { $0.isEnabled && ($0.representedObject as? URL)?.path == expected.path })
        }
        print("通过 在同一回复中右键不同链接，菜单均指向各自的文件")
        let view = windows.inbox.contentView!
        precondition(view.bounds.width >= 880)
        let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/interface.png"))
        let shortcuts = NSHostingController(rootView:ShortcutSettings(manager:store.shortcuts)
            .frame(width:560,height:360).padding(24).background(Color(nsColor:.windowBackgroundColor)))
        let preferences = NSWindow(contentViewController:shortcuts)
        preferences.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        let settings = shortcuts.view
        let settingsRep = settings.bitmapImageRepForCachingDisplay(in:settings.bounds)!
        settings.cacheDisplay(in:settings.bounds,to:settingsRep)
        try settingsRep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/shortcuts.png"))
        let version = try String(contentsOfFile:"VERSION",encoding:.utf8).clean
        let history = try String(contentsOfFile:"docs/project/version_history.md",encoding:.utf8)
        precondition(history.contains("## " + version + " · "))
        let notes = NSHostingController(rootView:Notes(text:history,version:version).background(Color(nsColor:.windowBackgroundColor)))
        let updates = NSWindow(contentViewController:notes)
        updates.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        let info = notes.view
        let notesImage = info.bitmapImageRepForCachingDisplay(in:info.bounds)!
        info.cacheDisplay(in:info.bounds,to:notesImage)
        try notesImage.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/notes.png"))
        print("通过 原生窗口、聚焦、空输入、收起、重开收件箱与渲染")
    }
}
