import AppKit

// A list grants short-lived handles to specific revisions, not permanent board IDs.
// With "once", the list and one selected image form a single consent decision.
struct CanvasSelection {
    let scope: AccessRule
    let singleUse: Bool
    let expires: Date
    // A mapping to fresh handles prevents a previous list or another peer
    // from reusing a board ID as a capability.
    let handles: [UUID:(boardID: UUID,revision: Int)]
    let rows: [CanvasInfo]
    init(items: [Board], current: UUID?, scope: AccessRule, singleUse: Bool) {
        self.scope = scope
        self.singleUse = singleUse
        expires = Date().addingTimeInterval(300)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var map = [UUID:(UUID,Int)]()
        rows = items.map { item in
            let handle = UUID()
            map[handle] = (item.id,item.revision)
            return CanvasInfo(canvasId:handle,isCurrent:item.id == current,
                              width:item.width,height:item.height,annotationCount:item.marks.count,
                              createdAt:item.createdAt.map(iso.string),updatedAt:item.updatedAt.map(iso.string))
        }
        handles = map
    }
}

struct AccessPrompt: Identifiable {
    let call: AccessCall
    let target: Board?
    let authorizedScope: AccessRule
    var id: UUID { call.id }
}

enum AccessDecision { case cancel, deny, once, always }

extension Pad {
    func reloadAccessRules() {
        do {
            accessRules = try store.accessRules()
            rulesIssue = nil
        } catch {
            accessRules = AccessRules()
            rulesIssue = "AIアクセス許可の設定を読み込めません。"
        }
    }

    func setAccess(_ app: AgentApp, to rule: AccessRule) throws {
        defer { reloadAccessRules(); refresh() }
        accessRules = try store.changeAccess(app,to:rule)
        rulesIssue = nil
        for peer in peers where peer.application == app { accessSelections[peer.id] = nil }
        if accessPrompt?.call.peer.application == app { accessPrompt = nil }
    }

    private func checkReady(_ call: AccessCall) throws {
        guard mcpEnabled, call.live, peers.contains(call.peer), call.peer.supportsAccess == true else {
            throw PadError("アクセス依頼が終了しました。")
        }
        if let issue = rulesIssue { throw PadError(issue) }
        if let app = call.peer.application, !verifyLauncher(call.peer.pid,app) {
            throw PadError("接続元のアプリを確認できません。AIアプリを再接続してください。")
        }
        guard historyProblem == nil, saveProblem == nil, !capturing, canvas?.anchor == nil,
              textField == nil else { throw PadError("DirectorPadで編集と保存を終えてから再試行してください。") }
        guard window?.isVisible != false, window?.isMiniaturized != true else {
            throw PadError("DirectorPadのウインドウを開いてから再試行してください。")
        }
    }

    private func failAccess(_ call: AccessCall, _ message: String) {
        do { try store.completeAccess(call) { .failure(message) } }
        catch { store.cancelAccess(call) }
    }

    // Invoked by the editor's existing connection monitor. Never prompt on
    // initialize, ping or tools/list. Do not retarget an open prompt.
    func processAccess(_ calls: [AccessCall]) {
        accessSelections = accessSelections.filter { id, selection in
            selection.expires > Date() && peers.contains { $0.id == id }
        }
        if let shown = accessPrompt {
            if calls.contains(where:{ $0.id == shown.id && $0.live }) { return }
            accessPrompt = nil
            // Let AppKit finish closing the cancelled sheet before presenting another.
            return
        }
        guard let call = calls.first, store.isPending(call) else { return }
        do {
            try checkReady(call)
            let rule = call.peer.application.map { accessRules[$0] } ?? .ask
            guard rule != .denied else {
                throw PadError("アクセスは許可されていません。DirectorPadの「AI 接続」で変更できます。")
            }
            var selected = board
            var effective = rule
            if let handle = call.canvasID {
                guard let list = accessSelections[call.peer.id], list.expires > Date(),
                      let ref = list.handles[handle],
                      let item = recent.first(where:{ $0.id == ref.boardID && $0.revision == ref.revision }),
                      (list.singleUse && rule == .ask || list.scope == rule),
                      list.scope == .all || item.id == board?.id else {
                    throw PadError("画像の選択が無効になりました。list_canvases で一覧を取得し直してください。")
                }
                selected = item
                effective = list.scope
                if list.singleUse { accessSelections[call.peer.id] = nil }
            }
            guard call.action == .list || selected != nil else {
                throw PadError("DirectorPadで画像を開いてから依頼してください。")
            }
            if effective == .ask || call.original {
                accessPrompt = AccessPrompt(call:call,target:selected,authorizedScope:effective)
            } else {
                try deliver(call,target:selected,scope:effective,once:false)
            }
        } catch { failAccess(call,error.localizedDescription) }
    }

    func decideAccess(_ prompt: AccessPrompt, _ decision: AccessDecision, scope: AccessRule) {
        guard accessPrompt?.id == prompt.id else { return }
        let call = prompt.call
        accessPrompt = nil
        do {
            try checkReady(call)
            guard store.isPending(call) else { return }
            if decision == .deny || decision == .cancel {
                if decision == .deny, let app = call.peer.application, !call.original {
                    try setAccess(app,to:.denied)
                } else {
                    failAccess(call,"今回はアクセスが許可されませんでした。")
                }
                return
            }
            guard scope.allowsReading,
                  decision == .once || (call.peer.application != nil && !call.original) else {
                throw PadError("この接続では今回のみ許可できます。")
            }
            if call.canvasID == nil, board != prompt.target {
                throw PadError("確認中に画像が変わりました。もう一度依頼してください。")
            }
            let chosen = call.original ? (prompt.authorizedScope == .all ? AccessRule.all : .current) : scope
            try deliver(call,target:prompt.target,scope:chosen,once:decision == .once,
                        remember:decision == .always)
        } catch { failAccess(call,error.localizedDescription) }
    }

    private func deliver(_ call: AccessCall, target: Board?, scope: AccessRule, once: Bool,
                         remember: Bool = false) throws {
        guard scope.allowsReading else { throw PadError("画像へのアクセスが必要です。") }
        var snapshot: (Board,Data)?
        var listing: (CanvasSelection,CanvasList)?
        switch call.action {
        case .image:
            guard let target, recent.contains(target),
                  target.id == board?.id || scope == .all else { throw PadError("画像の選択が変わりました。") }
            snapshot = (target,try historyPNG(target.id))
        case .list:
            let items = scope == .all ? recent : recent.filter { $0.id == board?.id }
            let selection = CanvasSelection(items:items,current:board?.id,scope:scope,singleUse:once)
            listing = (selection,CanvasList(scope:scope,singleUse:once,items:selection.rows))
        }
        try historyStorage.whileCurrent {
            try store.completeAccess(call) {
                if remember, let app = call.peer.application {
                    accessRules = try store.rememberAccess(app,scope:scope)
                }
                if let listing { return .list(listing.1) }
                guard let snapshot else { throw PadError("画像を確認できません。") }
                let request = try store.makeSnapshot(snapshot.0,png:snapshot.1,peer:call.peer,
                                                     original:call.original,accessID:call.id)
                return .image(request.id)
            }
        }
        if let listing {
            accessSelections[call.peer.id] = listing.0
            notify("\(call.peer.label) に画像の一覧を渡しました")
        }
    }
}
