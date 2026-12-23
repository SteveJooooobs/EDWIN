import SwiftUI

@MainActor
final class Connections:ObservableObject {
    @Published var states:[LocalAgent:AgentStatus] = [:]
    @Published var busy:[LocalAgent:String] = [:]
    @Published var error = ""
    @Published var signingIn:LocalAgent?
    private var login:Process?

    func scan() {
        for agent in LocalAgent.allCases { run(agent,"检测中") { Bridge().detect(agent) } }
    }

    func run(_ agent:LocalAgent,_ title:String, operation:@escaping @Sendable () async throws -> AgentStatus) {
        guard busy[agent] == nil, signingIn != agent else { return }
        busy[agent] = title
        error = ""
        Task {
            defer { busy[agent] = nil }
            do {
                let result = try await Task.detached { try await operation() }.value
                states[agent] = result
            } catch {
                self.error = agent.name + " · " + error.localizedDescription
            }
        }
    }

    func install(_ agent:LocalAgent) {
        run(agent,"正在下载并安装") {
            try await Installer.install(agent)
            return Bridge().detect(agent)
        }
    }

    func test(_ agent:LocalAgent) {
        run(agent,"正在测试连接") { Bridge().test(agent) }
    }

    func openLogin(_ agent:LocalAgent) {
        error = ""
        if agent == .orca {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.stablyai.orca") ??
                [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Orca.app"),URL(fileURLWithPath:"/Applications/Orca.app")].first(where:{ FileManager.default.fileExists(atPath:$0.path) })
            else { error = "请先安装 Orca 桌面应用。"; return }
            run(agent,"正在连接") {
                _ = try await NSWorkspace.shared.openApplication(at:url,configuration:.init())
                for _ in 0..<8 {
                    try await Task.sleep(for:.seconds(1))
                    if Bridge().detect(agent) == .ready { return .ready }
                }
                return .offline
            }
            return
        }
        guard login == nil, let task = Bridge().process(agent.rawValue,agent.loginArguments,cwd:nil) else { return }
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { [weak self] process in
            Task { @MainActor in
                guard let self, self.login === process else { return }
                self.login = nil
                self.signingIn = nil
                if process.terminationStatus == 0 {
                    self.run(agent,"正在确认登录") { Bridge().detect(agent) }
                } else { self.error = "登录未完成，请重新打开登录页。" }
            }
        }
        do {
            try task.run()
            login = task
            signingIn = agent
        } catch { self.error = "无法启动登录，请重新检测。" }
    }

    func stopLogin() {
        if let login,login.isRunning { login.terminate() }
        login = nil
        signingIn = nil
    }
}

struct ConnectionSettings:View {
    @ObservedObject var connections:Connections
    @State private var selected:LocalAgent?
    @State private var testing:LocalAgent?

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            if let agent = selected {
                Button { connections.stopLogin(); selected = nil } label: { Label("返回",systemImage:"chevron.left") }.buttonStyle(.plain)
                VStack(spacing:16) {
                    Image(systemName:agent == .orca ? "desktopcomputer" : "person.badge.key").font(.system(size:32)).foregroundStyle(Color.accentColor)
                    Text(agent.name).font(.title2.bold())
                    Text(instruction(agent)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    status(agent)
                    HStack {
                        if connections.signingIn == agent {
                            Button(agent == .dsh ? "完成配置" : "取消登录") { connections.stopLogin() }
                        } else {
                            Button(agent == .orca ? "打开 Orca" : agent == .dsh ? "打开模型配置页" : "打开登录页") {
                                connections.openLogin(agent)
                            }.buttonStyle(.borderedProminent)
                        }
                        testButton(agent)
                    }.disabled(connections.busy[agent] != nil)
                }.frame(maxWidth:.infinity).padding(24).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:16))
            } else {
                HStack {
                    Text("本机智能体").font(.headline)
                    Spacer()
                    Button("重新检测") { connections.scan() }.disabled(!connections.busy.isEmpty)
                }
                ForEach(LocalAgent.allCases) { agent in
                    HStack(spacing:16) {
                        Text(agent.name).fontWeight(.medium).frame(width:112,alignment:.leading)
                        status(agent)
                        Spacer(minLength:0)
                        if connections.states[agent] == .missing {
                            Button("下载安装") { connections.install(agent) }.buttonStyle(.borderedProminent)
                                .disabled(connections.busy[agent] != nil)
                        } else {
                            Group {
                                testButton(agent)
                                Button(agent == .orca ? "打开" : agent == .dsh ? "配置" : "登录") {
                                    connections.error = ""
                                    selected = agent
                                }
                            }.disabled(connections.busy[agent] != nil)
                        }
                    }.padding(.horizontal,16).frame(height:48)
                        .background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:8))
                }
            }
            if !connections.error.isEmpty {
                Text(connections.error).foregroundStyle(.red).lineLimit(2).textSelection(.enabled)
            }
        }
        .onAppear { if connections.states.isEmpty { connections.scan() } }
        .onDisappear { connections.stopLogin() }
        .alert("测试连接",isPresented:Binding(get:{ testing != nil },set:{ if !$0 { testing = nil } }),presenting:testing) { agent in
            Button("取消",role:.cancel) {}
            Button("确认发送") { connections.test(agent) }
        } message: { agent in
            Text("将向 \(agent.name) 发送以下内容，可能消耗少量额度。\n\n" + LocalAgent.ping)
        }
    }

    @ViewBuilder private func status(_ agent:LocalAgent) -> some View {
        if let action = connections.busy[agent] {
            HStack { ProgressView().controlSize(.small); Text(action) }.foregroundStyle(.secondary)
        } else if connections.signingIn == agent {
            Text("等待浏览器授权").foregroundStyle(.secondary)
        } else if let state = connections.states[agent] {
            HStack(spacing:8) {
                Circle().fill(state == .ready ? Color.green : state == .account || state == .local ? Color.accentColor : state == .missing ? Color.gray : Color.orange).frame(width:8,height:8)
                Text(state.rawValue)
            }
        }
    }

    private func testButton(_ agent:LocalAgent) -> some View {
        Button("测试连接") {
            if agent == .orca { connections.test(agent) }
            else { testing = agent }
        }.disabled(connections.signingIn != nil)
    }

    private func instruction(_ agent:LocalAgent) -> String {
        switch agent {
        case .codex: return "在浏览器中使用 ChatGPT 账号授权，完成后回到这里。"
        case .claude: return "在浏览器中授权 Claude Code。使用自定义服务时，请在 Claude Code 中核对服务地址和密钥。"
        case .dsh: return "在 DeepSeek Harness 的本机网页中进入「模型」，配置命令行使用的模型密钥，然后返回测试连接。"
        case .orca: return "打开 Orca 后会自动连接本机工作区。智能体账号由 Orca 管理。"
        }
    }
}
