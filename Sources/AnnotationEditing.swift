import AppKit

extension Array where Element == Mark {
    var extent: CGRect {
        reduce(CGRect.null) { $0.union($1.imageBounds) }
    }

    // Limit one delta for the whole selection so reaching an edge never distorts the group.
    func shifted(dx: CGFloat, dy: CGFloat, in size: CGSize) -> [Mark] {
        let box = extent
        let x = Swift.min(Swift.max(dx,Swift.min(-box.minX,0)),Swift.max(size.width-box.maxX,0))
        let y = Swift.min(Swift.max(dy,Swift.min(-box.minY,0)),Swift.max(size.height-box.maxY,0))
        return map { $0.offset(x,y) }
    }
}

extension Mark {
    func offset(_ x: CGFloat, _ y: CGFloat) -> Mark {
        var item = self
        item.points = points.map { CGPoint(x:$0.x+x,y:$0.y+y) }
        return item
    }

    // Clipboard, local history and frozen snapshots all feed the same drawing code.
    var validForDrawing: Bool {
        guard tool != .select, !points.isEmpty,
              points.allSatisfy({ abs($0.x) < 1e7 && abs($0.y) < 1e7 }),
              abs(rotationDegrees ?? 0) < 1e7,
              width > 0, width < 1e5, text.count <= 180,
              color.utf8.count == 6, color.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return false }
        if let stretch {
            guard stretch.width > 0, stretch.height > 0,
                  stretch.width < 1e7, stretch.height < 1e7 else { return false }
        }
        if let bend {
            guard tool == .arrow, abs(bend) <= 1 else { return false }
        }
        switch tool {
        case .text: return points.count == 1 && !text.isEmpty
        case .pen: return true
        case .arrow, .line: return points.count == 2 && stretch == nil && angle == 0
        case .rectangle: return points.count == 2
        case .select: return false
        }
    }
}

extension Pad {
    static let annotationType = NSPasteboard.PasteboardType("jp.fladdict.DirectorPad.marks")
    static let colors = ["F43F38","FFAA00","13AA79","207BEE","202124","FFFFFF"]
    static let colorNames = Dictionary(uniqueKeysWithValues:zip(colors,["赤","オレンジ","緑","青","黒","白"]))
    static let widths: [CGFloat] = [2,4,7]
    static let fontSizes: [CGFloat] = [14,20,30]
    var styleScale: CGFloat { canvas?.fitScale ?? 1 }

    func selectAllMarks() {
        guard let board else { return }
        if tool != .select { tool = .select }
        selectedIDs = Set(board.marks.map(\.id))
    }

    func setColor(_ color: String) {
        if selectedIDs.isEmpty { ink = color; return }
        guard let board else { return }
        apply(board.marks.map { mark in
            guard selectedIDs.contains(mark.id) else { return mark }
            var item = mark
            item.color = color
            return item
        })
    }

    func setSize(_ value: CGFloat, text: Bool) {
        if selectedIDs.isEmpty {
            if text { textSize = value } else { weight = value }
            return
        }
        guard let board else { return }
        let scale = styleScale
        apply(board.marks.map { mark in
            guard selectedIDs.contains(mark.id), (mark.tool == .text) == text else { return mark }
            var item = mark
            item.width = value / scale
            if text {
                item.width /= 5.5 * (mark.stretch?.height ?? 1)
                item.fitText(in:board.size)
            }
            return item
        })
    }

    func arrange(front: Bool) {
        guard let board else { return }
        let rest = board.marks.filter { !selectedIDs.contains($0.id) }
        apply(front ? rest + selectedMarks : selectedMarks + rest)
    }

    func resetRotation() {
        guard var item = selectedMark else { return }
        item.rotationDegrees = nil
        commit(item)
    }

    func duplicate() { insertCopies(selectedMarks) }

    func insertCopies(_ originals: [Mark], at point: CGPoint? = nil, offset: Bool = true) {
        guard let board, !originals.isEmpty else { return }
        let bounds = originals.extent
        let factor = min(1,board.size.width/max(bounds.width,1),board.size.height/max(bounds.height,1))
        var copies = originals.map { mark -> Mark in
            var item = mark
            item.id = UUID()
            if factor < 1 {
                item.points = mark.points.map { CGPoint(x:$0.x*factor,y:$0.y*factor) }
                item.width *= factor
            }
            return item
        }
        if offset {
            let box = copies.extent
            let step = 12 / (canvas?.scale ?? 1)
            func delta(_ low: CGFloat, _ high: CGFloat, _ limit: CGFloat, _ target: CGFloat?, _ distance: CGFloat) -> CGFloat {
                let desired = target.map { $0-(low+high)/2 } ?? (high+distance <= limit ? distance : -distance)
                return max(-low,min(desired,limit-high))
            }
            // Repeated paste should reveal the next copy even if the source has not moved.
            let occupied = board.marks.compactMap { $0.points.first }
            for i in 1...24 {
                let distance = step*CGFloat(i)
                let x = delta(box.minX,box.maxX,board.size.width,point?.x,distance)
                let y = delta(box.minY,box.maxY,board.size.height,point?.y,distance)
                let first = copies[0].points[0]
                if point != nil || i == 24 || !occupied.contains(CGPoint(x:first.x+x,y:first.y+y)) {
                    copies = copies.map { $0.offset(x,y) }
                    break
                }
            }
        }
        if tool != .select { tool = .select }
        apply(board.marks+copies)
        selectedIDs = Set(copies.map(\.id))
    }

    func copySelection(to pasteboard: NSPasteboard, cut: Bool = false) {
        let items = selectedMarks
        guard !items.isEmpty, var snapshot = board else { return }
        attempt {
            let data = try JSONEncoder().encode(items)
            snapshot.marks = items
            let png = try Drawing.export(nil,board:snapshot)
            let entry = NSPasteboardItem()
            guard entry.setData(data,forType:Self.annotationType), entry.setData(png,forType:.png)
            else { throw PadError("注釈をコピーできませんでした。") }
            pasteboard.clearContents()
            guard pasteboard.writeObjects([entry]) else { throw PadError("注釈をコピーできませんでした。") }
            if cut { deleteSelected() }
            notify(cut ? "注釈をカットしました" : "選択した注釈をコピーしました")
        }
    }

    func pasteAnnotations(from pasteboard: NSPasteboard, at point: CGPoint? = nil) {
        guard let data = pasteboard.data(forType:Self.annotationType), data.count <= 64*1024*1024,
              let items = try? JSONDecoder().decode([Mark].self,from:data),
              !items.isEmpty, items.allSatisfy(\.validForDrawing) else {
            failure = "注釈を読み込めませんでした。"
            return
        }
        insertCopies(items,at:point)
    }
}
