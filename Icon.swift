import AppKit

let path = ".build/DirectorPad.iconset"
try FileManager.default.createDirectory(atPath:path,withIntermediateDirectories:true)
for side in [16,32,128,256,512] {
    for factor in [1,2] {
        let size = side * factor
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
        let base = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:188,yRadius:188)
        ctx.cgContext.setShadow(offset:CGSize(width:0,height:-12),blur:24,color:NSColor.black.withAlphaComponent(0.25).cgColor)
        NSColor.white.setFill()
        base.fill()
        ctx.cgContext.setShadow(offset:.zero,blur:0,color:nil)
        NSGradient(starting:NSColor(white:0.91,alpha:1),ending:.white)!.draw(in:base,angle:90)
        let frame = NSBezierPath()
        frame.lineWidth = 50
        frame.lineCapStyle = .round
        frame.lineJoinStyle = .round
        for x in [-1,1] {
            for y in [-1,1] {
                frame.move(to:CGPoint(x:512+x*116,y:512+y*242))
                frame.line(to:CGPoint(x:512+x*252,y:512+y*242))
                frame.line(to:CGPoint(x:512+x*252,y:512+y*116))
            }
        }
        NSColor(white:0.15,alpha:1).setStroke()
        frame.stroke()
        let arrow = NSBezierPath()
        arrow.lineWidth = 64
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.move(to:CGPoint(x:357,y:354))
        arrow.curve(to:CGPoint(x:659,y:631),controlPoint1:CGPoint(x:390,y:515),controlPoint2:CGPoint(x:529,y:600))
        arrow.line(to:CGPoint(x:495,y:681))
        arrow.move(to:CGPoint(x:659,y:631))
        arrow.line(to:CGPoint(x:587,y:475))
        NSColor(srgbRed:0.95,green:0.22,blue:0.17,alpha:1).setStroke()
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let label = "icon_\(side)x\(side)" + (factor == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path+"/"+label))
    }
}

func chunk(_ key:String,_ bytes:Data) -> Data {
    var length = UInt32(bytes.count+8).bigEndian
    return Data(key.utf8) + Data(bytes:&length,count:4) + bytes
}
var body = Data()
for (code,file) in [("icp4","16x16"),("icp5","32x32"),("icp6","32x32@2x"),
                    ("ic07","128x128"),("ic08","256x256"),("ic09","512x512"),("ic10","512x512@2x")] {
    body += chunk(code,try Data(contentsOf:URL(fileURLWithPath:path+"/icon_"+file+".png")))
}
try chunk("icns",body).write(to:URL(fileURLWithPath:".build/DirectorPad.icns"))
