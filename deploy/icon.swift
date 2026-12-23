import AppKit

let folder = URL(fileURLWithPath:".build/EDWIN.iconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)

// 以 1024 点画布左上角为原点，分别描出落笔、转折与收笔。
func drawE() {
    let ink = NSBezierPath()
    func curve(_ ax:CGFloat,_ ay:CGFloat,_ bx:CGFloat,_ by:CGFloat,_ x:CGFloat,_ y:CGFloat) {
        ink.curve(to:NSPoint(x:x,y:y),controlPoint1:NSPoint(x:ax,y:ay),controlPoint2:NSPoint(x:bx,y:by))
    }
    ink.move(to:NSPoint(x:308,y:316))
    curve(357,256,640,196,750,218)
    curve(797,227,811,254,787,280)
    curve(767,304,727,320,675,335)
    curve(697,320,716,302,718,294)
    curve(637,290,427,366,359,365)
    curve(324,364,292,338,308,316)
    ink.close()
    ink.move(to:NSPoint(x:482,y:286))
    curve(516,269,566,297,554,332)
    curve(535,388,391,610,369,717)
    curve(347,750,272,752,283,694)
    curve(301,598,450,343,482,286)
    ink.close()
    ink.move(to:NSPoint(x:301,y:519))
    curve(331,487,589,426,660,443)
    curve(683,449,683,470,650,484)
    curve(587,511,388,550,338,564)
    curve(311,569,287,539,301,519)
    ink.close()
    ink.move(to:NSPoint(x:244,y:737))
    curve(333,682,606,626,780,648)
    curve(797,651,803,664,780,668)
    curve(605,702,429,749,295,811)
    curve(254,831,200,764,244,737)
    ink.close()
    NSColor.black.setFill()
    ink.fill()
}

for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let t = NSAffineTransform()
        t.translateX(by:0,yBy:CGFloat(pixels))
        t.scaleX(by:CGFloat(pixels)/1024,yBy:-CGFloat(pixels)/1024)
        t.concat()
        let shape = NSBezierPath(roundedRect:NSRect(x:80,y:80,width:864,height:864),xRadius:200,yRadius:200)
        NSColor.white.setFill()
        shape.fill()
        drawE()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
