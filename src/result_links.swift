import SwiftUI

enum ResultLinks {
    // 先匹配整段 Markdown，避免把链接目标里的路径再次识别成正文。
    private static let pattern = try! NSRegularExpression(pattern:
        #"\[([^\]\n]+)\]\((?:<([^>\n]+)>|((?:[^()\n]|\([^()\n]*\))+))\)|`([^`\n]+)`|<([^<>\n]+)>|(?<![A-Za-z0-9_:])(?:https?://|file:///|~/|\.\.?/|/)[^\s`<>\"“”‘’。，；、！？：）】\]]+"#)

    static func render(_ text:String,project:String) -> NSAttributedString {
        let source = text as NSString
        let value = NSMutableAttributedString(string:text,attributes:[
            .font:NSFont.systemFont(ofSize:NSFont.systemFontSize),.foregroundColor:NSColor.labelColor
        ])
        let matches = pattern.matches(in:text,range:NSRange(location:0,length:source.length))
        for match in matches.reversed() {
            func group(_ index:Int) -> String? {
                let range = match.range(at:index)
                return range.location == NSNotFound ? nil : source.substring(with:range)
            }
            let title = group(1)
            let wrapped = group(2) ?? group(3) ?? group(4) ?? group(5)
            var range = match.range
            var path = wrapped ?? source.substring(with:range)
            if wrapped == nil {
                while let last = path.last, ".,;)".contains(last) {
                    path.removeLast()
                    range.length -= 1
                }
            }
            guard let url = target(path,project:project,explicit:title != nil) else { continue }
            let label = title ?? path
            value.replaceCharacters(in:range,with:label)
            value.addAttributes([.link:url,.toolTip:url.isFileURL ? url.path : url.absoluteString],
                                range:NSRange(location:range.location,length:label.utf16.count))
        }
        return value
    }

    private static func target(_ raw:String,project:String,explicit:Bool) -> URL? {
        if let url = URL(string:raw), let scheme = url.scheme?.lowercased() {
            if ["http","https"].contains(scheme), url.host != nil { return url }
            guard url.isFileURL, ["","localhost"].contains(url.host ?? ""), url.path.hasPrefix("/") else { return nil }
            return url
        }
        guard !raw.isEmpty, !raw.hasPrefix("//"), !raw.hasPrefix("#") else { return nil }
        let path = (raw as NSString).expandingTildeInPath
        guard path.hasPrefix("/") || !project.isEmpty else { return nil }
        let base = URL(fileURLWithPath:project.isEmpty ? "/" : project,isDirectory:true)
        let file = URL(fileURLWithPath:path,relativeTo:base).absoluteURL
        if FileManager.default.fileExists(atPath:file.path) { return file }
        guard let url = URL(string:path,relativeTo:base)?.absoluteURL, url.isFileURL,
              explicit || FileManager.default.fileExists(atPath:url.path) else { return nil }
        return url
    }

    static func usesBrowser(_ url:URL) -> Bool {
        url.isFileURL && ["html","htm","xhtml"].contains(url.pathExtension.lowercased())
    }
}

struct ResultText: NSViewRepresentable {
    let entry:Entry

    func makeNSView(context:Context) -> ResultTextView {
        let view = ResultTextView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.linkTextAttributes = [.foregroundColor:NSColor.linkColor,.underlineStyle:NSUnderlineStyle.single.rawValue]
        return view
    }

    func updateNSView(_ view:ResultTextView,context:Context) {
        guard view.entryID != entry.id || view.source != entry.result else { return }
        view.entryID = entry.id
        view.source = entry.result
        view.textStorage?.setAttributedString(ResultLinks.render(entry.result,project:entry.path))
        view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal:ProposedViewSize,nsView view:ResultTextView,context:Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let container = view.textContainer, let layout = view.layoutManager else { return nil }
        container.containerSize = NSSize(width:width,height:CGFloat.greatestFiniteMagnitude)
        layout.ensureLayout(for:container)
        return CGSize(width:width,height:ceil(layout.usedRect(for:container).height))
    }
}

final class ResultTextView: NSTextView {
    var entryID:UUID?
    var source = ""

    override func clicked(onLink link:Any,at charIndex:Int) {
        if let url = link as? URL { openTarget(url) }
    }

    override func menu(for event:NSEvent) -> NSMenu? {
        guard let layout = layoutManager, let container = textContainer else { return super.menu(for:event) }
        let location = convert(event.locationInWindow,from:nil)
        let point = NSPoint(x:location.x-textContainerOrigin.x,y:location.y-textContainerOrigin.y)
        let glyph = layout.glyphIndex(for:point,in:container)
        guard glyph < layout.numberOfGlyphs,
              layout.boundingRect(forGlyphRange:NSRange(location:glyph,length:1),in:container).contains(point),
              let url = textStorage?.attribute(.link,at:layout.characterIndexForGlyph(at:glyph),effectiveRange:nil) as? URL
        else { return super.menu(for:event) }
        let menu = NSMenu()
        func add(_ title:String,_ action:Selector) {
            let item = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            item.target = self
            item.representedObject = url
        }
        add("直接打开",#selector(openLinkItem))
        if url.isFileURL { add("在 Finder 中显示",#selector(revealLinkItem)) }
        add(url.isFileURL ? "复制路径" : "复制链接",#selector(copyLinkItem))
        return menu
    }

    @objc private func openLinkItem(_ sender:NSMenuItem) {
        if let url = sender.representedObject as? URL { openTarget(url) }
    }

    @objc private func revealLinkItem(_ sender:NSMenuItem) {
        guard let url = sender.representedObject as? URL, available(url) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func copyLinkItem(_ sender:NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.isFileURL ? url.path : url.absoluteString,forType:.string)
    }

    private func openTarget(_ url:URL) {
        guard available(url) else { return }
        let workspace = NSWorkspace.shared
        if ResultLinks.usesBrowser(url) {
            guard let browser = workspace.urlForApplication(toOpen:URL(string:"https://example.com")!) else {
                showError("未找到默认浏览器",url)
                return
            }
            workspace.open([url],withApplicationAt:browser,configuration:.init()) { [weak self] _,error in
                if error != nil { DispatchQueue.main.async { self?.showError("浏览器无法打开此文件",url) } }
            }
        } else if !workspace.open(url) {
            showError("无法打开此链接",url)
        }
    }

    private func available(_ url:URL) -> Bool {
        if !url.isFileURL || FileManager.default.fileExists(atPath:url.path) { return true }
        showError("文件已移动或不存在",url)
        return false
    }

    private func showError(_ message:String,_ url:URL) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = url.isFileURL ? url.path : url.absoluteString
        alert.beginSheetModal(for:window)
    }
}
