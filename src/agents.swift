import Foundation

enum LocalAgent:String,CaseIterable,Identifiable {
    case codex, claude, dsh, orca
    var id:String { rawValue }
    var name:String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .dsh: return "DSH"
        case .orca: return "Orca"
        }
    }
    var bundledCLI:String {
        switch self {
        case .codex: return "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        case .claude: return ""
        case .dsh: return "Contents/Resources/runtime/cli/bin/dsh"
        case .orca: return "Contents/Resources/bin/orca"
        }
    }
    var bundle:String {
        switch self {
        case .codex: return "ChatGPT.app"
        case .claude: return ""
        case .dsh: return "DeepSeek Harness.app"
        case .orca: return "Orca.app"
        }
    }
    var loginArguments:[String] {
        switch self {
        case .codex: return ["login"]
        case .claude: return ["auth","login"]
        case .dsh: return ["web","--host","127.0.0.1","--port","0"]
        case .orca: return []
        }
    }
    static let ping = "虚构的 EDWIN 连接测试。只回复 EDWIN_OK，不要访问文件或使用工具。"
}

enum AgentStatus:String {
    case missing = "未安装", login = "请登录", offline = "未启动", local = "命令可用", account = "已检测到账户"
    case ready = "已连接", rejected = "授权失败，请检查模型密钥", invalid = "命令不可用", failed = "未收到有效回复"
}

extension Bridge {
    func detect(_ agent:LocalAgent) -> AgentStatus {
        guard process(agent.rawValue,[],cwd:nil) != nil else { return .missing }
        switch agent {
        case .codex:
            guard let result = run("codex",["login","status"],timeout:10) else { return .invalid }
            return result.code == 0 ? .account : .login
        case .claude:
            guard let result = run("claude",["auth","status","--json"],timeout:12),
                  let status = try? JSONSerialization.jsonObject(with:Data(result.output.utf8)) as? Object else { return .invalid }
            return status["loggedIn"] as? Bool == true ? .account : .login
        case .dsh:
            return run("dsh",["headless","--help"],timeout:10)?.code == 0 ? .local : .invalid
        case .orca:
            guard let info = orca(["status"]),let runtime = info["runtime"] as? Object,
                  runtime["reachable"] as? Bool == true else { return .offline }
            return .ready
        }
    }

    func test(_ agent:LocalAgent) -> AgentStatus {
        if agent == .orca { return orca(["agent","list"])?["agents"] is [Object] ? .ready : .offline }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard (try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)) != nil else { return .failed }
        defer { try? FileManager.default.removeItem(at:folder) }
        if agent == .codex {
            let result = run("codex",["exec","--ignore-user-config","--ephemeral","--skip-git-repo-check","--sandbox","read-only","--disable","shell_tool","--disable","unified_exec","--disable","apps","--no-subagents","-"],input:LocalAgent.ping,cwd:folder,timeout:90)
            return result?.code == 0 && result?.output.clean == "EDWIN_OK" ? .ready : .failed
        }
        let item = Item(original:"",text:"",path:folder.path,target:agent == .claude ? .claudeCode : .deepSeek)
        switch single(item,LocalAgent.ping,timeout:90) {
        case .reply(let answer,_): return answer.clean == "EDWIN_OK" ? .ready : .failed
        case .failed(let error) where error == AgentStatus.rejected.rawValue: return .rejected
        default: return .failed
        }
    }

    func single(_ item:Item,_ body:String,timeout:Double = 600) -> Outcome {
        guard !item.path.isEmpty,item.thread.isEmpty else { return .failed("请重新选择项目和接收方") }
        let claude = item.target == .claudeCode
        let command = claude ? "claude" : "dsh"
        let args = claude ? ["-p","--output-format","json","--tools","","--strict-mcp-config","--no-session-persistence"]
            : ["headless","--permission-mode","read-only","--approval-policy","never","-"]
        guard let result = run(command,args,input:body + "\n",cwd:URL(fileURLWithPath:item.path),timeout:timeout,diagnostics:!claude) else {
            return .failed("请在设置中连接智能体，并检查项目目录")
        }
        return Self.singleResult(result,claude:claude)
    }

    static func singleResult(_ result:(output:String,code:Int32),claude:Bool) -> Outcome {
        let json = claude ? (try? JSONSerialization.jsonObject(with:Data(result.output.utf8)) as? Object) : nil
        if result.code != 0 || json?["is_error"] as? Bool == true {
            let error = result.output.lowercased()
            if ["missing_credential","401","authentication_failed","invalid api key","not logged in"].contains(where:error.contains) {
                return .failed(AgentStatus.rejected.rawValue)
            }
            return .unknown("未收到完整回复，请检查连接后再决定是否重发")
        }
        let text = claude ? (json?["result"] as? String ?? "") : result.output
        return text.clean.isEmpty ? .unknown("未收到完整回复") : .reply(text.clean,"")
    }
}
