import Foundation

enum AccessRule: String, Codable, CaseIterable {
    case ask, current, all, denied
    var title: String {
        switch self {
        case .ask: return "毎回確認"
        case .current: return "開いている画像のみ"
        case .all: return "作業一覧のすべての画像"
        case .denied: return "許可しない"
        }
    }
    var allowsReading: Bool { self == .current || self == .all }
}

// Scope, not duration. The editor owns these settings. The server never opens
// recent.json, selects an image itself, or grants access based on a tool argument.
struct AccessRules: Codable, Equatable {
    private var apps: [String:AccessRule] = [:]
    subscript(_ app: AgentApp) -> AccessRule {
        get { apps[app.rawValue] ?? .ask }
        set { apps[app.rawValue] = newValue }
    }
}

struct CanvasInfo: Codable {
    let canvasId: UUID
    let isCurrent: Bool
    let width: Int
    let height: Int
    let annotationCount: Int
    let createdAt: String?
    let updatedAt: String?
}

struct CanvasList: Codable {
    let scope: AccessRule
    let singleUse: Bool
    let items: [CanvasInfo]
}

enum AccessAnswer: Codable {
    case failure(String)
    case image(UUID)
    case list(CanvasList)
}

// One short-lived rendezvous per tool invocation, in the existing private
// Application Support folder. No image, annotation text or file paths here.
struct AccessCall: Codable, Identifiable {
    enum Action: String, Codable { case image, list }
    let id: UUID
    let peer: Peer
    let action: Action
    let canvasID: UUID?
    let original: Bool
    let expires: Date
    var answer: AccessAnswer?

    init(peer: Peer, action: Action, canvasID: UUID? = nil, original: Bool = false, timeout: TimeInterval = 50) {
        id = UUID()
        self.peer = peer
        self.action = action
        self.canvasID = canvasID
        self.original = original
        expires = Date().addingTimeInterval(timeout)
    }

    var live: Bool {
        let remaining = expires.timeIntervalSinceNow
        return remaining > 0 && remaining <= 51
    }
}

extension Store {
    var accessQueue: URL { root.child("access-queue") }
    private var rulesFile: URL { root.child("ai-permissions.json") }
    private func file(_ call: AccessCall) -> URL { accessQueue.child(call.id.uuidString) }

    func accessRules() throws -> AccessRules {
        guard FileManager.default.fileExists(atPath:rulesFile.path) else { return AccessRules() }
        return try rulesFile.load(AccessRules.self)
    }

    // Disabling MCP clears positive grants. Re-enabling must not silently
    // restore previous access to a library. Keep explicit denials.
    func resetAllowedApps() throws {
        var rules = try accessRules()
        for app in AgentApp.allCases where rules[app].allowsReading { rules[app] = .ask }
        try rulesFile.save(rules)
    }

    // Only called inside completeAccess after rechecking the live request.
    func rememberAccess(_ app: AgentApp, scope: AccessRule) throws -> AccessRules {
        var rules = try accessRules()
        guard rules[app] == .ask, scope.allowsReading else { throw PadError("アクセス許可が変更されました。") }
        rules[app] = scope
        try rulesFile.save(rules)
        return rules
    }

    func changeAccess(_ app: AgentApp, to rule: AccessRule) throws -> AccessRules {
        try locked {
            if rule.allowsReading { try requireMCP() }
            var rules = try accessRules()
            let old = rules[app]
            rules[app] = rule
            try rulesFile.save(rules)
            if !rule.allowsReading || (old == .all && rule == .current) {
                defer { signalRequestChange() }
                for var request in try requests() where request.peer.application == app && !request.revoked {
                    request.revoked = true
                    try folder(request.id).child("request.json").save(request)
                }
                for url in try accessFiles() {
                    guard let call = try? url.load(AccessCall.self), call.peer.application == app else { continue }
                    var cancelled = call
                    cancelled.answer = .failure(rule == .denied ? "アクセスが拒否されました。DirectorPadの「AI 接続」で変更できます。" : "アクセス許可が変更されました。")
                    try url.save(cancelled)
                }
            }
            return rules
        }
    }

    private func accessFiles() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at:accessQueue,includingPropertiesForKeys:nil)
            .filter { UUID(uuidString:$0.lastPathComponent) != nil }
    }

    func clearAccessQueue() throws {
        for url in try accessFiles() { try FileManager.default.removeItem(at:url) }
    }

    func pendingAccess(for peers: [Peer]) throws -> [AccessCall] {
        let files = try accessFiles()
        guard !files.isEmpty else { return [] }
        return try locked {
            var calls = [AccessCall]()
            for url in files {
                guard let call = try? url.load(AccessCall.self), call.id.uuidString == url.lastPathComponent else { continue }
                if !call.live { try? FileManager.default.removeItem(at:url); continue }
                if peers.contains(call.peer), call.peer.supportsAccess == true, call.answer == nil { calls.append(call) }
            }
            return calls.sorted { $0.expires < $1.expires }
        }
    }

    func isPending(_ call: AccessCall) -> Bool {
        guard let record = try? file(call).load(AccessCall.self) else { return false }
        return record.id == call.id && record.peer == call.peer && record.live && record.answer == nil
    }

    // The editor never holds the history or MCP lock while asking for consent.
    func completeAccess(_ call: AccessCall, answer: () throws -> AccessAnswer) throws {
        try locked {
            try requireMCP()
            let url = file(call)
            guard let stored = try? url.load(AccessCall.self), stored.id == call.id,
                  stored.peer == call.peer, stored.answer == nil, stored.live,
                  try connections().contains(call.peer) else { throw PadError("アクセス依頼が終了しました。") }
            var finished = stored
            finished.answer = try answer()
            do { try url.save(finished) }
            catch {
                if case .image(let id) = finished.answer { try? FileManager.default.removeItem(at:folder(id)) }
                throw error
            }
        }
    }

    func cancelAccess(_ call: AccessCall) {
        try? locked { try? FileManager.default.removeItem(at:file(call)) }
    }

    func submitAccess(_ call: AccessCall) throws {
        try requireMCP()
        guard try EditorLease(self) == nil else { throw PadError("MacでDirectorPadを起動してから、もう一度依頼してください。") }
        try locked {
            try requireMCP()
            guard call.live, call.peer.supportsAccess == true, try connections().contains(call.peer) else {
                throw PadError("接続が終了しました。")
            }
            try file(call).save(call)
        }
    }

    func waitForAccess(_ call: AccessCall) throws -> AccessAnswer {
        let url = file(call)
        defer { cancelAccess(call) }
        while call.live {
            guard let record = try? url.load(AccessCall.self), record.id == call.id,
                  record.peer == call.peer else { throw PadError("アクセス依頼を取り消しました。") }
            if record.answer != nil {
                return try locked {
                    try requireMCP()
                    guard let current = try? url.load(AccessCall.self), current.live,
                          current.id == call.id, current.peer == call.peer, let answer = current.answer else {
                        throw PadError("アクセス依頼を取り消しました。")
                    }
                    return answer
                }
            }
            Thread.sleep(forTimeInterval:0.08)
        }
        throw PadError("確認の時間が切れました。DirectorPadを開いてもう一度依頼してください。")
    }
}
