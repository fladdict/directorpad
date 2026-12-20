import AppKit

extension DrawingView {
    // These annotations live in the margins, in window points. Keep them out
    // of the editable image, thumbnails, pasteboard and MCP requests.
    var sampleGuides: [Mark] {
        guard pad.guidedSample, zoom == 1, pan == .zero, bounds.width >= 480,
              paper.minY >= 50, let board = pad.board else { return [] }
        let blue = "1463D6"
        let font = min(17,bounds.width/46)
        let gap = min(64,paper.minY*0.51)
        func label(_ text: String, endingAt end: CGPoint, tilt: CGFloat) -> Mark {
            var mark = Mark(tool:.text,color:blue,width:font/5.5,points:[.zero],text:text,rotationDegrees:tilt)
            let size = mark.bounds.size
            mark.points = [CGPoint(x:end.x-size.width,y:end.y-size.height/2)]
            return mark
        }
        func pointer(_ a: CGPoint, _ b: CGPoint, _ bend: CGFloat) -> Mark {
            Mark(tool:.arrow,color:blue,width:2.6,points:[a,b],bend:bend)
        }

        // The sharing button is right-aligned. The drawing palette is
        // centered on the canvas, even while the sidebar is animating.
        let share = CGPoint(x:bounds.maxX-104,y:8)
        let shareTail = CGPoint(x:share.x-60,y:gap)
        let tools = CGPoint(x:bounds.midX-25,y:bounds.maxY-8)
        let toolTail = CGPoint(x:tools.x-54,y:bounds.maxY-gap)
        let shareLabel = label("「AIと共有」で画像を渡せます",endingAt:CGPoint(x:shareTail.x-11,y:shareTail.y+4),tilt:-2)
        var marks = [
            shareLabel,
            pointer(shareTail,share,0.21),
            label("下のツールで画像に指示を書けます",endingAt:CGPoint(x:toolTail.x-12,y:toolTail.y-4),tilt:2),
            pointer(toolTail,tools,-0.21)
        ]
        guard pad.textField == nil, anchor == nil else { return marks }
        func hint(_ message: String) {
            let mark = label(message,endingAt:CGPoint(x:bounds.midX-70,y:gap),tilt:1)
            if mark.imageBounds.minX > 8 { marks.append(mark) }
        }
        if pad.tool == .arrow {
            hint("V を押して矢印を選ぶと曲げられます")
        } else if let arrow = pad.selectedSegment, arrow.bendHandle(scale:scale) != nil {
            hint("中央の◇をドラッグしてカーブを調整")
        } else if pad.tool == .select, pad.selectedIDs.isEmpty, board.revision == 0,
                  let text = board.marks.first(where:{ $0.tool == .text }) {
            let tip = CGPoint(x:paper.minX+text.imageCorners[0].x*scale+12,
                              y:paper.minY+text.imageCorners[0].y*scale-8)
            let turn = CGPoint(x:min(tip.x-54,shareLabel.imageBounds.minX-42),y:gap)
            let edit = label("文字はダブルクリックで編集",endingAt:CGPoint(x:turn.x-10,y:turn.y-4),tilt:2)
            if edit.imageBounds.minX > 8, tip.x < shareLabel.imageBounds.minX {
                marks.append(edit)
                marks.append(pointer(turn,tip,-0.15))
            }
        } else if board.revision > 0, pad.selectedIDs.isEmpty {
            hint("自分の画面は ⇧⌘2 で撮影できます")
        }
        return marks
    }
}
