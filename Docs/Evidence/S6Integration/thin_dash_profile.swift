import AppKit
let root=URL(fileURLWithPath:CommandLine.arguments[1])
let a=NSBitmapImageRep(data:try Data(contentsOf:root.appendingPathComponent("qt.png")))!,b=NSBitmapImageRep(data:try Data(contentsOf:root.appendingPathComponent("swift.png")))!
for x in 220...260 {
 let y=Int((90+Double(x-220)*40/288).rounded())
 func coverage(_ p:NSBitmapImageRep)->Double {
  var maxAlpha:Double=0
  for row in (y-3)...(y+3) {
   let c=p.colorAt(x:x,y:row)!.usingColorSpace(.sRGB)!,alpha=Double(1-c.redComponent)
   if abs(Double(c.greenComponent)-(1-alpha*(1-136.0/255)))<0.05 && c.blueComponent>0.95 {maxAlpha=max(alpha,maxAlpha)}
  }
  return maxAlpha
 }
 print(x,String(format:"%.3f %.3f",coverage(a),coverage(b)))
}
