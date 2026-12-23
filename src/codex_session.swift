import Foundation

// 仅处理本次分发的响应和事件。续接时不请求历史对话。
final class CodexSession {
    private let input:FileHandle
    private let output:FileHandle
    private var pending = Data()
    private var serial = 0
    private var submitted = false
    private enum Failure:Error { case disconnected, rejected }

    init(input:FileHandle,output:FileHandle) {
        self.input = input
        self.output = output
    }

    static func link(_ thread:String) -> URL? {
        guard UUID(uuidString:thread) != nil else { return nil }
        return URL(string:"codex://threads/" + thread)
    }

    private func write(_ packet:Object) throws {
        var data = try JSONSerialization.data(withJSONObject:packet)
        data.append(10)
        try input.write(contentsOf:data)
    }

    private func next() throws -> Object {
        while true {
            while let end = pending.firstIndex(of:10) {
                let data = pending[..<end]
                pending.removeSubrange(...end)
                guard let packet = try? JSONSerialization.jsonObject(with:data) as? Object else { continue }
                // EDWIN 不代替用户批准交互请求。
                if let id = packet["id"], packet["method"] != nil {
                    try write(["id":id,"error":["code":-32601,"message":"此操作需要在 Codex 中人工处理"]])
                    continue
                }
                return packet
            }
            let chunk = output.availableData
            if chunk.isEmpty { throw Failure.disconnected }
            pending.append(chunk)
        }
    }

    private func request(_ method:String,_ params:Object) throws -> Object {
        serial += 1
        try write(["id":serial,"method":method,"params":params])
        while true {
            let packet = try next()
            guard packet["id"] as? Int == serial else { continue }
            guard let result = packet["result"] as? Object else { throw Failure.rejected }
            return result
        }
    }

    private func projectID(_ path:String) throws -> String? {
        let directory = URL(fileURLWithPath:path).resolvingSymlinksInPath().path
        var best:(root:String,id:String)?
        var options:Object = ["limit":100]
        repeat {
            let result = try request("project/list",options)
            for project in result["data"] as? [Object] ?? [] {
                let roots = project["roots"] as? [Object] ?? []
                guard let id = project["id"] as? String else { continue }
                for root in roots.compactMap({ $0["path"] as? String }) {
                    if root == directory { return id }
                    if directory.hasPrefix(root + "/"), root.count > (best?.root.count ?? 0) {
                        best = (root,id)
                    }
                }
            }
            options["cursor"] = result["nextCursor"] as? String
        } while options["cursor"] != nil
        return best?.id
    }

    func send(_ item:Item,body:String,onReceipt:(String)->Void,onActivity:(String)->Void) -> Outcome {
        do {
            let info = ["name":"edwin","title":"EDWIN","version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "dev"]
            _ = try request("initialize",["clientInfo":info,"capabilities":["experimentalApi":true]])
            try write(["method":"initialized","params":Object()])
            let create = item.thread.isEmpty
            var options:Object = ["cwd":item.path,"approvalPolicy":"never",
                                  "sandbox":item.role == .developer ? "workspace-write" : "read-only"]
            if create {
                options["projectId"] = try projectID(item.path)
            } else {
                options["threadId"] = item.thread
                options["excludeTurns"] = true
            }
            let result = try request(create ? "thread/start" : "thread/resume",options)
            guard let thread = result["thread"] as? Object, let id = thread["id"] as? String,
                  Self.link(id) != nil, create || item.thread == id,
                  let cwd = thread["cwd"] as? String,
                  URL(fileURLWithPath:cwd).resolvingSymlinksInPath().path == URL(fileURLWithPath:item.path).resolvingSymlinksInPath().path
            else { return .failed("未核实 Codex 项目或会话，未发送任务") }
            submitted = true
            let started = try request("turn/start",["threadId":id,"input":[["type":"text","text":body]]])
            guard let turn = started["turn"] as? Object, let turnID = turn["id"] as? String else {
                return .unknown("未取得执行编号，请先核对 Codex")
            }
            onReceipt(id)
            if create {
                let title = "EDWIN · " + item.path.basename + " · " + item.text.clean.prefix(48).replacingOccurrences(of:"\n",with:" ")
                // 不阻塞事件流，改名响应和执行进度可能交错到达。
                try write(["id":serial+1,"method":"thread/name/set","params":["threadId":id,"name":title]])
            }
            onActivity("正在处理请求")
            return try waitForReply(thread:id,turn:turnID,onActivity:onActivity)
        } catch Failure.rejected {
            return .failed("Codex 未接受请求，请检查项目、会话和登录状态")
        } catch {
            return submitted ? .unknown("未取得完整回执，请核对 Codex 会话") : .failed("无法建立 Codex 会话，未发送任务")
        }
    }

    private func waitForReply(thread:String,turn:String,onActivity:(String)->Void) throws -> Outcome {
        var answer = ""
        while true {
            let packet = try next()
            guard let params = packet["params"] as? Object, params["threadId"] as? String == thread,
                  let method = packet["method"] as? String else { continue }
            if method == "turn/completed", let finished = params["turn"] as? Object, finished["id"] as? String == turn {
                guard finished["status"] as? String == "completed" else { return .unknown("Codex 执行中断，请核对会话") }
                return answer.clean.isEmpty ? .unknown("Codex 未返回文字结果，请核对会话") : .reply(answer,thread)
            }
            guard params["turnId"] as? String == turn, method == "item/started" || method == "item/completed",
                  let item = params["item"] as? Object else { continue }
            let done = method == "item/completed"
            switch item["type"] as? String {
            case "commandExecution": onActivity(done ? "已执行命令" : "正在执行命令")
            case "fileChange": onActivity(done ? "已处理文件变更" : "正在修改文件")
            case "mcpToolCall", "dynamicToolCall": onActivity(done ? "工具调用结束" : "正在调用工具")
            case "webSearch": onActivity(done ? "检索结束" : "正在检索资料")
            case "agentMessage":
                if done && item["phase"] as? String != "commentary" { answer = item["text"] as? String ?? "" }
                onActivity(done ? "收到回复片段" : "正在生成回复")
            default: onActivity("正在处理请求")
            }
        }
    }
}
