import SwiftUI
import UniformTypeIdentifiers

enum Panel: String, Identifiable {
    case share, inbox, connection, storage
    var id: String { rawValue }
}

final class Pad: ObservableObject {
    let store: Store
    weak var window: NSWindow?
    weak var textField: AnnotationField?
    var image: NSImage?
    @Published var board: Board? { didSet { canvas?.hitCache.reset() } }
    weak var canvas: DrawingView?
    let zoomStatus = ZoomStatus()
    @Published var selectedIDs = Set<UUID>() { didSet { canvas?.hitCache.resetSelection() } }
    var selection: UUID? {
        get { selectedIDs.count == 1 ? selectedIDs.first : nil }
        set { selectedIDs = newValue.map { [$0] } ?? [] }
    }
    var selectedMarks: [Mark] {
        board?.marks.filter { selectedIDs.contains($0.id) } ?? []
    }
    @Published private var preferredTool = Tool(rawValue:UserDefaults.standard.string(forKey:"tool") ?? "") ?? .pen
    // Let a first-time user drag a sample mark without changing the next capture's tool.
    @Published var initialTool: Tool?
    @Published var sampleID: UUID?
    var guidedSample: Bool { sampleID != nil && board?.id == sampleID }
    var tool: Tool {
        get { initialTool ?? preferredTool }
        set {
            textField?.finish()
            initialTool = nil
            preferredTool = newValue
            selection = nil
            UserDefaults.standard.set(newValue.rawValue,forKey:"tool")
        }
    }
    @Published var ink = UserDefaults.standard.string(forKey:"ink") ?? "F43F38" {
        didSet { UserDefaults.standard.set(ink,forKey:"ink") }
    }
    @Published var weight: CGFloat = CGFloat(UserDefaults.standard.integer(forKey:"weight")).nonzero ?? 4 {
        didSet { UserDefaults.standard.set(Int(weight),forKey:"weight") }
    }
    @Published var textSize: CGFloat = CGFloat(UserDefaults.standard.integer(forKey:"textSize")).nonzero ?? 20 {
        didSet { UserDefaults.standard.set(Int(textSize),forKey:"textSize") }
    }
    @Published var annotationPicker: AnnotationPicker?
    @Published var panel: Panel? {
        willSet { if newValue != nil { textField?.finish() } }
    }
    @Published var message: String?
    @Published var failure: String?
    @Published private(set) var mcpEnabled = false
    @Published var peers = [Peer]()
    @Published var requests = [Request]()
    @Published var accessRules = AccessRules()
    @Published var rulesIssue: String?
    var accessSelections: [UUID:CanvasSelection] = [:]
    var accessPrompt: AccessPrompt? {
        didSet { if oldValue?.id != accessPrompt?.id { onPromptChanged?(accessPrompt) } }
    }
    var onPromptChanged: ((AccessPrompt?) -> Void)?
    var verifyLauncher: (pid_t,AgentApp) -> Bool = { pid,app in
        guard let parent = AgentApp.parent(of:pid) else { return false }
        return AgentApp.identify(launcher:parent) == app && AgentApp.parent(of:pid) == parent
    }
    let connectionMonitor = ConnectionMonitor()
    @Published var connectionIssue: String?
    // A single Undo step can also cover several thumbnails cleared together.
    typealias MarkSnapshot = [UUID:[Mark]]
    enum EditStep {
        case marks(MarkSnapshot)
        case order([UUID])
    }
    @Published var past = [EditStep]()
    @Published var future = [EditStep]()
    @Published var recent = [Board]()
    @Published var historyVisible = UserDefaults.standard.object(forKey:"historyVisible") as? Bool ?? true {
        didSet { UserDefaults.standard.set(historyVisible,forKey:"historyVisible") }
    }
    @Published var globalKey = false
    @Published var showCaptureHelp = false
    private var captureID: UUID?
    var capturing: Bool { captureID != nil }
    private let captureSource: CaptureSource
    let captureGuide = CaptureGuide()
    var hasShareHistory: Bool { !requests.isEmpty || connectionIssue != nil }
    var unseen: Int { requests.filter { $0.resultID != nil && !$0.opened }.count }
    var historyStorage: HistoryStorage
    @Published var historyProblem: String?
    @Published var saveProblem: SaveProblem?
    @Published var maintenanceIssue: String?
    var pendingImport: Data?

