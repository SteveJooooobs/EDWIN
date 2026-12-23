import Foundation

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var basename: String { (self as NSString).lastPathComponent }
}

enum Kind: String, Codable, CaseIterable {
    case task = "任务", idea = "点子", thought = "想法"

    static func introduction(_ text:String) -> Kind? {
        let prefix = String(text.clean.prefix(80).filter { !$0.isWhitespace })
        let opening = #"^(?:(?:这(?:个)?是|我(?:又|突然)?有|我(?:突然)?想到|记下?|新增|添加)(?:针对[^，。；;：:]{1,40}的|我的?)?(?:一个|个)?(?:新的?|临时的?|小)?(?:任务|点子|想法)|(?:任务|点子|想法)(?=[，,：:。]|$))"#
        guard let range = prefix.range(of:opening,options:.regularExpression) else { return nil }
        return Kind(rawValue:String(prefix[range].suffix(2)))
    }
}

enum Stage: String, Codable, CaseIterable {
    case sorting = "整理中", inbox = "待决定", sending = "发送中", waiting = "已接收"
    case received = "Codex 已接收", running = "执行中"
    case review = "待验收", failed = "发送失败", unknown = "待核实", paused = "搁置", done = "已完成"
    var title:String { self == .inbox ? "待办" : rawValue }
    var dispatching: Bool { self == .sending || self == .received || self == .running }
    var busy: Bool { self == .sorting || dispatching }
}
enum Role: String, Codable, CaseIterable {
    case manager = "项目经理", developer = "开发", tester = "测试", user = "用户"
}
enum Destination: String, Codable, CaseIterable {
    case codex = "Codex", orca = "Orca · Codex", manual = "Orca", claude = "远程 Claude", dsh = "DSH"
    var copyOnly: Bool { self != .codex && self != .orca }
}
enum Priority: String, Codable, CaseIterable { case normal = "普通", urgent = "紧急", low = "稍后" }

struct Project: Codable {
    var background = ""
    var owner = Destination.codex
    var thread = ""
    var alias = ""
}

struct Entry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let path: String
    let role: Role
    let target: Destination
    var thread: String
    let body: String
    var state: Stage
    var result = ""
    var receipt: String?
}

struct Item: Codable, Identifiable {
    var id = UUID()
    var captureID: UUID?
    let original: String
    var date = Date()
    var text: String
    var stage = Stage.sorting
    var path = ""
    var role = Role.developer
    var target = Destination.codex
    var thread = ""
    var priority = Priority.normal
    var ui = false
    var offline = false
    var history: [Entry] = []
    var kind: Kind?
    var title:String?
    var captureTitle:String?
    var customTitle:String?
    var heading:String {
        if let customTitle { return customTitle }
        if let title, !title.clean.isEmpty { return title }
        let first = text.split(whereSeparator:{ "，。；！？,;\n".contains($0) }).first
        let fallback = first.map(String.init)?.clean ?? text.clean
        return fallback.isEmpty ? category.rawValue : String(fallback.prefix(14))
    }

    mutating func rename(_ name:String) {
        let line = name.split(whereSeparator: \.isNewline).joined(separator:" ").clean
        if !line.isEmpty { customTitle = line }
    }

    mutating func setCaptureTitle(_ value:String?) {
        let words = (value ?? "").replacingOccurrences(of:"｜",with:"|")
            .components(separatedBy:"|").map(\.clean).filter { !$0.isEmpty }
        if !words.isEmpty { captureTitle = words.joined(separator:"|") }
    }

    var category: Kind { kind ?? Kind.introduction(original) ?? .task }

    mutating func select(_ path: String, project: Project?) {
        self.path = path
        target = project?.owner ?? .codex
        thread = project?.thread ?? ""
    }

    mutating func record(_ content: String, stage: Stage) {
        history.append(Entry(path: path, role: role, target: target, thread: thread, body: "", state: stage, result: content))
        self.stage = stage
    }
}

struct Arrangement:Decodable {
    var captureTitle:String?
    var items:[Part] = []
}

struct Part: Codable {
    let text: String
    let project: String
    let ui: Bool
    var kind: Kind?
    var title:String?
}

enum Outcome {
    case reply(String, String), failed(String), unknown(String), accepted(String), copied
}

struct Notebook: Codable {
    var items: [Item] = []
    var projects: [String: Project] = [:]
    var common = ""
    var design = "先明确用户目标与操作路径。主操作清晰，低频设置按需展开，去掉重复提示。16 列栅格，同列左对齐，间距按 8 的倍数。保留可访问名称和危险操作后果。按真实场景检查易用性。"
    var rules: [Role:String] = [
        .manager: "梳理用户反馈，区分已知事实和待确认问题，给出开发任务及验收条件。",
        .developer: "落实需求，验证关键路径，回填修改记录和待测项。",
        .tester: "根据修正记录和验收条件复测，说明步骤、结果与遗留问题，不改代码。",
        .user: "从实际使用者视角试用，指出看不懂、操作费力或不符合场景的地方，不改代码。"
    ]

    mutating func capture(_ raw: String) -> UUID? {
        guard !raw.clean.isEmpty else { return nil }
        var item = Item(original:raw, text:raw.clean)
        item.captureID = item.id
        items.insert(item, at:0)
        return item.id
    }

    mutating func moveBatch(_ captureID:UUID,to kind:Kind) {
        for i in items.indices where (items[i].captureID ?? items[i].id) == captureID {
            items[i].kind = kind
        }
    }

