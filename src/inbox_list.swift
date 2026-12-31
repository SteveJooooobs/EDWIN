import Foundation
import CoreGraphics

enum SectionFilter: String, CaseIterable {
    case all = "全部", pending = "待推进", review = "待验收", done = "已完成"
    case paused = "搁置", working = "处理中"
    static let shortcuts:[Self] = [.all,.pending,.review,.done]
    var stage:Stage? {
        switch self {
        case .all: return nil
        case .pending: return .inbox
        case .paused: return .paused
        case .working: return .working
        case .review: return .review
        case .done: return .done
        }
    }

    func matches(_ stage:Stage) -> Bool {
        switch self {
        case .all: return true
        case .pending: return stage == .inbox || stage == .sorting
        case .review,.done,.paused,.working: return self.stage == stage
        }
    }
}

enum InboxRange: Hashable {
    case today, week, month, quarter, all, date(Date)
    var label:String {
        switch self {
        case .today: return "今天"
        case .week: return "最近 7 天"
        case .month: return "最近 30 天"
        case .quarter: return "最近 90 天"
        case .all: return "全部日期"
        case .date(let date): return date.formatted(.dateTime.year().month().day())
        }
    }

    func interval(now:Date, calendar:Calendar) -> Range<Date>? {
        let today = calendar.startOfDay(for:now)
        let tomorrow = calendar.date(byAdding:.day,value:1,to:today)!
        switch self {
        case .all: return nil
        case .today: return today..<tomorrow
        case .date(let date):
            let start = calendar.startOfDay(for:date)
            return start..<calendar.date(byAdding:.day,value:1,to:start)!
        case .week, .month, .quarter:
            let days = self == .week ? 7 : self == .month ? 30 : 90
            return calendar.date(byAdding:.day,value:1-days,to:today)!..<tomorrow
        }
    }
}

struct InboxBatch: Identifiable {
    let id: UUID
    let original: String
    let date: Date
    var tasks: [Item]
    var isGroup:Bool { tasks.count > 1 || tasks.first?.isSubtask == true }
    var remaining:[Item] { tasks.filter { $0.stage != .done || $0.pinnedAt != nil } }
    var completed:[Item] { tasks.filter { $0.stage == .done && $0.pinnedAt == nil } }
    var showsHeader:Bool { tasks.count > 1 || (isGroup && tasks.first?.captureTitle != nil) }
    var heading:String {
        guard let first = tasks.first else { return "" }
        if !isGroup { return first.cardHeading }
        if let title = first.captureTitle { return title }
        return tasks.count > 1 ? String(original.clean.prefix(14)) : first.heading
    }
}

struct InboxDay: Identifiable {
    let id: Date
    let batches: [InboxBatch]
    var count:Int { batches.reduce(0) { $0 + $1.tasks.count } }
}

struct ColumnSections {
    var pinned:[InboxBatch] = []
    let days:[InboxDay]
    var finished:[InboxBatch] = []

    init(days:[InboxDay],foldDone:Bool) {
        var active:[InboxDay] = []
        for day in days {
            var batches:[InboxBatch] = []
            for var batch in day.batches {
                if batch.tasks.contains(where:{ $0.pinnedAt != nil }) {
                    batch.tasks.sort { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
                    pinned.append(batch)
                } else if foldDone && batch.remaining.isEmpty {
                    finished.append(batch)
                } else {
                    batches.append(batch)
                }
            }
            if !batches.isEmpty { active.append(InboxDay(id:day.id,batches:batches)) }
        }
        pinned.sort { ($0.tasks.first?.pinnedAt ?? .distantPast) > ($1.tasks.first?.pinnedAt ?? .distantPast) }
        self.days = active
    }
}

struct InboxList {
    let items: [Item]
    private let calendar: Calendar
    var days:[InboxDay] { grouped(items) }
    private let matches: [Item]
    private let pending: [Item]
    private let done:[Item]
    private let byCompletion:Bool
    var unseen:Set<UUID> { Set(done.filter { $0.completionUnseen == true }.map(\.id)) }

    init(items:[Item], range:InboxRange, filter:SectionFilter, query:String, now:Date, calendar:Calendar = .current) {
        self.calendar = calendar
        let interval = range.interval(now:now,calendar:calendar)
        let term = query.clean
        let searched = items.filter { item in
            guard item.deletedAt == nil else { return false }
            return term.isEmpty || [item.captureTitle ?? "",item.heading,item.text,item.original,item.linkedPath.basename].contains { $0.localizedCaseInsensitiveContains(term) }
        }
        matches = searched.filter { interval?.contains($0.groupDate) ?? true }
        pending = searched.filter { SectionFilter.pending.matches($0.stage) }
        done = searched.filter { $0.stage == .done }
        byCompletion = filter == .done
        if filter == .done {
            self.items = done.sorted { ($0.completedAt ?? $0.date) > ($1.completedAt ?? $1.date) }
        } else {
            let visible = filter == .pending ? pending : matches.filter { filter.matches($0.stage) }
            self.items = visible.sorted { $0.groupDate > $1.groupDate }
        }
    }

