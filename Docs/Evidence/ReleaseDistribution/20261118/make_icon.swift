import AppKit
let source=URL(fileURLWithPath:CommandLine.arguments[1])
let folder=URL(fileURLWithPath:CommandLine.arguments[2])
guard let original=NSImage(contentsOf:source) else {fatalError("Missing logo")}
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
for size in [16,32,128,256,512] {
 for scale in [1,2] {
  let pixels=size*scale
  guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),let context=NSGraphicsContext(bitmapImageRep:bitmap) else {fatalError("Icon context")}
  bitmap.size=NSSize(width:pixels,height:pixels)
  NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=context;context.imageInterpolation = .high
  original.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels),from:.zero,operation:.copy,fraction:1)
  NSGraphicsContext.restoreGraphicsState()
  let filename="icon_\(size)x\(size)"+(scale==2 ? "@2x" : "")+".png"
  try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(filename),options:.withoutOverwriting)
 }
}
print("Generated all ten standard macOS iconset representations from the final image; no semantic logo edits")
