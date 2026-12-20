import SwiftUI
import UniformTypeIdentifiers

// Select the SwiftUI property wrapper explicitly. Some standalone command-line
// toolchains ship the macOS 27 SDK without the SwiftUI macro plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>

let ink = Color(nsColor:NSColor(hex:"242427"))
let accent = Color(nsColor:NSColor(hex:"1463D6"))
let muted = Color(nsColor:NSColor(hex:"717177"))

struct Rollover: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    @ViewState private var inside = false
    var primary = false

    func body(content: Content) -> some View {
        let active = inside && enabled
        content
            .background(active && !primary ? accent.opacity(0.10) : .clear,in:RoundedRectangle(cornerRadius:8))
            .brightness(active && primary ? 0.06 : 0)
            .animation(.easeOut(duration:0.12),value:active)
            .onHover { inside = $0 }
    }
}

struct ActionStyle: ButtonStyle {
    var fill: Color = accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .padding(.horizontal,15).frame(height:35).foregroundStyle(.white)
            .background(fill,in:RoundedRectangle(cornerRadius:10))
            .modifier(Rollover(primary:true))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct Icon: View {
    let name: String
    let hint: String
    let action: () -> Void
    init(_ name: String, _ hint: String, _ action: @escaping () -> Void) {
        self.name = name; self.hint = hint; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Image(systemName:name).fontWeight(.medium)
                .frame(width:32,height:32).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(Rollover()).help(hint).accessibilityLabel(hint)
    }
}

// A pair of paper prints with a hand-drawn direction arrow.
struct Prints: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:13).fill(Color.white).frame(width:129,height:95)
                .shadow(color:.black.opacity(0.12),radius:8,y:4).rotationEffect(.degrees(-13)).offset(x:-17,y:2)
            Canvas { ctx, _ in
                ctx.fill(Path(roundedRect:CGRect(x:0,y:0,width:122,height:85),cornerRadius:7),
                         with:.linearGradient(Gradient(colors:[Color(red:0.64,green:0.81,blue:0.92),Color(red:1,green:0.92,blue:0.78)]),startPoint:.zero,endPoint:CGPoint(x:10,y:75)))
                ctx.clip(to:Path(roundedRect:CGRect(x:0,y:0,width:122,height:85),cornerRadius:7))
                ctx.fill(Path(ellipseIn:CGRect(x:78,y:13,width:23,height:23)),with:.color(.white.opacity(0.95)))
                var hill = Path()
                hill.move(to:CGPoint(x:-1,y:59))
                hill.addQuadCurve(to:CGPoint(x:74,y:57),control:CGPoint(x:30,y:13))
                hill.addLine(to:CGPoint(x:150,y:97)); hill.addLine(to:CGPoint(x:-1,y:97))
                ctx.fill(hill,with:.color(Color(red:0.23,green:0.55,blue:0.52)))
                var front = Path()
                front.move(to:CGPoint(x:0,y:78))
                front.addCurve(to:CGPoint(x:122,y:44),control1:CGPoint(x:60,y:94),control2:CGPoint(x:87,y:19))
                front.addLine(to:CGPoint(x:122,y:86)); front.addLine(to:CGPoint(x:0,y:86))
                ctx.fill(front,with:.color(Color(red:0.13,green:0.29,blue:0.31)))
            }.frame(width:122,height:85).padding(7)
                .background(.white,in:RoundedRectangle(cornerRadius:13))
                .shadow(color:.black.opacity(0.15),radius:7,y:5).rotationEffect(.degrees(7)).offset(x:10,y:-3)
            Path { p in
                p.move(to:CGPoint(x:5,y:119))
                p.addCurve(to:CGPoint(x:91,y:64),control1:CGPoint(x:4,y:69),control2:CGPoint(x:46,y:51))
                p.addLine(to:CGPoint(x:76,y:46))
                p.move(to:CGPoint(x:91,y:64)); p.addLine(to:CGPoint(x:67,y:75))
            }.stroke(accent,style:StrokeStyle(lineWidth:5,lineCap:.round,lineJoin:.round))
        }.frame(width:220,height:140).accessibilityHidden(true)
    }
}

