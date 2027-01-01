import AppKit
let image = NSImage(contentsOfFile:"Design/Miknasa.png")!
let target = NSImage(size:NSSize(width:1024,height:1024))
target.lockFocus()
let side = image.size.width
image.draw(in:NSRect(x:0,y:0,width:1024,height:1024),from:NSRect(x:0,y:image.size.height-side,width:side,height:side),operation:.copy,fraction:1)
target.unlockFocus()
let png = NSBitmapImageRep(data:target.tiffRepresentation!)!.representation(using:.png,properties:[:])!
try png.write(to:URL(fileURLWithPath:"Site/icon.png"))
