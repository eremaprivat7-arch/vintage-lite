import AppKit
for scale in [2,3] {
    let size = CGFloat(60 * scale)
    let icon = NSImage(size: NSSize(width:size,height:size))
    icon.lockFocus()
    NSGradient(starting: NSColor(calibratedRed:0.31,green:0.21,blue:0.62,alpha:1), ending: NSColor(calibratedRed:0.035,green:0.035,blue:0.09,alpha:1))!.draw(in: CGRect(x:0,y:0,width:size,height:size),angle:-80)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.translateBy(x:size/2,y:size/2)
    ctx.scaleBy(x:size/100,y:size/100)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(3.5)
    ctx.setLineCap(.round)
    for _ in 0..<6 {
        ctx.move(to:.zero);ctx.addLine(to:CGPoint(x:0,y:34))
        ctx.move(to:CGPoint(x:-8,y:27));ctx.addLine(to:CGPoint(x:0,y:19));ctx.addLine(to:CGPoint(x:8,y:27))
        ctx.strokePath()
        ctx.rotate(by:.pi/3)
    }
    icon.unlockFocus()
    let bitmap=NSBitmapImageRep(data:icon.tiffRepresentation!)!
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Payload/VintageLite.app/Icon60@\(scale)x.png"))
}
