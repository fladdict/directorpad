import Foundation

extension Store {
    private var signal: URL { root.child("requests-changed.json") }
    func signalRequestChange() {
        // A hint only. Older extensions and missed notifications are covered by a periodic full read.
        try? signal.save(UUID())
    }
    var requestToken: UUID? { try? signal.load(UUID.self) }
}

struct ConnectionState {
    let enabled: Bool
    let peers: [Peer]
    let token: UUID?
    let requests: [Request]?
    let pending: [AccessCall]
    let shouldNotify: Bool

    init(_ store: Store, lastToken: UUID? = nil, force: Bool = true, poll: Bool = false) throws {
        enabled = store.mcpEnabled
        peers = try store.connections()
        pending = enabled && poll ? try store.pendingAccess(for:peers) : []
        shouldNotify = poll
        // Sample before scanning, so a concurrent update will trigger another scan.
        token = store.requestToken
        requests = force || token != lastToken ? try store.requests() : nil
    }
}

final class ConnectionMonitor {
    private var generation = 0
    private var polling = false
    private var lastToken: UUID?
    private var lastFullRead = Date.distantPast

    private func apply(_ result: Result<ConnectionState,Error>, to pad: Pad) {
        switch result {
        case .success(let state):
            if state.requests != nil {
                lastToken = state.token
                lastFullRead = Date()
            }
            pad.applyConnections(state)
        case .failure:
            // Never keep offering a stale target or show a modal error every second.
            if !pad.peers.isEmpty { pad.peers = [] }
            if let prompt = pad.accessPrompt { pad.store.cancelAccess(prompt.call) }
            pad.accessPrompt = nil
            pad.accessSelections.removeAll()
            if pad.connectionIssue == nil {
                pad.connectionIssue = "接続状況を確認できません。保存先のアクセス権を確認し、再接続してください。"
            }
        }
    }

    func refresh(_ pad: Pad) {
        generation &+= 1
        apply(Result { try ConnectionState(pad.store) },to:pad)
    }

    func poll(_ pad: Pad) {
        guard !polling, pad.mcpEnabled || pad.connectionIssue != nil else { return }
        polling = true
        let start = generation, store = pad.store, token = lastToken
        let force = Date().timeIntervalSince(lastFullRead) >= 10
        DispatchQueue.global(qos:.utility).async { [weak pad] in
            let result = Result { try ConnectionState(store,lastToken:token,force:force,poll:true) }
            DispatchQueue.main.async { [weak pad] in
                self.polling = false
                // A user action such as revoke or delete always wins over an older poll.
                guard let pad, self.generation == start else { return }
                self.apply(result,to:pad)
            }
        }
    }
}

extension Pad {
    func refresh() { connectionMonitor.refresh(self) }
    func pollConnections() { connectionMonitor.poll(self) }
}
