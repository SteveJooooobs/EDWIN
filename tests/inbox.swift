import Foundation
import CoreGraphics

@main
struct InboxCheck {
    static func main() throws {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        let now = calendar.date(from:DateComponents(year:2026,month:12,day:23,hour:12))!
        if Stage.manual.map(\.title) != ["待办","搁置","处理中","待验收","已完成"] {
            print("失败 三点菜单和详情需要五种手动状态")
            exit(1)
        }
        let today = calendar.startOfDay(for:now)
        func day(_ offset:Int) -> Date { calendar.date(byAdding:.day,value:offset,to:today)! }

        var book = Notebook()
        let note = "原文甲；原文乙"
        let id = book.capture(note)!
        book.arrange(id,parts:[Part(text:"调整导出",project:""),Part(text:"查订单",project:"")],captureTitle:"青松 | 表格回填")
        let other = book.capture(note)!
        book.arrange(other,parts:[Part(text:"再次记录",project:"")])
        for i in book.items.indices { book.items[i].date = now }
        precondition(book.items[0].captureID != book.items[1].captureID)
        precondition(book.items[1].captureID == book.items[2].captureID)
        book.items[1].stage = .review
        book.items[2].path = "/sample/青松"
        book.items += [
            Item(original:"昨天",date:today.addingTimeInterval(-1),text:"昨天",stage:.paused),
            Item(original:"第七天",date:day(-6),text:"临界",stage:.inbox),
            Item(original:"第八天",date:day(-6).addingTimeInterval(-1),text:"更早",stage:.done),
            Item(original:"更久",date:day(-93),text:"历史",stage:.paused)
        ]
        book.recover()
        func list(_ range:InboxRange = .week, _ filter:SectionFilter = .all, _ query:String = "") -> InboxList {
            InboxList(items:book.items,range:range,filter:filter,query:query,now:now,calendar:calendar)
        }
        precondition(list(.all,.paused).items.map(\.text) == ["昨天","历史"])
        precondition(list(.week,.paused).items.map(\.text) == ["昨天"])
        precondition(list(.all,.working).items.isEmpty)
        let recent = list()
        precondition(recent.days.map(\.id) == [today,day(-1),day(-6)])
        precondition(recent.days[0].batches.count == 2 && recent.days[0].count == 3)
        precondition(list(.today).items.count == 3 && list(.month).items.count == 6 && list(.all).items.count == 7)
        precondition(list(.date(day(-7))).items.first?.text == "更早")
        precondition(list(.date(day(-8))).days.isEmpty)
        print("通过 自然日边界、任意日、最近七天、长范围和日期倒序")
        let pending = list(.week,.pending)
        precondition(pending.items.count == 3 && pending.items.allSatisfy { $0.stage == .inbox })
        precondition(pending.count(.review) == 1 && pending.count(.all) == 5)
        precondition(list(.today,.pending,"青松").items.map(\.text) == ["查订单"])
        precondition(list(.today,.review,"原文甲").items.map(\.text) == ["调整导出"])
        precondition(list(.week,.all,"查订单").days[0].batches[0].id == id)
        print("通过 状态计数、任务和原文搜索、项目搜索、同文不同批及筛选后父项稳定")
        book.items.append(Item(original:"遗留",date:day(-180),text:"半年前待办",stage:.inbox))
        let outstanding = list(.date(day(-8)),.pending)
        precondition(outstanding.items.count == 4 && outstanding.items.last?.text == "半年前待办", "待推进不受日期限制")
        precondition(list(.today).count(.pending) == 4 && list(.today).count(.all) == 3)
        precondition(outstanding.count(.all) == 0 && outstanding.count(.review) == 0)
        precondition(list(.today,.pending,"遗留").items.count == 1 && list(.today,.all,"遗留").items.isEmpty)
        print("通过 跨日期待推进、各标签独立计数与搜索")
        var completionBook = book
        completionBook.items[0].stage = .done
        completionBook.items[2].stage = .done
        func completionList(_ filter:SectionFilter = .all,query:String = "") -> InboxList {
            InboxList(items:completionBook.items,range:.week,filter:filter,query:query,now:now,calendar:calendar)
        }
        let mixed = ColumnSections(days:completionList().days(for:.task),foldDone:true)
        precondition(mixed.finished.map(\.id) == [other])
        precondition(mixed.days.map(\.id) == [today,day(-1),day(-6)])
        precondition(mixed.days[0].batches[0].remaining.map(\.stage) == [.review])
        precondition(mixed.days[0].batches[0].completed.map(\.text) == ["查订单"])
        completionBook.items[1].stage = .done
        let grouped = ColumnSections(days:completionList().days(for:.task),foldDone:true)
        precondition(grouped.days.map(\.id) == [day(-1),day(-6)] && grouped.finished.count == 2)
        precondition(grouped.finished.last?.tasks.count == 2)
        let finished = completionList(.done)
        precondition(finished.items.count == 4 && completionList().count(.done) == 4)
        precondition(ColumnSections(days:finished.days,foldDone:false).finished.isEmpty)
        precondition(finished.unseen.count == 3,"历史完成项不触发庆祝")
        let selected = completionList(.done,query:"查订单").unseen
        precondition(selected.count == 1)
        completionBook.markSeen(selected)
        precondition(completionList(.done).unseen.count == 2)
        completionBook = try JSONDecoder().decode(Notebook.self,from:JSONEncoder().encode(completionBook))
        precondition(completionList(.done).unseen.count == 2)
        completionBook.markSeen(completionList(.done).unseen)
        precondition(completionList(.done).unseen.isEmpty)
        completionBook.items[1].stage = .inbox
        precondition(completionList(.done).items.count == 3 && completionList(.done).unseen.isEmpty)
        completionBook.items[1].stage = .done
        precondition(completionList(.done).unseen == [completionBook.items[1].id])
        print("通过 整组沉底、部分折叠、跨日期完成页、搜索、重启和再次完成")
        book.items[1].kind = .idea
        book.items[2].kind = .thought
        book.items[book.items.count-1].kind = .idea
        let board = list(.today)
        precondition(board.days(for:.idea)[0].batches[0].id == id && board.days(for:.thought)[0].batches[0].id == id)
        precondition(board.days(for:.task)[0].count == 1 && board.count(.all) == 3)
        precondition(list(.today,.pending).days(for:.idea)[0].batches[0].tasks[0].text == "半年前待办")
        precondition(list(.today,.review).days(for:.idea)[0].count == 1)
        print("通过 三栏同批拆分、独立计数、跨日期待办及验收")
        book.moveBatch(id,to:.idea)
        precondition(book.items[1].category == .idea && book.items[2].category == .idea && book.items[0].category == .task)
        precondition(book.items[1].stage == .review && book.items[2].path == "/sample/青松")
        let target = CGRect(x:100,y:0,width:100,height:300)
        func snaps(_ x:CGFloat,_ held:Bool) -> Bool {
            BoardDrag.accepts(CGRect(x:x,y:60,width:100,height:40),in:target,held:held)
        }
        precondition(!snaps(79,false) && snaps(80,false) && snaps(71,true) && !snaps(70,true))
        precondition(!snaps(0,true) && !snaps(121,false))
        print("通过 整组移动保留状态与项目、进入八成吸附离开三成释放")
        book.items[0].title = "绘制路线图"
        precondition(list(.today,.all,"路线图").items.first?.id == book.items[0].id)
        print("通过 自定义标题搜索")
        precondition(list(.today,.all,"青松|表格回填").items.count == 2)
        let filteredGroup = list(.today,.review,"青松|表格回填").days(for:.idea)[0].batches[0]
        precondition(filteredGroup.showsHeader && filteredGroup.heading == "青松|表格回填")
        precondition(filteredGroup.tasks.count == 1 && filteredGroup.tasks[0].heading == "调整导出")
        precondition(filteredGroup.original == note && filteredGroup.id == id)
        print("通过 筛选后保留组标题，按标题检索不会混入同文的另一批")
        let area = CGSize(width:960,height:500)
        let columns = Kind.allCases.map { BoardDrag.column($0,size:area) }
        precondition(columns.map(\.width) == [320,320,320] && columns.map(\.minX) == [0,320,640])
        let start = CGRect(x:16,y:100,width:288,height:160)
        var drag = BoardDrag(batch:board.days(for:.task)[0].batches[0],source:.task,start:start,frame:start)
        func pull(_ dx:CGFloat,_ dy:CGFloat = 0,_ reduced:Bool = false) {
            drag.move(CGSize(width:dx,height:dy),in:area,reduced:reduced)
            precondition(hypot(drag.pull.width,drag.pull.height) <= start.width * BoardDrag.stretchRatio + 0.001)
        }
        pull(32)
        let offset = drag.bodyFrame.minX - start.minX
        guard (13...15).contains(offset) else { print("失败 拉动 32 点应只移动约 14 点，实际",offset);exit(1) }
        precondition(abs(drag.neighborOffset.width*8 - offset) < 0.01)
        pull(0,-26)
        precondition(abs(drag.neighborOffset.height*8 - (drag.bodyFrame.minY-start.minY)) < 0.01)
        precondition(drag.pull.height > 0)
        pull(48)
        let gap = drag.frame.minX - drag.bodyFrame.minX
        precondition(gap > 21 && !drag.released,"脱开前积累足够的回弹距离")
        print("拉动 32 点时移动",offset,"脱开前相差",gap)
        pull(49)
        precondition(drag.pull == .zero)
        precondition(drag.neighborOffset == .zero && drag.bodyFrame == drag.frame)
        pull(36)
        precondition(drag.neighborOffset == .zero,"越过锚点后微小回拉不反复吸附")
        pull(12)
        precondition(drag.neighborOffset.width > 0,"回到起点附近恢复阻力")
        pull(20,0,true)
        precondition(drag.neighborOffset == .zero && drag.bodyFrame == drag.frame)
        pull(300)
        precondition(drag.target == .idea && drag.pull.width > 0)
        pull(284,12)
        precondition(drag.target == .idea && drag.pull.height < 0)
        pull(215)
        precondition(drag.target == nil && drag.pull == .zero)
        pull(0)
        precondition(drag.frame == start && drag.target == nil && drag.dock == .task && drag.edge == .left)
        pull(310,0,true)
        precondition(drag.target == .idea && drag.pull == .zero)
        print("通过 整块拖动、双向拉伸上限、吸附释放、原位复原和减少动态效果")
        pull(0)
        for (dx,kind,edge) in [(CGFloat(335),Kind.idea,BoardDrag.Edge.right),(640,.thought,.right),(350,.idea,.left),(0,.task,.left)] {
            pull(dx)
            precondition(drag.dock == kind && drag.edge == edge)
            let column = BoardDrag.column(kind,size:area)
            let tip = edge == .right ? drag.bodyFrame.maxX : drag.bodyFrame.minX
            let wall = edge == .right ? column.maxX : column.minX
            precondition(abs(tip + drag.pull.width - wall) < 0.01)
            pull(dx-4,8)
            precondition(drag.edge == edge && drag.dock == kind, "栏内轻微回拉不切换锚点")
        }
        precondition(drag.target == nil, "回到原栏不提交修改")
        let stored = try JSONDecoder().decode(Stage.self,from:Data("\"待决定\"".utf8))
        precondition(stored == .inbox && stored.title == "待办" && Stage.review.title == "待验收")
        print("通过 右进右吸、左进左吸、连续回原栏与旧事项状态显示")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let storage = try Storage(directory:dir)
        var merge = Notebook()
        let destination = merge.capture("确认海报")!
        merge.arrange(destination,parts:[],captureTitle:"展会")
        let origin = merge.capture("补充访谈")!
        merge.arrange(origin,parts:[],captureTitle:"调研")
        merge.items[0].date = day(-31)
        merge.items[0].stage = .working
        merge.items[0].thread = "示例会话"
        merge.items[0].path = "/tmp/调研"
        merge.items[0].history = [Entry(path:"/tmp/调研",role:.developer,target:.manual,thread:"示例会话",body:"记录",state:.done)]
        merge.mergeBatch(origin,child:nil,into:destination,kind:.task)
        try storage.save(merge)
        let joined = try storage.load()
        let combined = InboxList(items:joined.items,range:.all,filter:.all,query:"",now:now)
        precondition(combined.days.count == 1 && combined.days.first?.count == 2)
        precondition(combined.days[0].batches[0].heading == "展会" && joined.items.map(\.id) == [destination,origin])
        let working = InboxList(items:joined.items,range:.all,filter:.working,query:"调研",now:now)
        precondition(working.items.map(\.id) == [origin])
        let incoming = joined.items[1]
        precondition(incoming.stage == .working && incoming.original == "补充访谈" && incoming.heading == "调研")
        precondition(incoming.thread == "示例会话" && incoming.linkedPath == "/tmp/调研" && incoming.history.count == 1)
        precondition(incoming.date == day(-31) && incoming.groupDate == joined.items[0].groupDate)
        print("通过 两条独立任务跨日期并组，保留标题、原文、创建时间、处理中、项目、会话和交接记录")
        var old = Notebook()
        old.items = [
            Item(original:note,date:now,text:"旧任务一",stage:.inbox),
            Item(original:note,date:now,text:"旧任务二",stage:.review),
            Item(original:note,date:now.addingTimeInterval(-0.1),text:"重复录入",stage:.done),
            Item(original:"另一个原文",date:now,text:"独立",stage:.inbox)
        ]
        let ids = old.items.map(\.id)
        try storage.save(old)
        var loaded = try storage.load()
        loaded.recover()
        try storage.save(loaded)
        var restored = try storage.load()
        restored.recover()
        precondition(restored.items.map(\.id) == ids)
        precondition(restored.items.map(\.captureID) == [ids[0],ids[0],ids[2],ids[3]])
        print("通过 历史批次恢复、任务编号保留与重启后分组稳定")
    }
}