    init(_ store: Store, captureSource: CaptureSource = MacCapture()) {
        self.store = store
        self.captureSource = captureSource
        historyStorage = HistoryStorage(store)
        reloadAccessRules()
        reloadHistory()
        refresh()
    }

    func applyConnections(_ state: ConnectionState) {
        if state.enabled != mcpEnabled {
            mcpEnabled = state.enabled
            accessSelections.removeAll()
            reloadAccessRules()
        }
        if state.peers != peers { peers = state.peers }
        if let latest = state.requests, latest != requests {
            if state.shouldNotify {
                let fetched = Set(requests.lazy.filter(\.fetched).map(\.id))
                if let fetch = latest.first(where:{
                    $0.accessID != nil && $0.fetched && !$0.revoked && !fetched.contains($0.id)
                }) {
                    notify("\(fetch.peer.label) が画像を取得しました")
                }
            }
            requests = latest
        }
        if connectionIssue != nil { connectionIssue = nil }
        if state.shouldNotify || !state.enabled { processAccess(state.pending) }
    }

    func setMCPEnabled(_ enabled: Bool) throws {
        defer { refresh() }
        try store.setMCPEnabled(enabled)
    }

    func notify(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }
    func attempt(_ body: () throws -> Void) {
        do { try body() } catch { failure = error.localizedDescription }
    }

    func apply(_ marks: [Mark]) {
        guard var item = board, marks != item.marks else { return }
        remember(.marks([item.id:item.marks]))
        item.marks = marks
        save(item)
    }
    func remember(_ previous: EditStep) {
        past = Array((past + [previous]).suffix(80))
        future.removeAll()
    }

