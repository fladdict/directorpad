import SwiftUI
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let pad: Pad
    private let lease: EditorLease
    private let accessDialog = AccessDialogPresenter()
    private lazy var toolbar = WorkspaceToolbar(pad)
    var window: NSWindow!
    var status: NSStatusItem!
    var hotKey: EventHotKeyRef?
    var keys: Any?
    init(_ store: Store, lease: EditorLease) {
        self.lease = lease
        pad = Pad(store)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let view = NSHostingView(rootView:Workspace(pad:pad).overlay { ToolbarHintOverlay(hints:toolbar.hints) })
        let initialSize = NSSize(width:1040,height:648)
        window = NSWindow(contentRect:NSRect(origin:.zero,size:initialSize),
                          styleMask:[.titled,.closable,.miniaturizable,.resizable],
                          backing:.buffered,defer:false)
        window.title = "DirectorPad"
        window.appearance = NSAppearance(named:.aqua)
        window.acceptsMouseMovedEvents = true
        toolbar.install(on:window)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setContentSize(initialSize)
        window.center()
        window.setFrameAutosaveName("Workspace")
        pad.window = window
        pad.onPromptChanged = { [weak self] prompt in
            guard let self else { return }
            self.accessDialog.present(prompt,pad:self.pad)
        }
        menu()
        pad.activate()
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,_ in
            (NSApp.delegate as? AppDelegate)?.pad.capture()
            return noErr
        },1,&spec,nil,nil)
        pad.globalKey = RegisterEventHotKey(UInt32(kVK_ANSI_2),UInt32(cmdKey | shiftKey),
                EventHotKeyID(signature:0x44504144,id:1),GetApplicationEventTarget(),0,&hotKey) == noErr
        keys = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp]) { [weak self] event in
            if event.type == .keyUp {
                if event.keyCode == 49 { self?.pad.canvas?.hand = false }
                return event
            }
            guard let self else { return event }
            if event.keyCode == 53 && self.pad.showCaptureHelp && event.window === self.window {
                self.pad.showCaptureHelp = false
                return nil
            }
            guard event.window === self.window, self.pad.panel == nil, self.pad.board != nil,
                  self.pad.historyProblem == nil, self.window.attachedSheet == nil,
                  !(self.window.firstResponder is NSTextView), self.pad.textField == nil else { return event }
            let modifiers = event.modifierFlags.intersection([.command,.option,.control])
            if let history = self.pad.focusedHistory {
                if history.handleHistoryKey(event) { return nil }
                if modifiers.isEmpty, let tool = Tool.allCases.first(where:{ $0.key == event.charactersIgnoringModifiers }) {
                    self.window.makeFirstResponder(self.pad.canvas)
                    self.pad.tool = tool
                    return nil
                }
            }
            if modifiers == .command, ["+","="].contains(event.characters ?? "") {
                self.zoomIn()
                return nil
            }
            guard modifiers.isEmpty else { return event }
            if event.keyCode == 49 { self.pad.canvas?.hand = true; return nil }
            if event.keyCode == 53 { self.pad.canvas?.cancelOperation(nil); return nil }
            if [51,117].contains(event.keyCode) { self.pad.deleteSelected(); return nil }
            if let tool = Tool.allCases.first(where: { $0.key == event.charactersIgnoringModifiers }) {
                self.pad.tool = tool
                return nil
            }
            return event
        }
        Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            guard let self else { return }
            self.pad.pollConnections()
            self.status.button?.title = self.pad.unseen > 0 ? " \(self.pad.unseen)" : ""
        }
    }

    func menu() {
        let main = NSMenu()
        func group(_ title:String) -> NSMenu {
            let item = NSMenuItem()
            main.addItem(item)
            let menu = NSMenu(title:title)
            item.submenu = menu
            return menu
        }
        func add(_ menu:NSMenu,_ title:String,_ action:Selector,_ key:String = "") {
            let item = menu.addItem(withTitle:title,action:action,keyEquivalent:key)
            item.target = self
        }
        let app = group("DirectorPad")
        add(app,"AI 接続…",#selector(connect),",")
        add(app,"画面収録の設定…",#selector(screenSettings))
        add(app,"保存とプライバシー…",#selector(storage))
        app.addItem(.separator())
        app.addItem(withTitle:"DirectorPad を隠す",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"DirectorPad を終了",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = group("ファイル")
        add(file,"範囲を撮影",#selector(capture),"2")
        file.items.last?.keyEquivalentModifierMask = [.command,.shift]
        add(file,"画像を開く…",#selector(choose),"o")
        add(file,"PNGで保存…",#selector(exportPNG),"s")
        file.addItem(.separator())
        add(file,"AIと共有…",#selector(share),"\r")
        add(file,"共有と返答…",#selector(inbox))
        file.addItem(.separator())
        file.addItem(withTitle:"閉じる",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = group("編集")
        add(edit,"取り消す",#selector(undoMark),"z")
        add(edit,"やり直す",#selector(redoMark),"Z")
        edit.addItem(.separator())
        for (name,selector,key) in [("カット","cut:","x"),("コピー","copy:","c"),("貼り付け","paste:","v"),("すべてを選択","selectAll:","a")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(selector),keyEquivalent:key)
        }
        add(edit,"複製",#selector(duplicate),"d")
        add(edit,"選択した注釈を削除",#selector(removeMark))
        let view = group("表示")
        add(view,"作業一覧を表示",#selector(toggleHistory),"s")
        view.items.last?.keyEquivalentModifierMask = [.command,.control]
        view.addItem(.separator())
        add(view,"拡大",#selector(zoomIn),"+")
        add(view,"縮小",#selector(zoomOut),"-")
        add(view,"全体を表示",#selector(fit),"0")
        let win = group("ウインドウ")
        add(win,"DirectorPad を表示",#selector(show))
        NSApp.windowsMenu = win
        let help = group("ヘルプ")
        add(help,"サンプルで試す",#selector(trySample))
        help.addItem(.separator())
        add(help,"ChatGPT の MCP 登録手順…",#selector(chatGPTSetup))
        NSApp.mainMenu = main
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName:"pencil.and.outline",accessibilityDescription:"DirectorPad")
        status.button?.imagePosition = .imageLeading
        let quick = NSMenu()
        add(quick,"DirectorPad を表示",#selector(show))
        add(quick,"範囲を撮影   ⇧⌘2",#selector(capture))
        add(quick,"共有と返答…",#selector(inbox))
        quick.addItem(.separator())
        quick.addItem(withTitle:"終了",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"")
        status.menu = quick
    }
    func validateMenuItem(_ item:NSMenuItem) -> Bool {
        if item.action == #selector(show) { return true }
        if pad.panel != nil || NSApp.modalWindow != nil || window?.attachedSheet != nil { return false }
        if item.action == #selector(inbox) { return pad.hasShareHistory }
        if pad.historyProblem != nil {
            return item.action == #selector(storage) || item.action == #selector(connect) || item.action == #selector(screenSettings)
        }
        switch item.action {
        case #selector(trySample): return !pad.capturing && pad.saveProblem == nil
        case #selector(toggleHistory):
            item.title = pad.historyVisible ? "作業一覧を隠す" : "作業一覧を表示"
            return !pad.recent.isEmpty
        case #selector(undoMark): return typingUndo?.canUndo ?? !pad.past.isEmpty
        case #selector(redoMark): return typingUndo?.canRedo ?? !pad.future.isEmpty
        case #selector(share): return pad.board != nil && pad.saveProblem == nil
        case #selector(exportPNG),#selector(copy(_:)):
            if let history = pad.focusedHistory { return history.selectedIDs.count == 1 }
            return pad.board != nil
        case #selector(duplicate):
            if let history = pad.focusedHistory { return !history.selectedIDs.isEmpty }
            return !pad.selectedIDs.isEmpty
        case #selector(removeMark),#selector(cut(_:)): return pad.focusedHistory == nil && !pad.selectedIDs.isEmpty
        case #selector(zoomIn): return pad.board != nil && pad.zoomStatus.canEnlarge
        case #selector(zoomOut): return pad.board != nil && pad.zoomStatus.canReduce
        case #selector(fit): return pad.board != nil
        case #selector(selectAll(_:)): return pad.focusedHistory != nil || pad.board?.marks.isEmpty == false
        default: return true
        }
    }
    @objc func copy(_ sender:Any?) {
        if let history = pad.focusedHistory {
            let ids = history.selectedIDs
            if ids.count == 1, let id = ids.first { history.copyImage(id) }
            return
        }
        if pad.selectedIDs.isEmpty { pad.copy() }
        else { pad.copySelection(to:.general) }
    }
    @objc func cut(_ sender:Any?) { pad.copySelection(to:.general,cut:true) }
    @objc func selectAll(_ sender:Any?) {
        if let history = pad.focusedHistory { history.selectAll(sender) }
        else { pad.selectAllMarks() }
    }
    @objc func duplicate() {
        if let history = pad.focusedHistory { history.duplicateRows(history.selectedIDs) }
        else { pad.duplicate() }
    }
    @objc func zoomIn() { pad.zoomIn() }
    @objc func zoomOut() { pad.zoomOut() }
    @objc func fit() { pad.fitCanvas() }
    @objc func paste(_ sender:Any?) { pad.paste() }
    @objc func show() { pad.activate() }
    @objc func choose() { pad.choose() }
    @objc func trySample() { pad.activate(); pad.trySample() }
    @objc func capture() { pad.capture() }
    @objc func screenSettings() { pad.openCaptureSettings() }
    @objc func share() { pad.panel = .share }
    @objc func inbox() { pad.activate(); pad.panel = .inbox }
    @objc func connect() { pad.panel = .connection }
    @objc func storage() { pad.activate(); pad.panel = .storage }
    @objc func chatGPTSetup() {
        UserDefaults.standard.set(AIClient.chatGPT.rawValue,forKey:AIClient.guideKey)
        pad.activate()
        pad.panel = .connection
    }
    @objc func exportPNG() { pad.export() }
    private var typingUndo: UndoManager? { pad.textField?.currentEditor()?.undoManager }
    @objc func undoMark() {
        if let typingUndo { typingUndo.undo() } else { pad.undo() }
    }
    @objc func redoMark() {
        if let typingUndo { typingUndo.redo() } else { pad.redo() }
    }
    @objc func removeMark() { pad.deleteSelected() }
    @objc func toggleHistory() { pad.historyVisible.toggle() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            try pad.prepareToQuit()
            return .terminateNow
        } catch {
            pad.activate()
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "保存を完了できませんでした"
            alert.informativeText = error.localizedDescription + "\n編集に戻って再試行するか、PNGとして保存できます。保存せずに終了すると、未保存の変更は失われます。"
            alert.addButton(withTitle:"編集に戻る").keyEquivalent = "\r"
            alert.addButton(withTitle:"保存せずに終了").hasDestructiveAction = true
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }
    func applicationDidResignActive(_ notification: Notification) {
        pad.canvas?.hand = false
        pad.canvas?.panStart = nil
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        show()
        return true
    }
}

// Launch through Launch Services to check this exact signed app after an update.
// Preflight has no prompt, reads no pixels and never opens settings or the store.
if CommandLine.arguments.contains("--check-capture-access") {
    print(MacCapture().authorized ? "capture: allowed" : "capture: unavailable")
    exit(0)
}

// Open just the guide alongside an existing editor without opening the workspace twice.
if CommandLine.arguments.contains("--capture-settings") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let guide = CaptureGuide()
    guide.onClose = { app.terminate(nil) }
    DispatchQueue.main.async { guide.settings() }
    withExtendedLifetime(guide) { app.run() }
    exit(0)
}

do {
    let store = try Store()
    if CommandLine.arguments.contains("--mcp") {
        MCP(store).run()
    } else {
        let app = NSApplication.shared
        guard let lease = try EditorLease(store) else {
            let current = NSRunningApplication.current
            if let id = Bundle.main.bundleIdentifier,
               let running = NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where:{
                   $0 != current && $0.activationPolicy == .regular
               }) {
                running.activate(options:[.activateAllWindows])
            } else {
                throw PadError("別のDirectorPadが作業一覧を使用中です。そちらのウインドウを開いてください。")
            }
            exit(0)
        }
        let delegate = AppDelegate(store,lease:lease)
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
} catch {
    if !CommandLine.arguments.contains("--mcp") {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = "DirectorPadを起動できませんでした"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
    FileHandle.standardError.write(Data(error.localizedDescription.utf8))
    exit(1)
}
