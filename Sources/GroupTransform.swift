import AppKit

extension DrawingView {
    // This temporary rectangle only describes the interaction frame. It is
    // never added to the board and cannot be exported as an annotation.
    func groupBox(_ marks: [Mark]) -> SelectionBox? {
        guard marks.count > 1, let first = marks.first else { return nil }
        var frame = marks.extent
        if frame.width < 0.001 { frame = frame.insetBy(dx:-0.5/scale,dy:0) }
        if frame.height < 0.001 { frame = frame.insetBy(dx:0,dy:-0.5/scale) }
        let proxy = Mark(id:first.id,tool:.rectangle,color:first.color,width:0,
                         points:[frame.origin,CGPoint(x:frame.maxX,y:frame.maxY)])
        return selectionBox(proxy,group:true)
    }
}

extension SelectionBox {
    // A single scale factor keeps rotated text, lines and arrows editable
    // without introducing shear or rasterizing any member of the selection.
    func transform(_ members: [Mark], to proxy: Mark) -> [Mark] {
        let initial = mark.bounds
        let final = proxy.bounds
        let factor = final.width / initial.width
        let turn = proxy.angle - angle
        let origin = initial.center
        let destination = final.center
        func map(_ point: CGPoint) -> CGPoint {
            CGPoint(x:destination.x+(point.x-origin.x)*factor,
                    y:destination.y+(point.y-origin.y)*factor).rotated(turn,around:destination)
        }
        guard factor > 0, factor.isFinite, proxy != mark else { return members }
        let changed = members.map { member -> Mark in
            var result = member
            if member.tool.isSegment {
                result.points = member.points.map(map)
            } else {
                let old = member.bounds
                let center = map(old.center)
                if factor == 1 {
                    result = member.offset(center.x-old.midX,center.y-old.midY)
                } else {
                    let size = CGSize(width:old.width*factor,height:old.height*factor)
                    result = member.resized(to:CGRect(x:center.x-size.width/2,y:center.y-size.height/2,
                                                      width:size.width,height:size.height))
                }
                if turn != 0 {
                    result.rotationDegrees = ((member.rotationDegrees ?? 0) + turn*180 / .pi).remainder(dividingBy:360)
                }
            }
            return result
        }
        return changed.allSatisfy(\.validForDrawing) ? changed : members
    }
}