    private func restore(_ step: EditStep) throws -> EditStep {
        switch step {
        case .marks(let marks): return .marks(try restoreMarks(marks))
        case .order(let order): return .order(try restoreOrder(order))
        }
    }
    func commit(_ mark: Mark) {
        guard var marks = board?.marks else { return }
        if let index = marks.firstIndex(where: { $0.id == mark.id }) { marks[index] = mark }
        else { marks.append(mark) }
        apply(marks)
    }
    var selectedMark: Mark? {
        guard let selection else { return nil }
        return board?.marks.first { $0.id == selection }
    }
    var selectedSegment: Mark? {
        guard let mark = selectedMark,
              mark.tool.isSegment, mark.points.count == 2 else { return nil }
        return mark
    }
    func toggleArrow() {
        guard var item = selectedSegment else { return }
        item.tool = item.tool == .arrow ? .line : .arrow
        item.bend = nil
        commit(item)
    }
    func straightenArrow() {
        guard var item = selectedSegment, item.bend != nil else { return }
        item.bend = nil
        commit(item)
    }
    func reverseArrow() {
        guard var item = selectedSegment, item.tool == .arrow else { return }
        item.points.reverse()
        if let bend = item.bend { item.bend = -bend }
        commit(item)
    }
    func deleteSelected() {
        guard !selectedIDs.isEmpty, let marks = board?.marks else { return }
        apply(marks.filter { !selectedIDs.contains($0.id) })
        self.selection = nil
    }
    func undo() {
        textField?.finish()
        guard let step = past.last else { return }
        attempt {
            let inverse = try restore(step)
            past.removeLast()
            future.append(inverse)
        }
    }
    func redo() {
        textField?.finish()
        guard let step = future.last else { return }
        attempt {
            let inverse = try restore(step)
            future.removeLast()
            past.append(inverse)
        }
    }
    func choose() {
        textField?.finish()
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.png,.jpeg,.tiff,.heic,.webP,.gif]
        if picker.runModal() == .OK, let url = picker.url { read(url) }
    }
    func read(_ url: URL) {
        attempt { try open(Data(contentsOf:url,options:.mappedIfSafe)) }
    }
    func paste() {
        let pb = NSPasteboard.general
        if board != nil, pb.types?.contains(Self.annotationType) == true {
            pasteAnnotations(from:pb)
        } else if let data = pb.data(forType:.png) ?? pb.data(forType:.tiff) { attempt { try open(data) } }
        else if let url = (pb.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first {
            read(url)
        } else { failure = "クリップボードに画像がありません。" }
    }
    func copyImage() throws {
        guard let board else { throw PadError("まず画像を取り込んでください。") }
        try copyImage(board.id,to:.general)
    }
    func copyImage(_ id: UUID, to pb: NSPasteboard) throws {
        let data = try historyPNG(id)
        pb.clearContents()
        guard pb.setData(data,forType:.png) else { throw PadError("コピーできませんでした。") }
    }
    func copy() {
        attempt {
            try copyImage()
            notify("注釈付き画像をコピーしました")
        }
    }
    func export() {
        if let board { exportImage(board.id) }
    }
    func exportImage(_ id: UUID) {
        let source: (NSImage,Board)
        do { source = try historyImage(id) }
        catch { failure = error.localizedDescription; return }
        let save = NSSavePanel()
        save.allowedContentTypes = [.png]
        save.nameFieldStringValue = "DirectorPad.png"
        if save.runModal() == .OK, let url = save.url {
            attempt {
                try Drawing.export(source.0,board:source.1).write(to:url,options:.atomic)
                notify(saveProblem == nil ? "PNGを書き出しました" : "PNGを書き出しました。編集内容は未保存です。")
            }
        }
    }
    func activate() {
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }
    func openCaptureSettings() {
        guard !capturing else { return }
        showCaptureHelp = false
        captureGuide.settings()
    }
    func capture() {
        guard !capturing, historyProblem == nil, panel == nil, NSApp.modalWindow == nil, window?.attachedSheet == nil else { return }
        guard captureSource.authorized else {
            showCaptureHelp = true
            if window != nil { activate() }
            return
        }
        showCaptureHelp = false
        textField?.finish()
        do { try flushChanges() } catch { failure = error.localizedDescription; return }
        let id = UUID()
        captureID = id
        captureGuide.close()
        window?.orderOut(nil)
        captureSource.start { [weak self] result in
            guard let self, self.captureID == id else { return }
            self.completeCapture(result)
        }
    }

    private func completeCapture(_ result: Result<Data?,Error>) {
        captureID = nil
        // Show the new board on the first frame back in the editor.
        defer { if window != nil { activate() } }
        switch result {
        case .success(let data):
            if let data { attempt { try open(data) } }
        case .failure(let error):
            failure = error.localizedDescription + "\n別の方法で撮るには、⌃⇧⌘4 で範囲を選び、DirectorPad に ⌘V で貼り付けてください。"
        }
    }

    func publish(to peer: Peer, note: String, original: Bool, previewed: Board? = nil) throws {
        textField?.finish()
        try flushChanges()
        guard var item = board, let image else { throw PadError("まず画像を取り込んでください。") }
        if let previewed, previewed.id != item.id || previewed.placement != item.placement {
            throw PadError("画像が変更されました。共有画面を開き直して内容を確認してください。")
        }
        if item.note != note {
            item.note = note
            save(item)
            try flushChanges()
            guard let current = board else { throw PadError("画像を確認できません。") }
            item = current
        }
        let png = try Drawing.export(image,board:item)
        let sent = try historyStorage.whileCurrent {
            try store.publish(item,png:png,peer:peer,original:original)
        }
        refresh()
        panel = nil
        notify("\(peer.name) に共有しました。AI 側で依頼を開始してください（\(sent.label)）")
    }

    func revoke(_ request: Request) throws {
        try store.update(request.id) { r,_ in r.revoked = true }
        refresh()
    }

    func result(_ request: Request) throws {
        if let existing = recent.first(where: { $0.sourceRequest == request.id }) {
            try show(existing)
        } else {
            try open(Data(contentsOf:store.folder(request.id).child("result.png")),source:request.id)
        }
        panel = nil
    }
}

private extension CGFloat {
    var nonzero: CGFloat? { self == 0 ? nil : self }
}