    func days(for kind:Kind) -> [InboxDay] {
        grouped(items.filter { $0.category == kind })
    }

    private func grouped(_ items:[Item]) -> [InboxDay] {
        var batches: [InboxBatch] = []
        var indices: [UUID:Int] = [:]
        for item in items {
            let id = item.captureID ?? item.id
            if let index = indices[id] {
                batches[index].tasks.append(item)
            } else {
                indices[id] = batches.count
                batches.append(InboxBatch(id:id,original:item.original,date:byCompletion ? item.completedAt ?? item.date : item.groupDate,tasks:[item]))
            }
        }
        let groups = Dictionary(grouping:batches) { calendar.startOfDay(for:$0.date) }
        return groups.keys.sorted(by:>).map { InboxDay(id:$0,batches:groups[$0]!) }
    }

    func count(_ filter:SectionFilter) -> Int {
        if filter == .done { return done.count }
        return filter == .pending ? pending.count : matches.lazy.filter { filter.matches($0.stage) }.count
    }
}

struct BoardDrag {
    static let stretchRatio:CGFloat = 0.17
    let batch:InboxBatch
    let source:Kind
    let start:CGRect
    var frame:CGRect
    enum Edge { case left, right }
    private(set) var dock:Kind?
    private(set) var edge:Edge = .left
    private(set) var departed = false
    private(set) var lane:CGRect?
    var target:Kind? { dock == source ? nil : dock }
    private(set) var released = false
    var neighborOffset:CGSize {
        guard lane == nil && pull != .zero else { return .zero }
        let body = bodyFrame
        return CGSize(width:(body.minX-start.minX)/8,height:(body.minY-start.minY)/8)
    }

    var bodyFrame:CGRect {
        guard let lane else {
            // 起步时磁力最强，接近脱开点时逐渐放松。
            let progress = hypot(pull.width,pull.height) / max(1,start.width * Self.stretchRatio)
            let resistance = 0.62 - 0.16 * progress * progress
            return frame.offsetBy(dx:pull.width*resistance,dy:pull.height*resistance)
        }
        let width = lane.width - 32
        let wall = edge == .right ? lane.maxX-width : lane.minX
        return CGRect(x:wall-pull.width,y:frame.minY+pull.height*0.40,width:width,height:frame.height)
    }
    var child:UUID?
    var grabY:CGFloat = 0
    var pull = CGSize.zero
    private(set) var entryY:CGFloat = 0

    static func accepts(_ card:CGRect,in column:CGRect,held:Bool) -> Bool {
        let overlap = card.intersection(column)
        guard !overlap.isNull, card.width > 0, card.height > 0 else { return false }
        let fraction = overlap.width * overlap.height / (card.width * card.height)
        return held ? fraction > 0.70 : fraction >= 0.80
    }

    static func column(_ kind:Kind,size:CGSize) -> CGRect {
        let width = size.width / 3
        let index:CGFloat = kind == .task ? 0 : kind == .idea ? 1 : 2
        return CGRect(x:index*width,y:0,width:width,height:size.height)
    }

    mutating func move(_ delta:CGSize,in size:CGSize,reduced:Bool) {
        let previousX = frame.midX
        frame = start.offsetBy(dx:delta.width,dy:delta.height)
        // 过高的展开组按手指所在的可见部分判断，吸附变形不影响命中范围。
        var hit = frame
        if frame.height > size.height {
            hit.size.height = size.height
            hit.origin.y += min(max(0,grabY-size.height/2),frame.height-size.height)
        }
        let previous = dock
        if !departed && !Self.accepts(hit,in:Self.column(source,size:size),held:true) {
            departed = true
        }
        dock = Kind.allCases.first {
            ($0 != source || departed) && Self.accepts(hit,in:Self.column($0,size:size),held:previous == $0)
        }
        // 只在重新进栏时改变吸附边，回程不依赖最初的出发栏。
        if dock != previous {
            edge = frame.midX > previousX ? .right : .left
            entryY = frame.midY
        }
        lane = nil
        pull = .zero
        guard !reduced else { return }
        let limit = start.width * Self.stretchRatio
        // 脱开和回吸使用不同的距离，避免在临界点反复跳动。
        let distance = hypot(delta.width,delta.height)
        if distance > limit { released = true }
        else if distance < limit*0.6 { released = false }
        if let dock {
            let column = Self.column(dock,size:size)
            lane = column
            let direction:CGFloat = edge == .right ? 1 : -1
            let bound = min(limit,(column.width-32)*Self.stretchRatio)
            entryY = min(frame.midY+bound,max(frame.midY-bound,entryY))
            let dy = entryY-frame.midY
            let extensionX = 1.3 * max(8,16 + direction*(column.midX-frame.midX)*0.22)
            let factor = bound / max(bound,hypot(extensionX,dy))
            pull = CGSize(width:direction*extensionX*factor,height:dy*factor)
        } else if !released {
            pull = CGSize(width:-delta.width,height:-delta.height)
        }
    }
}
