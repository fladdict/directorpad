import SwiftUI

// Only an explicit Settings action (or --capture-settings) opens this guide.
// No saved request or permission change can reopen it or launch a capture.
final class CaptureGuide: ObservableObject {
    static let size = CGSize(width:472,height:214)
    @Published private(set) var allowed = false
    @Published var fallback = false
    private var panel: NSPanel?
    private var timer: Timer?
    private var lastSettings: CGRect?
    var onClose: (() -> Void)?

    func settings() {
        refresh()
        let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        fallback = !NSWorkspace.shared.open(url)
        present()
    }

    func refresh() {
        let access = CGPreflightScreenCaptureAccess()
        if allowed != access { allowed = access }
    }

    func close() {
        guard let panel else { return }
        timer?.invalidate()
        timer = nil
        panel.orderOut(nil)
        self.panel = nil
        lastSettings = nil
        fallback = false
        onClose?()
    }

    // Window server coordinates start at the upper left of the primary display.
    static func origin(size: CGSize, settings: CGRect?, visible: CGRect) -> CGPoint {
        let center = settings.map { $0.midX + min(115, $0.width * 0.15) } ?? visible.midX
        let below = settings.map { $0.minY - size.height - 8 } ?? visible.minY + 24
        let x = min(visible.maxX - size.width - 8, max(visible.minX + 8, center - size.width / 2))
        var y = max(visible.minY + 8, below)
        if let settings, below < visible.minY, settings.maxX + 12 + size.width <= visible.maxX {
            return CGPoint(x:settings.maxX + 8,y:max(visible.minY + 8,settings.minY))
        }
        if let settings, below < visible.minY, settings.minX - size.width - 12 >= visible.minX {
            return CGPoint(x:settings.minX - size.width - 8,y:max(visible.minY + 8,settings.minY))
        }
        y = min(visible.maxY - size.height - 8,y)
        return CGPoint(x:x,y:y)
    }

    private func present() {
        if panel == nil {
            let window = NSPanel(contentRect:NSRect(origin:.zero,size:Self.size),
                                 styleMask:[.nonactivatingPanel,.borderless],
                                 backing:.buffered,defer:false)
            window.title = "DirectorPad 画面収録"
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = true
            window.isFloatingPanel = true
            window.level = .floating
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            window.contentView = NSHostingView(rootView:CaptureGuideView(guide:self))
            panel = window
        }
        lastSettings = nil
        position()
        panel?.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval:1.2,repeats:true) { [weak self] _ in
            guard let self else { return }
            self.refresh()
            self.position()
        }
    }

    // Read only the Settings window's frame. No screenshots or Accessibility access.
    private func settingsFrame() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.systempreferences").first,
              let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String:Any]] else { return nil }
        for info in windows {
            guard info[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String:Any],
                  let rect = CGRect(dictionaryRepresentation:bounds as CFDictionary),
                  rect.width > 480, rect.height > 320 else { continue }
            return CGRect(x:rect.minX,y:primary.frame.maxY - rect.maxY,width:rect.width,height:rect.height)
        }
        return nil
    }

    private func position() {
        guard let panel else { return }
        let frame = settingsFrame()
        if panel.isVisible && (frame == nil || lastSettings == frame) { return }
        lastSettings = frame
        let screen = NSScreen.screens.first { screen in
            guard let frame else { return false }
            return screen.frame.contains(CGPoint(x:frame.midX,y:frame.midY))
        } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrameOrigin(Self.origin(size:panel.frame.size,settings:frame,visible:visible))
    }
}

struct AppFileDrag: NSViewRepresentable {
    var finished: (Bool) -> Void
    final class Source: NSView, NSDraggingSource {
        var finished: ((Bool) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
        override func mouseDown(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter:Bundle.main.bundleURL as NSURL)
            let size = CGFloat(44)
            let p = convert(event.locationInWindow,from:nil)
            item.setDraggingFrame(NSRect(x:p.x-size/2,y:p.y-size/2,width:size,height:size),
                                  contents:NSApp.applicationIconImage)
            beginDraggingSession(with:[item],event:event,source:self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            [.copy,.link,.generic]
        }
        func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
            finished?(!operation.isEmpty)
        }
    }
    func makeNSView(context:Context) -> Source { Source() }
    func updateNSView(_ view:Source,context:Context) { view.finished = finished }
}

struct CaptureGuideView: View {
    @ObservedObject var guide: CaptureGuide
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                Image(systemName:guide.allowed ? "checkmark.circle.fill" : "camera")
                    .font(.system(size:17,weight:.semibold)).foregroundStyle(guide.allowed ? .green : accent)
                Text(guide.allowed ? "画面収録は許可されています" : "範囲撮影を許可する").font(.headline)
                Spacer()
                PanelCloseButton { guide.close() }
            }
            Text(guide.allowed ? "カメラか ⇧⌘2 で、すぐに撮りたい範囲を選べます。" :
                "DirectorPad をオンにします。一覧にない場合は下の行をドラッグ。")
            HStack(spacing:9) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:30,height:30)
                Text("DirectorPad").fontWeight(.medium)
                Spacer()
                Image(systemName:"arrow.up").font(.system(size:16,weight:.bold)).foregroundStyle(accent)
            }.padding(.horizontal,10).frame(height:40)
                .background(.background,in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).stroke(.secondary.opacity(0.25)))
                .overlay(AppFileDrag { accepted in
                    guide.fallback = !accepted
                    guide.refresh()
                }).help("この行を画面収録のアプリ一覧にドラッグ")
            if !guide.allowed {
                Text(guide.fallback
                    ? "「プライバシーとセキュリティ」の画面収録で「＋」を押し、Finder に表示したアプリを追加してください。"
                    : "すでにオンならアプリを開き直してください。署名変更後も撮れない場合は、古い DirectorPad を「−」で外し、この行を追加し直します。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            HStack {
                Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                Button("設定を開く") { guide.settings() }
                Spacer()
            }
        }.font(.system(size:13)).tint(accent).padding(.horizontal,18).padding(.top,10).padding(.bottom,14)
            .frame(width:CaptureGuide.size.width,height:CaptureGuide.size.height,alignment:.topLeading)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
            .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.primary.opacity(0.13)))
    }
}