struct Workspace: View {
    @ObservedObject var pad: Pad
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState var dropping = false
    var body: some View {
        HStack(spacing:0) {
            if pad.historyProblem == nil && !pad.recent.isEmpty {
                HistorySidebar(pad:pad)
                    .modifier(HistoryReveal(visible:pad.historyVisible))
                    .animation(reduceMotion ? nil : .smooth(duration:0.24),value:pad.historyVisible)
                    .allowsHitTesting(pad.historyVisible)
                    .accessibilityHidden(!pad.historyVisible)
            }
            if pad.historyProblem != nil {
                ProtectedHistory(pad:pad).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                VStack(spacing:0) {
                    SaveNotice(pad:pad)
                    canvas
                }
            }
        }.font(.system(size:13)).foregroundStyle(ink).tint(accent)
            .frame(minWidth:835,minHeight:498)
            .preferredColorScheme(.light)
            .sheet(item:$pad.panel) { panel in
                switch panel {
                case .share: ShareView(pad:pad)
                case .connection: ConnectView(pad:pad)
                case .inbox: Inbox(pad:pad)
                case .storage: StorageView(pad:pad)
                }
            }
            .alert("DirectorPad",isPresented:Binding(get:{ pad.failure != nil && pad.failure != pad.historyProblem && pad.panel == nil }, set:{ if !$0 { pad.failure = nil } })) {
                Button("閉じる") { pad.failure = nil }
            } message: { Text(pad.failure ?? "") }
    }

    var canvas: some View {
        ZStack {
            Color(nsColor:NSColor(hex:pad.board == nil ? "F6F6F7" : "E8E9EB"))
            if pad.board != nil {
                VStack(spacing:0) {
                    Surface(pad:pad)
                    tools.padding(.bottom,22)
                }
            } else { empty }
            if dropping {
                RoundedRectangle(cornerRadius:16).strokeBorder(accent,style:StrokeStyle(lineWidth:2,dash:[6,4])).padding(14)
            }
        }.overlay(alignment:.top) {
            if pad.showCaptureHelp {
                HStack(spacing:12) {
                    Image(systemName:"camera").foregroundStyle(accent).font(.system(size:16))
                    VStack(alignment:.leading,spacing:3) {
                        Text("範囲撮影には画面収録の許可が必要です").fontWeight(.medium)
                        Text("許可せずに撮るには ⌃⇧⌘4 で範囲をコピーして、ここに ⌘V で貼り付けます。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("画面収録の設定…",action:pad.openCaptureSettings)
                    Button { pad.showCaptureHelp = false } label: {
                        Image(systemName:"xmark").frame(width:22,height:22).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("閉じる")
                }
                .padding(12)
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:13))
                .shadow(color:.black.opacity(0.1),radius:8,y:3)
                .padding(12)
            } else if let message = pad.message {
                Text(message).font(.system(size:12,weight:.medium))
                    .padding(.horizontal,14).padding(.vertical,7)
                    .foregroundStyle(.white).background(ink,in:Capsule())
                    .padding(.top,8).allowsHitTesting(false)
            }
        }.onDrop(of:[UTType.fileURL],isTargeted:$dropping) { providers in
            guard pad.panel == nil, let first = providers.first else { return false }
            first.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier) { data,_ in
                DispatchQueue.main.async {
                    guard pad.panel == nil else { return }
                    guard let data, let url = URL(dataRepresentation:data,relativeTo:nil), url.isFileURL else {
                        pad.failure = "ドロップした画像を読み込めませんでした。「画像を開く」から選んでください。"
                        return
                    }
                    pad.read(url)
                }
            }
            return true
        }
    }

    var empty: some View {
        VStack(spacing:0) {
            Prints().padding(.bottom,16)
            Text("画像に指示を描く").font(.system(size:27,weight:.bold)).tracking(0.3)
            Text("画面を撮影するか、ここに画像をドロップ").font(.system(size:14)).foregroundStyle(muted).padding(.top,10)
            Button(action:pad.capture) {
                HStack(spacing:10) {
                    Image(systemName:"camera").font(.system(size:17))
                    Text("範囲を撮影").font(.system(size:14,weight:.semibold))
                    Text("⇧⌘2").foregroundStyle(.white.opacity(0.78)).font(.system(size:13))
                }.padding(.vertical,6).padding(.horizontal,8)
            }.buttonStyle(ActionStyle()).padding(.vertical,25)
            HStack(spacing:18) {
                Button(action:pad.choose) { Text("画像を開く  ⌘O").padding(7) }.modifier(Rollover())
                Divider().frame(height:13)
                Button(action:pad.paste) { Text("貼り付け  ⌘V").padding(7) }.modifier(Rollover())
                Divider().frame(height:13)
                Button(action:pad.trySample) { Text("サンプルで試す").padding(7) }
                    .foregroundStyle(accent).modifier(Rollover())
                    .accessibilityHint("注釈付きのサンプルを新しい作業として開きます")
            }.font(.system(size:13,weight:.medium)).buttonStyle(.plain)
            Button("このMacに自動保存 · 保存とプライバシー") { pad.panel = .storage }
                .buttonStyle(.plain).font(.system(size:12)).foregroundStyle(muted).padding(.top,18)
        }.padding(.bottom,28)
    }

