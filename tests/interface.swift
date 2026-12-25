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
        book.arrange(id,parts:[Part(text:"修复导出乱码",project:""),Part(text:"整理访谈",project:"")],captureTitle:"青松|项目复盘")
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
        store.update {
            $0.items.append(Item(original:"明天确认布展时间",date:yesterday,text:"明天确认布展时间",stage:.inbox))
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.2))
        try snapshot("board")
        func verifyCaret(_ expected:Int,_ operation:String,_ field:NSTextView) {
            RunLoop.main.run(until:Date().addingTimeInterval(0.15))
            guard windows.inbox.firstResponder === field,field.selectedRange() == NSRange(location:expected,length:0) else {
                print("光标检查失败",operation,"预期",expected,"实际",field.selectedRange(),"总长",field.string.utf16.count)
                exit(1)
            }
        }
        let thought = store.book.items.first { $0.category == .thought }!
        store.selection = thought.id
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        guard let body = textEditors(windows.inbox.contentView!).first(where:{ $0.string == thought.text }) else {
            print("找不到想法正文"); exit(1)
        }
        windows.inbox.makeFirstResponder(body)
        body.setSelectedRange(NSRange(location:2,length:0))
        let cursor = NSRange(location:NSNotFound,length:0)
        body.insertText("明",replacementRange:cursor)
        verifyCaret(3,"正文中间插入",body)
        body.insertText("天",replacementRange:cursor)
        verifyCaret(4,"连续输入",body)
        body.deleteBackward(nil)
        verifyCaret(3,"退格",body)
        body.setSelectedRange(NSRange(location:2,length:1))
        body.insertText("今天",replacementRange:cursor)
        verifyCaret(4,"替换选区",body)
        body.setMarkedText("de",selectedRange:NSRange(location:2,length:0),replacementRange:cursor)
        RunLoop.main.run(until:Date().addingTimeInterval(0.12))
        guard body.hasMarkedText() else { print("组词被打断");exit(1) }
        body.insertText("的",replacementRange:body.markedRange())
        verifyCaret(5,"中文确认",body)
        body.insertText("🌱",replacementRange:cursor)
        verifyCaret(7,"表情符号",body)
        body.setSelectedRange(NSRange(location:5,length:0))
        body.deleteForward(nil)
        verifyCaret(5,"向前删除",body)
        let edited = try storage.load().items.first { $0.id == thought.id }
        guard edited?.text == "核对今天的发货单",edited?.original == thought.original else {
            print("正文保存或原话检查失败");exit(1)
        }
        store.selection = nil
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        print("通过 想法正文中间连续输入、双向删除、选区替换、中文组词、表情和落盘")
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
        precondition(store.book.items.first { $0.id == id }?.stage == .inbox)
        print("通过 三栏、执行进度和回复不改变待办状态")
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
        store.edit(id) { $0.comments = [Comment(text:"周五联系"),Comment(text:"导出文件有空行时错位")] }
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        try snapshot("comments")
        store.edit(id) { $0.target = .manual; $0.thread = "" }
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        func click(_ x:CGFloat,_ y:CGFloat) {
            mouse(.leftMouseDown,x,y)
            mouse(.leftMouseUp,x,y)
            RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        }
        func textEditors(_ view:NSView) -> [NSTextView] {
            if let editor = view as? NSTextView,editor.isEditable { return [editor] }
            return view.subviews.flatMap { textEditors($0) }
        }
        let width = view.bounds.width
        let height = view.bounds.height
        guard let editor = textEditors(view).first(where:{ $0.string.isEmpty }) else { fatalError("找不到批注框") }
        windows.inbox.makeFirstResponder(editor)
        editor.insertText("追加一条记录",replacementRange:NSRange(location:0,length:0))
        RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        try snapshot("inputComment")
        let editorRect = editor.convert(editor.bounds,to:nil)
        click(width-64,height-editorRect.minY-6)
        let commented = try storage.load()
        precondition(commented.items.first(where:{ $0.id == id })?.comments?.last?.text == "追加一条记录")
        precondition(commented.items.first(where:{ $0.id == id })?.stage == .inbox)
        print("通过 输入批注、点击保存、重读数据与状态")

        click(width-78,406)
        for include in [true,false] {
            click(width-72,height-70)
            RunLoop.main.run(until:Date().addingTimeInterval(0.2))
            guard let sheet = windows.inbox.attachedSheet,
                  let preview = textEditors(sheet.contentView!).first else { fatalError("未打开预览") }
            precondition(preview.string.contains("导出文件有空行时错位") == include && !preview.string.contains("周五联系"),"预览只带本次勾选的批注")
            let escape = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:sheet.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
            app.sendEvent(escape)
            RunLoop.main.run(until:Date().addingTimeInterval(0.4))
            precondition(windows.inbox.attachedSheet == nil && store.book.items.first(where:{ $0.id == id })?.history.count == 1,"取消不发送")
        }
        print("通过 手选批注、取消不发送、重新预览不保留选择")
        store.selection = nil
        let sibling = store.book.items.first { $0.captureID == id && $0.id != id }!.id
        store.edit(sibling) { $0.stage = .done }
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        try snapshot("partial-done")
        click(120,396)
        try snapshot("partial-open")
        store.edit(id) { $0.stage = .done }
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        try snapshot("group-done")
        click(120,450)
        click(120,518)
        precondition(store.selection == id,"底部折叠组展开后可进入已完成子任务")
        store.selection = nil
        RunLoop.main.run(until:Date().addingTimeInterval(0.2))
        click(280,68)
        let seen = try storage.load()
        precondition(seen.items.allSatisfy { $0.completionUnseen != true },"已完成页记住本次浏览")
        RunLoop.main.run(until:Date().addingTimeInterval(0.23))
        try snapshot("gold-stars")
        RunLoop.main.run(until:Date().addingTimeInterval(1.5))
        try snapshot("done")
        click(56,68)
        click(280,68)
        try snapshot("done-again")
        let savedAgain = try storage.load()
        precondition(savedAgain.items.filter { $0.stage == .done }.count == 3)
        for height:CGFloat in [544,664,1200,2160] {
            let size = CGSize(width:1056,height:height)
            let burst = StarBurst(origin:CGPoint(x:288,y:68))
            precondition(burst.stars.count == 15 && StarBurst.duration < 2)
            for star in burst.stars {
                let flight = star.flight(from:burst.origin,in:size)
                precondition(flight.hit > 0 && flight.hit < flight.end && flight.end+star.delay < StarBurst.duration)
                precondition(abs(flight.g / (size.height/4) - 19.62) < 0.001)
                precondition(flight.position(max(0,-flight.vy/flight.g)).y >= star.radius-0.001)
                precondition(abs(flight.position(flight.hit).y-flight.floor) < 0.001)
                precondition(flight.position(flight.hit-0.01).y < flight.floor)
                precondition(flight.position(flight.hit+0.01).y < flight.floor)
            }
        }
        print("通过 完成标签、浏览记录、15 颗金星双倍重力与一次反弹")
        let roles = NSHostingController(rootView:SettingsView(desk:store).background(Color(nsColor:.windowBackgroundColor)))
        let roleWindow = NSWindow(contentViewController:roles)
        roleWindow.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        let roleView = roles.view
        let roleRep = roleView.bitmapImageRepForCachingDisplay(in:roleView.bounds)!
        roleView.cacheDisplay(in:roleView.bounds,to:roleRep)
        try roleRep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/roles.png"))
        func roleClick(_ x:CGFloat,_ y:CGFloat) {
            for eventType in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event = NSEvent.mouseEvent(with:eventType,location:NSPoint(x:x,y:roleView.bounds.height-y),
                    modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:roleWindow.windowNumber,
                    context:nil,eventNumber:1,clickCount:1,pressure:1)!
                roleWindow.sendEvent(event)
                RunLoop.main.run(until:Date().addingTimeInterval(0.12))
            }
        }
        roleClick(104,364)
        RunLoop.main.run(until:Date().addingTimeInterval(0.4))
        guard let search = app.windows.filter({ $0.isVisible && $0 !== windows.inbox })
            .compactMap({ $0.firstResponder as? NSTextView }).first(where:{ $0.isFieldEditor })
        else { fatalError("项目搜索未聚焦") }
        search.insertText("演示项目",replacementRange:NSRange(location:0,length:0))
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        search.insertNewline(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.35))
        let presets = store.book.projects[folder.path]?.presets
        precondition(presets?.count == 5 && store.book.rules.count == 4,"新增角色独立保存到所选项目")
        guard let field = roleWindow.firstResponder as? NSTextView, field.isFieldEditor else { fatalError("新增后没有聚焦角色名") }
        field.selectAll(nil)
        field.insertText("设计师",replacementRange:field.selectedRange())
        RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        let saved = try storage.load()
        precondition(saved.projects[folder.path]?.presets?.last?.name == "设计师")
        roleClick(104,364)
        let more = try storage.load()
        precondition(more.projects[folder.path]?.presets?.count == 6 && more.rules.count == 4)
        roleView.cacheDisplay(in:roleView.bounds,to:roleRep)
        try roleRep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/project-roles.png"))
        print("通过 通用下点击新增、搜索项目、新建改名、同项目继续新增")
        func snapshotSettings(_ name:String) throws {
            RunLoop.main.run(until:Date().addingTimeInterval(0.6))
            roleView.cacheDisplay(in:roleView.bounds,to:roleRep)
            try roleRep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/" + name + ".png"))
        }
        roleClick(332,34)
        try snapshotSettings("connections")
        precondition(!store.connections.states.isEmpty || !store.connections.busy.isEmpty)
        roleClick(424,34)
        try snapshotSettings("updates")
        let shortcuts = NSHostingController(rootView:ShortcutSettings(manager:store.shortcuts)
            .frame(width:560,height:360).padding(24).background(Color(nsColor:.windowBackgroundColor)))
        let preferences = NSWindow(contentViewController:shortcuts)
        preferences.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        let settings = shortcuts.view
        let settingsRep = settings.bitmapImageRepForCachingDisplay(in:settings.bounds)!
        settings.cacheDisplay(in:settings.bounds,to:settingsRep)
        try settingsRep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/shortcuts.png"))
        func clickRecord() {
            let point = NSPoint(x:432,y:settings.bounds.height-48)
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:preferences.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                preferences.sendEvent(event)
                RunLoop.main.run(until:Date().addingTimeInterval(0.05))
            }
            precondition(store.shortcuts.onRecorded != nil,"点击应进入录制")
        }
        func sendKey(_ type:NSEvent.EventType,_ code:UInt16,_ flags:NSEvent.ModifierFlags) {
            let e = NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:preferences.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
            app.sendEvent(e)
            RunLoop.main.run(until:Date().addingTimeInterval(0.05))
        }
        let initialKeys = store.shortcuts.value
        clickRecord()
        sendKey(.keyDown,53,[])
        precondition(store.shortcuts.onRecorded == nil && store.shortcuts.value == initialKeys)
        clickRecord()
        sendKey(.flagsChanged,59,[.control])
        sendKey(.flagsChanged,58,[.control,.option])
        sendKey(.flagsChanged,63,[.control,.option,.function])
        sendKey(.flagsChanged,58,[.function,.control])
        sendKey(.flagsChanged,63,[])
        precondition(store.shortcuts.onRecorded == nil && store.shortcuts.value == initialKeys)
        settings.cacheDisplay(in:settings.bounds,to:settingsRep)
        try settingsRep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/recorded.png"))
        print("通过 原生点击录制、Esc 取消、松键结束，未保存不改变快捷键")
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
