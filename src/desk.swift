import SwiftUI

struct DispatchActivity {
    let message:String
    let date = Date()
}

@MainActor
final class Desk: ObservableObject {
    @Published private(set) var book: Notebook
    @Published private(set) var catalog = Catalog()
    @Published private(set) var activities: [UUID:DispatchActivity] = [:]
    @Published var selection: UUID?
    @Published var error = ""
    @Published var refreshing = false
    let shortcuts = ShortcutManager()
    var onQuick: () -> Void = {}
    private let storage: Storage
    private let queue = DispatchQueue(label:"local.personal.organize",qos:.utility)

    private let sorter: (String,[String]) -> [Part]

    init(storage: Storage, sorter: @escaping (String,[String]) -> [Part] = Bridge().sort) throws {
        self.sorter = sorter
        self.storage = storage
        var saved = try storage.load()
        saved.recover()
        try storage.save(saved)
        book = saved
    }

    func start() {
        refresh()
        for item in book.items.reversed() where item.stage == .sorting { organize(item) }
        let missing = book.items.filter { $0.title == nil && $0.stage != .sorting }
        guard !missing.isEmpty else { return }
        queue.async {
            let names = Bridge().titles(missing.map(\.text))
            guard !names.isEmpty else { return }
            DispatchQueue.main.async {
                self.update { book in
                    for (item,name) in zip(missing,names) {
                        guard let i = book.items.firstIndex(where:{ $0.id == item.id }),
                              book.items[i].title == nil, book.items[i].text == item.text else { continue }
                        book.items[i].rename(name)
                    }
                }
            }
        }
    }

    @discardableResult
    func update(_ change:(inout Notebook) -> Void) -> Bool {
        var next = book
        change(&next)
        do {
            try storage.save(next)
            book = next
            return true
        } catch {
            log.error("写入失败 · \(Thread.callStackSymbols.joined(separator:" "), privacy:.private)")
            self.error = "没有保存成功，请检查本机空间和权限。"
            return false
        }
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        queue.async {
            let live = Bridge().catalog()
            DispatchQueue.main.async {
                self.catalog = live
                self.refreshing = false
                self.update { book in
                    for path in live.paths where book.projects[path] == nil { book.projects[path] = Project() }
                }
            }
        }
    }

    func capture(_ text: String) -> Bool {
        guard !text.clean.isEmpty, update({ _ = $0.capture(text) }), let item = book.items.first else { return false }
        log.info("已保存随手记")
        organize(item)
        return true
    }

    private func organize(_ item: Item) {
        let names = Array(Set(book.projects.flatMap { [$0.key.basename,$0.value.alias] }.filter { !$0.isEmpty })).sorted()
        queue.async { [sorter] in
            let parts = sorter(item.original,names)
            DispatchQueue.main.async {
                self.update { $0.arrange(item.id,parts:parts) }
                log.info("整理完成 · \(parts.count) 项")
            }
        }
    }

    func edit(_ id:UUID, _ change:(inout Item) -> Void) {
        guard let i = book.items.firstIndex(where: { $0.id == id }) else { return }
        update { change(&$0.items[i]) }
    }

    func chooseFolder(_ id: UUID) {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.prompt = "关联项目"
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        guard Bridge.allowed(url.path) else { error = "请选择具体的项目目录。"; return }
        update { book in
            let project = book.projects[url.path] ?? Project()
            book.projects[url.path] = project
            if let i = book.items.firstIndex(where: { $0.id == id }) { book.items[i].select(url.path,project:project) }
        }
    }

    func confirm(_ item: Item, body:String) {
        guard !body.clean.isEmpty, let live = book.items.first(where: { $0.id == item.id }),
              !live.stage.busy, live.target == item.target, live.path == item.path, live.thread == item.thread else { return }
        if !item.thread.isEmpty && book.items.contains(where: { $0.stage.dispatching && $0.target == item.target && $0.thread == item.thread }) {
            error = "此会话正在处理另一项任务，请等它返回。"
            return
        }
        guard update({ $0.begin(item.id,body:body) }) else { return }
        if item.target.copyOnly {
            NSPasteboard.general.clearContents()
            let copied = NSPasteboard.general.setString(body,forType:.string)
            update { $0.finish(item.id,outcome:copied ? .copied : .failed("写入剪贴板失败")) }
            return
        }
        log.info("已确认发送 · \(item.target.rawValue)")
        DispatchQueue.global(qos:.userInitiated).async {
            let outcome = Bridge().send(item,body,onReceipt:{ number in
                DispatchQueue.main.async {
                    self.update { $0.receipt(item.id,number:number) }
                    if item.target == .codex { self.refresh() }
                }
            },onActivity:{ message in
                DispatchQueue.main.async {
                    guard let stage = self.book.items.first(where:{ $0.id == item.id })?.stage,
                          stage == .received || stage == .running else { return }
                    if stage == .received { self.update { $0.executing(item.id) } }
                    self.activities[item.id] = DispatchActivity(message:message)
                }
            })
            DispatchQueue.main.async {
                self.activities[item.id] = nil
                self.update { $0.finish(item.id,outcome:outcome) }
                if item.target == .codex { self.refresh() }
            }
        }
    }
}
