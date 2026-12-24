import Foundation

func check(_ condition: Bool, _ label: String) {
    if !condition { fatalError("检查未通过：" + label) }
    print("通过", label)
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

let storage = try Storage(directory: folder)
var book = try storage.load()
let raw = "  青松导出打不开；\n另外明天整理访谈  "
check(book.capture("   ") == nil, "空文本不写入")
let id = book.capture(raw)!
try storage.save(book)
check(try Storage(directory: folder).load().items.first?.original == raw, "整理前重启，原文和空白保留")
book.projects["/a/青松"] = Project(background: "青松专属", owner: .codex, thread: "abc")
book.arrange(id, parts: [Part(text:"修复导出", project:"青松"), Part(text:"整理访谈", project:"")])
check(book.items.count == 2 && book.items.last?.path == "", "多事项与未知归属")
check(book.items[0].thread == "abc" && book.items[0].path == "/a/青松", "继承负责人及会话")
book.projects["/b/青松"] = Project()
check(book.match("青松") == "", "同名不误配")
let first = book.items[0].id
book.items[0].text = "修复导出乱码"
book.items[0].priority = .urgent
book.common = "通用要求"
book.design = "不应出现的旧设计"
let comment = Comment(text:"空行导致错位")
book.items[0].comments = [Comment(text:"周五联系"),comment]
let projectRoles = [RolePreset(name:"设计师",prompt:"检查配色")]
book.projects["/a/青松"]?.presets = projectRoles
book.projects["/a/青松"]?.alias = "松林"
check(book.projectPaths(matching:"松林") == ["/a/青松"] && book.projectPaths(matching:"青松").count == 2,"同名项目可按别名和目录搜索")
check(book.presets(for:"/a/青松").count == 1 && book.presets(for:"/b/青松").count == 4,"项目角色隔离及默认角色")
let plain = book.prompt(book.items[0])
check(plain.contains("通用要求") && !plain.contains("设计") && !plain.contains("配色") && !plain.contains("批注") && !plain.contains("整理访谈"),"只使用通用提示词，批注默认不发送")
let selected = book.prompt(book.items[0],selected:[comment.id])
check(selected.contains("批注\n" + comment.text) && !selected.contains("周五联系") && !book.prompt(book.items[1],selected:[comment.id]).contains(comment.text),"仅带入当前子任务手选批注")
for stage in Stage.manual {
    book.items[0].stage = stage
    book.begin(first,body:book.prompt(book.items[0]))
    book.finish(first,outcome:.reply("已调整编码","abc"))
    check(book.items[0].stage == stage && !book.prompt(book.items[0]).contains("已调整编码"),"回执不改变任务状态或下次预览 " + stage.title)
}
book.items[0].stage = .inbox
book.items[0].select("/b/青松", project: Project())
check(book.items[0].thread.isEmpty && !book.prompt(book.items[0]).contains("青松专属") && !book.prompt(book.items[0]).contains("已调整编码"), "切换项目隔离上下文和会话")
book.begin(first, body:"重新核验")
try storage.save(book)
var recovered = try storage.load()
recovered.recover()
check(recovered.items[0].stage == .inbox && recovered.items[0].history.last?.state == .unknown && recovered.items[0].history.count == 5, "中断保留每轮预览，禁止自动重发")
check(recovered.items[0].original == raw && recovered.items[0].priority == .urgent, "修改后仍能找到原文")
check(recovered.items[0].comments?.last?.id == comment.id && recovered.items[1].comments == nil && recovered.presets(for:"/a/青松").first?.name == "设计师","重启保留批注和独立角色")
for legacy in ["发送中","执行中","待决定","发送失败","待核实","Codex 已接收"] {
    let stage = try JSONDecoder().decode(Stage.self,from:JSONEncoder().encode(legacy))
    check(stage == .inbox,"旧状态恢复为待办 " + legacy)
}
for result in [Outcome.failed("失败"),.accepted("已接收"),.copied,.unknown("中断")] {
    recovered.begin(first,body:"模拟发送")
    recovered.items[0].stage = .paused
    recovered.finish(first,outcome:result)
    check(recovered.items[0].stage == .paused && !recovered.items[0].dispatching,"发送结束保留本人搁置状态")
}
let failed = recovered.capture("甲；乙")!
recovered.arrange(failed, parts: [])
check(recovered.items.filter({ $0.original == "甲；乙" }).count == 2, "离线保留任务")

let candidate = #"{"type":"thread.started","thread_id":"abc"}"# + "\n" + #"{"type":"item.completed","item":{"type":"agent_message","text":"测试回执"}}"#
if case .reply = Bridge.decode(candidate, code:0, expected:"") { fatalError("缺完成事件不应成功") }
let complete = candidate + "\n" + #"{"type":"turn.completed"}"#
if case .reply("测试回执", "abc") = Bridge.decode(complete, code:0, expected:"abc") { print("通过 会话回执") } else { fatalError("回执未识别") }
if case .unknown = Bridge.decode(complete, code:0, expected:"other") { print("通过 会话错配") } else { fatalError("会话不匹配") }
let bridge = Bridge()
if CommandLine.arguments.contains("--catalog") {
    let catalog = bridge.catalog()
    print("本机项目",catalog.paths.count,"Codex 会话",catalog.sessions.filter{$0.target == .codex}.count,"Orca 会话",catalog.sessions.filter{$0.target == .orca}.count)
}
if CommandLine.arguments.contains("--live") {
    let parts = bridge.sort(raw, projects:["青松"]).items
    print("真实整理",parts.map { $0.text })
    check(parts.count == 2 && parts.first?.project == "青松", "真实在线整理")
    var item = Item(original:raw, text:"虚构测试", stage:.inbox, path:folder.resolvingSymlinksInPath().path)
    guard case let .reply(answer, thread) = bridge.send(item, "这是虚构的工作台通信测试。请记住暗号松果七号，只回复收到松果七号，不要使用工具。") else { fatalError("真实发送失败") }
    check(answer.contains("松果七号") && !thread.isEmpty, "真实接收")
    item.thread = thread
    guard case let .reply(followup, next) = bridge.send(item, "只回复上条消息中的暗号，不要使用工具。") else { fatalError("续接失败") }
    check(followup.contains("松果七号") && thread == next, "同一会话续接")
}

var picker = Catalog(sessions:[
    Session(id:"other",target:.codex,path:"/b/青松",title:"同名项目"),
    Session(id:"recent",target:.codex,path:"/a/青松",title:"导出"),
    Session(id:"old",target:.codex,path:"/a/青松",title:"样式")])
var chosen = Item(original:"测试",text:"导出",path:"/a/青松")
check(picker.suggestion(chosen)?.id == "recent", "优先推荐项目当前目录的最近会话")
chosen.thread = "old"
check(picker.suggestion(chosen) == nil, "不替换已有会话")
chosen.thread = "other"
check(!picker.canResume(chosen), "禁止跨目录续接")

var scratch = Notebook()
scratch.projects["/a/青松"] = Project()
scratch.items = [Item(original:"临时任务",text:"开发",stage:.inbox,path:"/a/青松")]
let key = scratch.items[0].id
scratch.begin(key,body:"临时任务")
scratch.finish(key,outcome:.reply("收到","temp"))
check(scratch.projects["/a/青松"]?.thread == "", "临时会话不改变项目默认值")
scratch.items[0].target = .orca
scratch.items[0].thread = "chat"
scratch.begin(key,body:"继续")
scratch.receipt(key,number:"request")
try storage.save(scratch)
var interrupted = try storage.load()
interrupted.recover()
check(interrupted.items[0].history.last?.receipt == "request" && interrupted.items[0].history.last?.state == .unknown && interrupted.items[0].stage == .inbox, "中断保留 Orca 凭据")
picker.sessions.append(Session(id:"chat",target:.orca,path:"",title:"待确认"))
picker.sessions.append(Session(id:"foreign",target:.orca,path:"/b/青松",title:"其他项目"))
check(picker.options(scratch.items[0]).map(\.id) == ["chat"] && picker.defaults(scratch.items[0]).isEmpty, "Orca 未知归属仅能手动选择")
if case .unknown = Bridge.orcaResult(["status":"timed_out"]) {} else { fatalError("超时应待核实") }
if case .failed = Bridge.orcaResult(["status":"done","outcome":"failed"]) {} else { fatalError("明确失败必须可见") }
if case .accepted = Bridge.orcaResult(["status":"done","outcome":"success"]) { print("通过 Orca 回执分类") } else { fatalError("回执错误") }

var titled = Notebook()
let memo = titled.capture("整理清单；复核发货单")!
let prepared = [Part(text:"梳理库存物品",project:"",title:"库存清单"),Part(text:"检查发货单",project:"",title:"发货核对")]
titled.items[0].title = "手工名称"
titled.arrange(memo,parts:prepared)
check(titled.items.map(\.heading) == ["手工名称","发货核对"],"整理中的手动标题只归第一项，子项采用各自标题")
titled.items[1].rename("  新名称  ")
titled.items[1].rename("  ")
try storage.save(titled)
let renamed = try storage.load().items[1]
check(renamed.heading == "新名称" && renamed.text == "检查发货单" && renamed.original == "整理清单；复核发货单","改名独立保存，空名不覆盖原有标题")
var summary = Notebook()
let meeting = summary.capture("下午两点开青松项目的会，准备周报")!
summary.arrange(meeting,parts:[Part(text:"下午两点开会",project:"",title:"整理周报")],captureTitle:"青松 ｜ 会议")
check(summary.items[0].captureTitle == "青松|会议","单条使用原话关键词，统一半角竖线")
summary.items[0].rename("周会")
check(summary.items[0].heading == "周会" && summary.items[0].original.contains("下午两点"),"手动改名仍然优先")
var kinds = Notebook()
for (prefix, expected) in [("这是我的一个任务",Kind.task),("这是针对青松项目的一个任务",.task),("这是我的一个想法",.thought),("我有一个点子",.idea)] {
    let raw = "  " + prefix + "，做动效网站"
    let key = kinds.capture(raw)!
    kinds.arrange(key,parts:[Part(text:"做动效网站",project:"",kind:.thought)])
    check(kinds.items[0].category == expected && kinds.items[0].original == raw, "开头优先 " + prefix)
}
let mixed = kinds.capture("我有一个点子，建图库；这是我的一个想法，研究颜色；这是我的一个任务，整理清单")!
kinds.arrange(mixed,parts:[])
check(kinds.items.prefix(3).map(\.category) == [.idea,.thought,.task], "离线按每项开头分类")
let spoken = kinds.capture("我有一个点子，做个画册。这是我的一个想法，也许颜色能代表心情。")!
kinds.arrange(spoken,parts:[Part(text:"画册",project:""),Part(text:"颜色",project:"")])
check(kinds.items.prefix(2).map(\.category) == [.idea,.thought], "听写句号分隔的多种类型")
let split = kinds.capture("调整导出；做一个动效库")!
kinds.arrange(split,parts:[Part(text:"导出",project:"",kind:.task),Part(text:"动效库",project:"",kind:.idea)])
check(kinds.items.prefix(2).map(\.category) == [.task,.task], "没指定类型时整组默认为任务，不按内容猜测")
kinds.items[1].kind = .thought
try storage.save(kinds)
let reloaded = try storage.load()
check(reloaded.items[1].category == .thought && reloaded.items[0].category == .task, "手动分类持久且不影响同批其他项")
let inFlight = kinds.capture("我的想法，看看风景")!
kinds.items[0].kind = .idea
kinds.arrange(inFlight,parts:[Part(text:"看看风景",project:"",kind:.task)])
check(kinds.items[0].category == .idea, "手动选择不被整理回执覆盖")

var live = Notebook()
live.items = [Item(original:"进度",text:"演示",stage:.inbox,path:"/tmp/example")]
let request = live.items[0].id
live.begin(request,body:"演示")
live.receipt(request,number:"session")
check(live.items[0].history.last?.state == .received && live.items[0].busy && live.items[0].thread == "session", "会话建立即显示已接收")
live.executing(request)
live.begin(request,body:"重复")
check(live.items[0].stage == .inbox && live.items[0].history.count == 1 && live.items[0].history[0].state == .running, "运行中不可重复提交")
var interruptedCodex = live
interruptedCodex.recover()
check(interruptedCodex.items[0].history.last?.state == .unknown && interruptedCodex.items[0].stage == .inbox && interruptedCodex.items[0].thread == "session", "运行时重启保留会话并待核实")
live.items[0].stage = .done
live.finish(request,outcome:.reply("完成","session"))
check(live.items[0].stage == .done && live.items[0].history[0].result == "完成", "迟到的回复不覆盖已完成")
let exampleID = UUID().uuidString.lowercased()
check(CodexSession.link(exampleID)?.absoluteString == "codex://threads/" + exampleID && CodexSession.link("bad") == nil,"会话直达只接收有效编号")
let events = Pipe()
let commands = Pipe()
let payload = """
{"id":1,"result":{}}
{"id":2,"result":{"data":[{"id":"project","roots":[{"path":"/demo"}]}]}}
{"id":3,"result":{"thread":{"id":"\(exampleID)","cwd":"/demo","source":"vscode"}}}
{"id":4,"result":{"turn":{"id":"turn1"}}}
{"method":"item/started","params":{"threadId":"\(exampleID)","turnId":"turn1","item":{"type":"commandExecution","command":"不展示命令"}}}
{"method":"item/completed","params":{"threadId":"\(exampleID)","turnId":"turn1","item":{"type":"commandExecution","aggregatedOutput":"不展示输出"}}}
{"method":"item/completed","params":{"threadId":"\(exampleID)","turnId":"turn1","item":{"type":"agentMessage","text":"已完成"}}}
{"method":"item/completed","params":{"threadId":"其他会话","turnId":"turn1","item":{"type":"agentMessage","text":"忽略"}}}
{"method":"turn/completed","params":{"threadId":"\(exampleID)","turn":{"id":"turn1","status":"completed"}}}
"""
try events.fileHandleForWriting.write(contentsOf:Data((payload+"\n").utf8))
try events.fileHandleForWriting.close()
let channel = CodexSession(input:commands.fileHandleForWriting,output:events.fileHandleForReading)
var activities:[String] = []
var received = ""
let response = channel.send(Item(original:"测试",text:"新建演示",path:"/demo",role:.tester),body:"虚构测试",onReceipt:{ received = $0 },onActivity:{ activities.append($0) })
try commands.fileHandleForWriting.close()
let sent = String(decoding:commands.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
check(sent.contains("projectId") && sent.contains("read-only") && sent.contains("EDWIN · demo · 新建演示"),"新会话关联项目、名称及只读角色")
check(received == exampleID && activities.contains("正在执行命令") && activities.contains("已执行命令") && !activities.joined().contains("不展示"),"实时会话编号、进度及正文隔离")
if case .reply("已完成",exampleID) = response { print("通过 同一会话和轮次的最终回复") } else { fatalError("回执错误") }

check(Destination.claude.copyOnly && Destination.dsh.copyOnly && Destination.manual.copyOnly,"已有手动交接保留确认方式")
for target in [Destination.deepSeek,.claudeCode] {
    check(!target.copyOnly && !target.usesSessions,"本机单次交接不借用已有会话")
    let item = Item(original:"",text:"",path:folder.path,target:target,thread:"其他会话")
    if case .failed = bridge.send(item,"虚构消息") {} else { fatalError("单次交接不能沿用会话") }
}
if case .reply("已收到","") = Bridge.singleResult((#"{"result":"已收到","is_error":false}"#,0),claude:true) {} else { fatalError("Claude Code 回复无效") }
if case .reply("已收到","") = Bridge.singleResult(("已收到\n",0),claude:false) {} else { fatalError("DSH 回复无效") }
for (text,claude) in [("dsh: MISSING_CREDENTIAL",false),(#"{"result":"401","is_error":true}"#,true)] {
    if case .failed(let error) = Bridge.singleResult((text,1),claude:claude) {
        check(error == AgentStatus.rejected.rawValue,"授权失败不保存服务端诊断")
    } else { fatalError("未识别授权失败") }
}