    func match(_ name: String) -> String {
        guard !name.clean.isEmpty else { return "" }
        let matches = projects.keys.filter { $0.basename.lowercased() == name.clean.lowercased() || projects[$0]?.alias.lowercased() == name.clean.lowercased() }
        return matches.count == 1 ? matches[0] : ""
    }

    mutating func arrange(_ id: UUID, parts: [Part],captureTitle:String? = nil) {
        guard let index = items.firstIndex(where: { $0.id == id && $0.stage == .sorting }) else { return }
        let original = items[index]
        let valid = parts.filter { !$0.text.clean.isEmpty }
        let segments = original.original.replacingOccurrences(
            of:#"[。！？!?，,]\s*(?=这(?:个)?是|我(?:又|突然)?有(?:一个|个)|我(?:突然)?想到(?:一个|个))"#,
            with:"\n",options:.regularExpression)
        let fallback = segments.components(separatedBy: CharacterSet(charactersIn:"；;\n"))
            .map(\.clean).filter { !$0.isEmpty }.map { Part(text:$0, project:"", ui:false) }
        let tasks = valid.isEmpty ? (fallback.isEmpty ? [Part(text:original.original, project:"", ui:false)] : fallback) : valid
        let cues = fallback.map { Kind.introduction($0.text) }
        let explicit = Set(cues.compactMap { $0 })
        let shared:Kind? = explicit.isEmpty ? .task : (explicit.count == 1 ? cues.first ?? nil : nil)
        let replacements = tasks.enumerated().map { offset, part in
            var item = original
            if offset > 0 { item.id = UUID() }
            item.text = part.text.clean
            if offset > 0 { item.customTitle = nil }
            if offset > 0 || original.title == nil { item.title = part.title?.clean }
            item.setCaptureTitle(captureTitle)
            let intro = cues.count == tasks.count ? cues[offset] : nil
            item.kind = original.kind ?? intro ?? shared ?? part.kind ?? .task
            item.ui = part.ui
            item.stage = .inbox
            item.offline = valid.isEmpty
            let path = match(part.project)
            item.select(path, project: projects[path])
            return item
        }
        items.replaceSubrange(index...index, with: replacements)
    }

    func prompt(_ item: Item) -> String {
        let project = projects[item.path]
        var lines = ["角色 · " + item.role.rawValue, rules[item.role] ?? "", common]
        if !item.path.isEmpty { lines += ["项目 · " + item.path, project?.background ?? ""] }
        if item.ui && item.role != .tester { lines.append("产品设计要求\n" + design) }
        lines.append("当前任务\n" + item.text)
        let previous = item.history.filter { $0.path == item.path && !$0.result.isEmpty && $0.state == .review }.suffix(4)
        if !previous.isEmpty {
            lines.append("相关交接记录\n" + previous.map { $0.role.rawValue + " · " + $0.result }.joined(separator:"\n"))
        }
        return lines.filter { !$0.clean.isEmpty }.joined(separator:"\n\n")
    }

    mutating func begin(_ id: UUID, body: String) {
        guard let i = items.firstIndex(where: { $0.id == id && !$0.stage.busy }) else { return }
        let item = items[i]
        items[i].history.append(Entry(path:item.path, role:item.role, target:item.target, thread:item.thread, body:body, state:.sending))
        items[i].stage = .sending
    }

    mutating func receipt(_ id:UUID, number:String) {
        guard let i = items.firstIndex(where: { $0.id == id && $0.stage == .sending }),
              let j = items[i].history.indices.last else { return }
        if items[i].target == .codex {
            items[i].stage = .received
            items[i].history[j].state = .received
            items[i].history[j].thread = number
            items[i].thread = number
        } else {
            items[i].history[j].receipt = number
        }
    }

    mutating func executing(_ id:UUID) {
        guard let i = items.firstIndex(where: { $0.id == id && $0.stage == .received }),
              let j = items[i].history.indices.last else { return }
        items[i].stage = .running
        items[i].history[j].state = .running
    }

    mutating func finish(_ id: UUID, outcome: Outcome) {
        guard let i = items.firstIndex(where: { $0.id == id && $0.stage.dispatching }),
              var entry = items[i].history.popLast() else { return }
        switch outcome {
        case let .reply(result, thread):
            entry.result = result
            entry.state = .review
            if !thread.isEmpty {
                entry.thread = thread
                items[i].thread = thread
            }
        case .failed(let message): entry.state = .failed; entry.result = message
        case .unknown(let message): entry.state = .unknown; entry.result = message
        case .accepted(let message): entry.state = .waiting; entry.result = message
        case .copied: entry.state = .unknown; entry.result = "已复制，需手动转发"
        }
        items[i].stage = entry.state
        items[i].history.append(entry)
    }

    mutating func recover() {
        // 旧版拆分时复制了完整时间戳和原文，首个子任务沿用了录入时的编号。
        struct Source: Hashable {
            let date: Date
            let text: String
        }
        var originals: [Source:UUID] = [:]
        for i in items.indices where items[i].captureID == nil {
            let key = Source(date:items[i].date, text:items[i].original)
            let id = originals[key] ?? items[i].id
            originals[key] = id
            items[i].captureID = id
        }

        for item in items where item.stage.dispatching {
            finish(item.id, outcome:.unknown("上次发送中断，请先核对接收方记录"))
        }
    }
}
