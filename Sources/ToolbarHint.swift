import SwiftUI

// The toolbar hosts groups of SwiftUI buttons. Track each button's real AppKit
// bounds without intercepting clicks or focus. Only enabled icons need a hint.
struct ToolbarHint: NSViewRepresentable {
    @EnvironmentObject private var hints: ToolbarHints
    @Environment(\.isEnabled) private var enabled
    let title: String
    let shortcut: String

    func makeNSView(context: Context) -> ToolbarHintAnchor { ToolbarHintAnchor(frame:.zero) }
    func updateNSView(_ anchor: ToolbarHintAnchor, context: Context) {
        anchor.enabled = enabled
        anchor.hints = hints
        anchor.title = title
        anchor.shortcut = shortcut
    }
}

final class ToolbarHintAnchor: NSView {
    var enabled = true { didSet { if !enabled { dismiss() } } }
    var title = "" { didSet { if oldValue != title { dismiss() } } }
    var shortcut = "" { didSet { if oldValue != shortcut { dismiss() } } }
    private var timer: Timer?
    private var monitor: Any?
    weak var hints: ToolbarHints?

    override init(frame: NSRect) {
        super.init(frame:frame)
        setAccessibilityElement(false)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],
                                       owner:self,userInfo:nil))
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        dismiss()
        super.viewWillMove(toWindow:newWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        dismiss()
        guard enabled, let window, window.attachedSheet == nil else { return }
        NotificationCenter.default.addObserver(self,selector:#selector(dismiss),
                                                name:NSWindow.didResignKeyNotification,object:window)
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.keyDown,.scrollWheel]) {
            [weak self] event in self?.dismiss(); return event
        }
        timer = Timer.scheduledTimer(withTimeInterval:0.56,repeats:false) { [weak self] _ in
            self?.showHint()
        }
    }

    override func mouseExited(with event: NSEvent) { dismiss() }

    @objc private func dismiss() {
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        NotificationCenter.default.removeObserver(self,name:NSWindow.didResignKeyNotification,object:nil)
        hints?.hide(self)
    }

    private func showHint() {
        guard enabled, let window, let content = window.contentView, window.attachedSheet == nil,
              !isHiddenOrHasHiddenAncestor else { dismiss(); return }
        hints?.show(self,center:convert(bounds,to:content).midX)
        timer = Timer.scheduledTimer(withTimeInterval:2.0,repeats:false) { [weak self] _ in
            self?.dismiss()
        }
    }
}

final class ToolbarHints: ObservableObject {
    struct Item {
        let title: String
        let shortcut: String
        let center: CGFloat
    }
    @Published private(set) var current: Item?
    private weak var owner: ToolbarHintAnchor?

    func show(_ anchor: ToolbarHintAnchor, center: CGFloat) {
        owner = anchor
        current = Item(title:anchor.title,shortcut:anchor.shortcut,center:center)
    }

    func hide(_ anchor: ToolbarHintAnchor) {
        guard owner === anchor else { return }
        current = nil
        owner = nil
    }
}

struct ToolbarHintOverlay: View {
    @ObservedObject var hints: ToolbarHints

    var body: some View {
        GeometryReader { geometry in
            if let item = hints.current {
                ToolbarHintLabel(title:item.title,shortcut:item.shortcut)
                    .alignmentGuide(.leading) { size in
                        -round(max(8,min(item.center-size.width/2,geometry.size.width-size.width-8)))
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.top,5)
            }
        }.allowsHitTesting(false)
    }
}

private struct ToolbarHintLabel: View {
    let title: String
    let shortcut: String

    var body: some View {
        HStack(spacing:9) {
            Text(title).font(.system(size:12,weight:.medium))
            if !shortcut.isEmpty {
                Text(shortcut).font(.system(size:12,weight:.semibold))
                    .padding(.horizontal,5).padding(.vertical,2)
                    .background(.white.opacity(0.16),in:RoundedRectangle(cornerRadius:4))
            }
        }
        .foregroundStyle(.white).padding(.horizontal,10).frame(height:30)
        .background(ink.opacity(0.96),in:RoundedRectangle(cornerRadius:8))
        .fixedSize().accessibilityHidden(true)
    }
}
