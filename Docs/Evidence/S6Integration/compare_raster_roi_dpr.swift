import AppKit
import Foundation
let args=CommandLine.arguments
precondition(args.count==3)
let folder=URL(fileURLWithPath:args[1]),output=URL(fileURLWithPath:args[2])
precondition(!FileManager.default.fileExists(atPath:output.path))
let qt=NSBitmapImageRep(data:try Data(contentsOf:folder.appendingPathComponent("qt.png")))!
let swift=NSBitmapImageRep(data:try Data(contentsOf:folder.appendingPathComponent("swift.png")))!
let scene=try JSONSerialization.jsonObject(with:Data(contentsOf:folder.appendingPathComponent("qt-scene.json"))) as! [String:Any]
let runs=scene["runs"] as! [[String:Any]]
let dpr=(scene["raster_dpr"] as? Double) ?? 1
precondition(qt.pixelsWide==swift.pixelsWide && qt.pixelsHigh==swift.pixelsHigh)
let width=qt.pixelsWide,height=qt.pixelsHigh
func distance(_ p:CGPoint,_ a:CGPoint,_ b:CGPoint)->Double {
 let dx=b.x-a.x,dy=b.y-a.y
 let t=max(0,min(1,((p.x-a.x)*dx+(p.y-a.y)*dy)/max(dx*dx+dy*dy,0.000001)))
 return hypot(p.x-a.x-t*dx,p.y-a.y-t*dy)
}
var results:[[String:Any]]=[]
for (ri,run) in runs.enumerated() {
 let objects=run["objects"] as! [[String:Any]]
 guard let path=objects.first(where:{$0["kind"] as? String=="line"}),let hex=path["color"] as? String,let style=path["style"] as? Int,style != 0 else {continue}
 let rgb=UInt32(hex.suffix(6),radix:16)!,ink=[Double((rgb>>16)&255)/255,Double((rgb>>8)&255)/255,Double(rgb&255)/255]
 let components=ink.map{1-$0},channel=components.indices.max(by:{components[$0]<components[$1]})!
 let pen=((path["width"] as? Double) ?? 1)*dpr
 let textRects=objects.filter{$0["kind"] as? String=="text"}.map { o in CGRect(x:o["x"] as! Double,y:o["y"] as! Double,width:o["width"] as! Double,height:o["height"] as! Double).applying(CGAffineTransform(scaleX:dpr,y:dpr)).insetBy(dx:-2,dy:-2) }
 var prior:CGPoint?,qPixels=Set<Int>(),sPixels=Set<Int>()
 for e in path["elements"] as! [[String:Any]] {
  let p=CGPoint(x:(e["x"] as! Double)*dpr,y:(e["y"] as! Double)*dpr)
  defer {prior=p}
  guard e["type"] as? Int==1,let a=prior,hypot(p.x-a.x,p.y-a.y)>10 else {continue}
  let x0=max(0,Int(floor(min(a.x,p.x)-3))),x1=min(width-1,Int(ceil(max(a.x,p.x)+3)))
  let y0=max(0,Int(floor(min(a.y,p.y)-3))),y1=min(height-1,Int(ceil(max(a.y,p.y)+3)))
  guard x0<=x1,y0<=y1 else {continue}
  for y in y0...y1 {for x in x0...x1 {
   let sample=CGPoint(x:Double(x)+0.5,y:Double(y)+0.5)
   guard distance(sample,a,p)<=max(3,pen/2+2),hypot(sample.x-a.x,sample.y-a.y)>4,hypot(sample.x-p.x,sample.y-p.y)>4,!textRects.contains(where:{$0.contains(sample)}) else {continue}
   func matches(_ image:NSBitmapImageRep)->Bool {
    guard let c=image.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else{return false}
    let values=[Double(c.redComponent),Double(c.greenComponent),Double(c.blueComponent)]
    let alpha=(1-values[channel])/max(components[channel],0.00001)
    return alpha>0.35 && alpha<=1.01 && (0..<3).allSatisfy {abs(values[$0]-(1-alpha*components[$0]))<0.08}
   }
   if matches(qt){qPixels.insert(y*width+x)}
   if matches(swift){sPixels.insert(y*width+x)}
  }}
 }
 func missed(_ lhs:Set<Int>,_ rhs:Set<Int>)->[Int] {
  lhs.filter { key in let x=key%width,y=key/width
   return ![(0,0),(-1,0),(1,0),(0,-1),(0,1)].contains { dx,dy in let nx=x+dx,ny=y+dy;return nx>=0 && nx<width && ny>=0 && ny<height && rhs.contains(ny*width+nx) }
  }.sorted()
 }
 let qMiss=missed(qPixels,sPixels),sMiss=missed(sPixels,qPixels)
 results.append(["run":ri,"train_index":run["train_index"]!,"railway":run["railway"]!,"reference_pixels":qPixels.count,"swift_pixels":sPixels.count,"reference_unmatched_gt_1px":qMiss.count,"swift_unmatched_gt_1px":sMiss.count,"first_reference_misses":qMiss.prefix(10).map{[$0%width,$0/width]},"first_swift_misses":sMiss.prefix(10).map{[$0%width,$0/width]},"passed":qMiss.isEmpty && sMiss.isEmpty])
}
let result:[String:Any]=["scope":"native train strokes; text/endpoints excluded; per-run bidirectional <=1 device pixel contour test","dimensions":[width,height],"runs":results,"passed":results.allSatisfy{$0["passed"] as? Bool==true}]
try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output,options:.withoutOverwriting)
print(String(data:try JSONSerialization.data(withJSONObject:result,options:.sortedKeys),encoding:.utf8)!)
