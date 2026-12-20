import SwiftUI

// With no selection the controls edit the next mark. A mixed selection can
// have a shared stroke width and a shared text size independently.
struct AnnotationStyle {
    let color: String?
    let hasLines: Bool
    let hasText: Bool
    private let marks: [Mark]
    private let scale: CGFloat
    private let weight: CGFloat
    private let textSize: CGFloat

    init(_ pad: Pad) {
        let selected = pad.selectedMarks
        marks = selected
        scale = pad.styleScale
        weight = pad.weight
        textSize = pad.textSize
        let first = selected.first?.color ?? pad.ink
        color = selected.allSatisfy { $0.color == first } ? first : nil
        hasLines = selected.isEmpty ? pad.tool != .text : selected.contains { $0.tool != .text }
        hasText = selected.isEmpty ? pad.tool == .text : selected.contains { $0.tool == .text }
    }

    var sizeLabel: String {
        if hasLines && hasText { return "線の太さと文字サイズ" }
        return hasText ? "文字サイズ" : "線の太さ"
    }

    func matches(_ size: CGFloat, text: Bool) -> Bool {
        guard text ? hasText : hasLines else { return false }
        if marks.isEmpty { return size == (text ? textSize : weight) }
        return marks.allSatisfy { mark in
            guard (mark.tool == .text) == text else { return true }
            let value = mark.width * scale * (text ? 5.5 * (mark.stretch?.height ?? 1) : 1)
            return abs(value-size) < 0.1
        }
    }
}

enum AnnotationPicker: Int, Identifiable {
    case color, size
    var id: Int { rawValue }
}

struct AnnotationStyleControls: View {
    @ObservedObject var pad: Pad
    var body: some View {
        let style = AnnotationStyle(pad)
        HStack(spacing:4) {
            Button { show(.color) } label: {
                swatch(style.color).frame(width:32,height:32).contentShape(Rectangle())
            }
            .buttonStyle(.plain).modifier(Rollover()).help("色")
            .accessibilityLabel("色")
            .accessibilityValue(style.color.map { Pad.colorNames[$0] ?? "#"+$0 } ?? "複数の色")
            Icon("slider.horizontal.3",style.sizeLabel) { show(.size) }
                .font(.system(size:14))
        }
        .popover(item:$pad.annotationPicker,arrowEdge:.bottom) { kind in
            Group {
                switch kind {
                case .color: colors(style)
                case .size:
                    VStack(spacing:6) {
                        if style.hasLines { sizes(style,text:false) }
                        if style.hasText { sizes(style,text:true) }
                    }
                }
            }.fixedSize().padding(10).foregroundStyle(ink)
        }
        .onChange(of:pad.board?.id) { pad.annotationPicker = nil }
        .onChange(of:pad.tool) { pad.annotationPicker = nil }
        .onChange(of:pad.selectedIDs) { pad.annotationPicker = nil }
        .onDisappear { pad.annotationPicker = nil }
    }

    private func show(_ kind: AnnotationPicker) {
        pad.textField?.finish()
        pad.window?.makeFirstResponder(pad.canvas)
        pad.annotationPicker = kind
    }

    @ViewBuilder private func swatch(_ color: String?) -> some View {
        if let color {
            Circle().fill(Color(nsColor:NSColor(hex:color))).frame(width:18,height:18)
                .overlay(Circle().stroke(.black.opacity(0.15)))
        } else {
            Image(systemName:"circle.lefthalf.filled").font(.system(size:18))
        }
    }

    private func colors(_ style: AnnotationStyle) -> some View {
        HStack(spacing:2) {
            ForEach(Pad.colors,id:\.self) { color in
                let chosen = style.color == color
                let name = Pad.colorNames[color] ?? "#"+color
                Button { pad.setColor(color); pad.annotationPicker = nil } label: {
                    swatch(color).padding(3)
                        .overlay(Circle().stroke(chosen ? ink : .clear,lineWidth:1.6))
                        .frame(width:32,height:32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(Rollover()).help(name)
                .accessibilityLabel(name).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    private func sizes(_ style: AnnotationStyle, text: Bool) -> some View {
        let title = text ? "文字サイズ" : "線の太さ"
        return HStack(spacing:4) {
            Text(title).font(.system(size:12,weight:.medium))
                .frame(width:70,alignment:.leading)
            ForEach(text ? Pad.fontSizes : Pad.widths,id:\.self) { size in
                let chosen = style.matches(size,text:text)
                let name = "\(title) \(Int(size))"
                Button { pad.setSize(size,text:text); pad.annotationPicker = nil } label: {
                    Group {
                        if text { Text("A").font(.system(size:size*0.55+4,weight:.medium)) }
                        else { Capsule().frame(width:20,height:size) }
                    }.frame(width:32,height:32).contentShape(Rectangle())
                        .background(chosen ? accent.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:7))
                }
                .buttonStyle(.plain).modifier(Rollover()).help(name)
                .accessibilityLabel(name).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}