    var tools: some View {
        // Reserve two buttons and their padding on both sides. Selection
        // changes must never shift or cover the primary tools.
        let slot = Color.clear.frame(width:84,height:48)
        return HStack(spacing:8) {
            slot
            annotationTools
            slot.overlay(alignment:.leading) { selectionTools }
        }.shadow(color:.black.opacity(0.09),radius:8,y:3)
    }

    private var annotationTools: some View {
        HStack(spacing:4) {
            ForEach(Tool.allCases,id:\.self) { tool in
                Icon(tool.symbol,"\(tool.title)  \(tool.key.uppercased())") {
                    pad.tool = tool
                    pad.window?.makeFirstResponder(nil)
                }.font(.system(size:14)).foregroundStyle(pad.tool == tool ? Color.white : ink)
                    .background(pad.tool == tool ? accent : .clear,in:RoundedRectangle(cornerRadius:8))
                    .accessibilityAddTraits(pad.tool == tool ? .isSelected : [])
            }
            Divider().frame(height:22).padding(.horizontal,5)
            AnnotationStyleControls(pad:pad)
        }.padding(8).background(.white,in:RoundedRectangle(cornerRadius:16))
    }

    @ViewBuilder private var selectionTools: some View {
        if let mark = pad.selectedMark, mark.tool.isSegment || mark.angle != 0 {
            HStack(spacing:4) {
                if mark.tool.isSegment {
                    Icon(mark.tool == .arrow ? Tool.line.symbol : Tool.arrow.symbol,
                         mark.tool == .arrow ? "直線に変更" : "矢印に変更",pad.toggleArrow)
                    if mark.tool == .arrow { Icon("arrow.left.arrow.right","向きを反転",pad.reverseArrow) }
                } else {
                    Icon("rotate.left","回転を戻す",pad.resetRotation)
                }
            }.padding(8).background(.white,in:RoundedRectangle(cornerRadius:16))
        }
    }
}

struct PanelCloseButton: View {
    let close: () -> Void

    var body: some View {
        Button(action:close) {
            Image(systemName:"xmark").font(.system(size:12,weight:.semibold))
                .foregroundStyle(ink.opacity(0.72))
                .frame(width:30,height:30)
                .background(ink.opacity(0.06),in:Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(Rollover()).clipShape(Circle())
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("閉じる")
    }
}

// Only the content scrolls. The title and dismiss control stay reachable
// on shorter displays, including a long setup guide or an error message.
struct AdaptivePanel<Content: View>: View {
    let pad: Pad
    let title: String
    var back: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @ViewState private var height: CGFloat = 400

    var body: some View {
        let available = (pad.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 810
        VStack(spacing:0) {
            HStack(spacing:8) {
                if let back {
                    Button(action:back) {
                        Image(systemName:"chevron.left").font(.system(size:14,weight:.semibold))
                            .frame(width:28,height:30).contentShape(Rectangle())
                    }.buttonStyle(.plain).modifier(Rollover())
                        .accessibilityLabel("共有に戻る").help("共有に戻る")
                }
                Text(title).font(.system(size:19,weight:.bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                PanelCloseButton { pad.panel = nil }
            }
            .padding(.leading,back == nil ? 24 : 16).padding(.trailing,18)
            .frame(height:64)
            ScrollView {
                content().padding(.horizontal,24).padding(.bottom,22)
                    .frame(width:590).fixedSize(horizontal:false,vertical:true)
                    .background(GeometryReader { proxy in
                        Color.clear.onChange(of:proxy.size.height,initial:true) { _, value in height = ceil(value) }
                    })
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height:min(height,max(190,available-172)))
        }
        .frame(width:590).font(.system(size:13))
        .preferredColorScheme(.light).tint(accent)
    }
}
