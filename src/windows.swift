import SwiftUI
import Carbon

enum Product {
    static let name = "EDWIN"
    static let quick = name + " 随手记"
    static let inbox = name + " 收件箱"
}

final class CaptureInput: NSTextView {
    var onSave: () -> Void = {}

    override func keyDown(with event:NSEvent) {
        let modifiers = event.modifierFlags.intersection([.shift,.command,.control,.option])
        guard event.keyCode == kVK_Return, !hasMarkedText(), modifiers.isEmpty || modifiers == .shift else {
            super.keyDown(with:event)
            return
        }
        if modifiers == .shift { insertNewline(nil) }
        else if !event.isARepeat { onSave() }
    }
}

final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class InboxSearchField:NSSearchField,NSSearchFieldDelegate {
    var change:(String) -> Void = { _ in }
    var focus:(Bool) -> Void = { _ in }
    override var canBecomeKeyView:Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        (window as? InboxWindow)?.searchField = self
    }

    override func mouseDown(with event:NSEvent) {
        if currentEditor() == nil && stringValue.isEmpty {
            window?.makeFirstResponder(self)
        } else { super.mouseDown(with:event) }
    }

    override func becomeFirstResponder() -> Bool {
        let ready = super.becomeFirstResponder()
        if ready { focus(true) }
        return ready
    }

    func controlTextDidChange(_ obj:Notification) { change(stringValue) }
    func controlTextDidEndEditing(_ obj:Notification) { focus(false) }
}

struct InboxSearch:NSViewRepresentable {
    @Binding var text:String
    @Binding var focused:Bool

    func makeNSView(context:Context) -> InboxSearchField {
        let field = InboxSearchField()
        field.delegate = field
        field.change = { text = $0 }
        field.focus = { focused = $0 }
        field.setAccessibilityLabel("搜索标题、正文或项目")
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return field
    }

    func updateNSView(_ field:InboxSearchField,context:Context) {
        if field.stringValue != text,(field.currentEditor() as? NSTextView)?.hasMarkedText() != true { field.stringValue = text }
        field.placeholderString = focused ? "搜索" : ""
    }
}

final class InboxWindow: NSWindow {
    weak var searchField:InboxSearchField?

    override func resignKey() {
        if searchField?.currentEditor() != nil { makeFirstResponder(nil) }
        super.resignKey()
    }

    static let standardWidth:CGFloat = 1056

    override func sendEvent(_ event:NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown,
           let field = searchField, field.currentEditor() != nil,
           !field.bounds.contains(field.convert(event.locationInWindow,from:nil)) {
            makeFirstResponder(nil)
        }
        if event.type == .leftMouseDown, let editor = firstResponder as? NSTextView,
           editor.isEditable, !editor.isFieldEditor {
            let area = editor.enclosingScrollView ?? editor
            if !area.visibleRect.contains(area.convert(event.locationInWindow,from:nil)) {
                makeFirstResponder(nil)
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class Windows: NSObject, NSTextViewDelegate {
    let store: Desk
    let inbox = InboxWindow(contentRect:NSRect(x:0,y:0,width:InboxWindow.standardWidth,height:704),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
    let panel = CapturePanel(contentRect:NSRect(x:0,y:0,width:576,height:240),styleMask:[.titled,.fullSizeContentView,.nonactivatingPanel],backing:.buffered,defer:false)
    let input = CaptureInput()
    private var previous: NSRunningApplication?
    private let notice = NSTextField(labelWithString:"")

    init(store:Desk) {
        self.store = store
        super.init()
        store.hasQuickDraft = { [weak self] in self?.input.string.isEmpty == false }
        inbox.title = Product.name
        inbox.isReleasedWhenClosed = false
        inbox.contentMinSize = NSSize(width:928,height:584)
        inbox.contentView = NSHostingView(rootView:Inbox(desk:store,shortcuts:store.shortcuts).background(Color(nsColor:.windowBackgroundColor)))
        inbox.center()
        inbox.setFrameAutosaveName("收件箱")
        panel.title = Product.quick
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let label = NSTextField(labelWithString:Product.quick)
        label.font = .systemFont(ofSize:16,weight:.semibold)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        input.isRichText = false
        input.drawsBackground = false
        input.font = .systemFont(ofSize:17)
        input.textColor = .labelColor
        input.isVerticallyResizable = true
        input.isHorizontallyResizable = false
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.textContainer?.lineFragmentPadding = 0
        input.textContainer?.containerSize = NSSize(width:528,height:CGFloat.greatestFiniteMagnitude)
        input.delegate = self
        input.onSave = { [weak self] in self?.save() }
        input.setAccessibilityLabel("随手记正文")
        scroll.documentView = input
        let saveButton = NSButton(title:"保存  ↩",target:self,action:#selector(save))
        saveButton.toolTip = "回车保存，Shift + 回车换行"
        saveButton.bezelStyle = .rounded
        let cancel = NSButton(title:"收起",target:self,action:#selector(hide))
        cancel.keyEquivalent = "\u{1b}"
        notice.textColor = .systemRed
        let actions = NSStackView(views:[notice,NSView(),cancel,saveButton])
        actions.spacing = 8
        let stack = NSStackView(views:[label,scroll,actions])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top:24,left:24,bottom:24,right:24)
        stack.frame = NSRect(x:0,y:0,width:576,height:240)
        panel.contentView = stack
        NSLayoutConstraint.activate([scroll.widthAnchor.constraint(equalTo:stack.widthAnchor,constant:-48),actions.widthAnchor.constraint(equalTo:scroll.widthAnchor)])
        panel.initialFirstResponder = input
        store.onQuick = { [weak self] in self?.quick() }
    }

    func enableShortcuts() {
        store.shortcuts.onQuick = { [weak self] in
            guard let self else { return }
            if panel.isKeyWindow { hide() }
            else { quick() }
        }
        store.shortcuts.onInbox = { [weak self] in
            guard let self else { return }
            if inbox.isKeyWindow { inbox.orderOut(nil) }
            else { showInbox() }
        }
        if let warning = store.shortcuts.start() { store.error = warning }
    }

    @objc func showInbox() {
        if panel.isVisible { panel.orderOut(nil); previous = nil }
        if inbox.isMiniaturized { inbox.deminiaturize(nil) }
        NSApp.activate()
        inbox.makeKeyAndOrderFront(nil)
    }

    @objc func quick() {
        if !NSApp.isActive { previous = NSWorkspace.shared.frontmostApplication }
        else if !panel.isKeyWindow { previous = nil }
        if let screen = NSScreen.screens.first(where:{ NSMouseInRect(NSEvent.mouseLocation,$0.frame,false) }) ?? NSScreen.main {
            panel.setFrameOrigin(NSPoint(x:screen.visibleFrame.midX - panel.frame.width/2,y:screen.visibleFrame.midY - panel.frame.height/2 + 80))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(input)
        log.info("随手记已唤起，输入焦点 \(self.panel.isKeyWindow && self.panel.firstResponder === self.input)")
    }

    @objc func save() {
        guard !input.string.clean.isEmpty else { notice.stringValue = "先写点内容"; return }
        guard store.capture(input.string) else { notice.stringValue = store.error; return }
        input.string = ""
        input.undoManager?.removeAllActions()
        hide()
    }

    @objc func hide() {
        notice.stringValue = ""
        panel.orderOut(nil)
        previous?.activate(options:[])
        previous = nil
    }

    func textView(_ textView:NSTextView, doCommandBy commandSelector:Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { hide(); return true }
        return false
    }
}
